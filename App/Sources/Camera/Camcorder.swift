import AVFoundation
import CoreMotion
import Observation
import UIKit

/// The machine in your hand: what it's set to and what it's doing. The UI reads this;
/// the camera thread reads `look`.
@Observable
final class Camcorder {
    enum Access { case unknown, granted, denied }

    var format: TapeFormat {
        didSet {
            look.update { $0.format = format }
            UserDefaults.standard.set(format.rawValue, forKey: "format")
            tweaks = Camcorder.savedTweaks(for: format)
            if machine.format != format { machine = Camcorder.lastMachine(for: format) }
            if format == .pocket { fader = .off }
        }
    }
    /// The camcorder in your hand. Picking one also picks the tape it takes.
    var machine: Machine {
        didSet {
            let d = UserDefaults.standard
            d.set(machine.id, forKey: "machine")
            d.set(machine.id, forKey: "machine.\(machine.format.rawValue)")
            let mono = machine.screen == .evfMono
            look.update { $0.monoFinder = mono }
            if !machine.nightShot { night = false }
            if !machine.controls.contains(.fade) { fader = .off }
            if format != machine.format { format = machine.format }
        }
    }

    private static func lastMachine(for f: TapeFormat) -> Machine {
        UserDefaults.standard.string(forKey: "machine.\(f.rawValue)").flatMap(Machine.find)
            .flatMap { $0.format == f ? $0 : nil } ?? Machine.standard(for: f)
    }

    /// How strongly this format's look goes onto new takes (set in the menu).
    var tweaks: LookTweaks {
        didSet {
            let t = tweaks.safe
            look.update { $0.tweaks = t }
            if let data = try? JSONEncoder().encode(t) {
                UserDefaults.standard.set(data, forKey: "tweaks.\(format.rawValue)")
            }
        }
    }

    private static func savedTweaks(for f: TapeFormat) -> LookTweaks {
        guard let data = UserDefaults.standard.data(forKey: "tweaks.\(f.rawValue)"),
              let t = try? JSONDecoder().decode(LookTweaks.self, from: data) else { return LookTweaks() }
        return t.safe
    }

    /// The zoom, 1 at full wide.
    private(set) var zoom: Double = 1
    /// Held zoom key: -1 toward wide, +1 toward tele.
    private(set) var zooming = 0
    var maxZoom: Double { format == .pocket ? 2 : 6 }

    /// Night mode, on the machines that have it.
    var night = false {
        didSet {
            let n = night
            look.update { $0.night = n }
        }
    }

    /// The fader: armed, it fades the next take in from black, or the current one out.
    enum Fader { case off, armed, running }
    private(set) var fader: Fader = .off
    var dateStamp: Bool {
        didSet {
            look.update { $0.stampOn = dateStamp }
            UserDefaults.standard.set(dateStamp, forKey: "dateStamp")
        }
    }
    private(set) var position: AVCaptureDevice.Position = .back
    private(set) var cameraAccess: Access = .unknown
    private(set) var micAccess: Access = .unknown
    /// Frames are flowing into the viewfinder.
    private(set) var live = false
    /// No camera or no GPU (the simulator, or a broken device).
    private(set) var broken = false
    private(set) var recording = false
    /// The last take is still being written out.
    private(set) var finishing = false
    /// Seconds into the current take.
    private(set) var elapsed: Double = 0
    /// A warning the camcorder flashes on its screen.
    private(set) var message: String?

    @ObservationIgnored let camera = CameraController()
    @ObservationIgnored let renderer = LookRenderer()
    @ObservationIgnored let look = LookBox()
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private let motionQueue = OperationQueue()
    @ObservationIgnored private var orientation: UIInterfaceOrientation = .portrait
    @ObservationIgnored private var wired = false
    @ObservationIgnored let library: TapeLibrary
    @ObservationIgnored let recorder = Recorder()
    @ObservationIgnored let originals = OriginalRecorder()
    @ObservationIgnored let takeLog = TakeLogger()
    @ObservationIgnored let audioFX = CamcorderAudio()
    @ObservationIgnored private let rateLock = NSLock()
    @ObservationIgnored private var micRate: Double = 0
    @ObservationIgnored private var take: (file: String, original: String, format: TapeFormat, machine: String,
                                           look: ClipLook, started: Date)?
    @ObservationIgnored private var tick: Timer?
    @ObservationIgnored private var zoomTimer: Timer?
    @ObservationIgnored private var fadeTimer: Timer?

    init(library: TapeLibrary) {
        self.library = library
        let d = UserDefaults.standard
        let savedFormat = d.string(forKey: "format").flatMap(TapeFormat.init(rawValue:)) ?? .vhsc
        let saved = d.string(forKey: "machine").flatMap(Machine.find)
        let m = (saved?.format == savedFormat ? saved : nil) ?? Camcorder.lastMachine(for: savedFormat)
        machine = m
        format = m.format
        tweaks = Camcorder.savedTweaks(for: m.format)
        dateStamp = d.object(forKey: "dateStamp") == nil ? true : d.bool(forKey: "dateStamp")
        let f = format, s = dateStamp, mono = m.screen == .evfMono, tw = tweaks
        look.update {
            $0.format = f
            $0.stampOn = s
            $0.monoFinder = mono
            $0.tweaks = tw
        }
        motionQueue.maxConcurrentOperationCount = 1
    }

    /// Asks for the camera (and mic) if needed, then starts the viewfinder.
    @MainActor func powerOn() async {
        guard renderer != nil else {
            broken = true
            return
        }
        let video = await CameraController.access(.video)
        cameraAccess = video ? .granted : .denied
        guard video else { return }
        let audio = await CameraController.access(.audio)
        micAccess = audio ? .granted : .denied
        wire()
        camera.setOrientation(orientation)
        camera.configure(position: position, audio: audio) { [weak self] found in
            guard let self else { return }
            self.broken = !found
            guard found else { return }
            self.camera.start()
            self.live = true
        }
        startMotion()
    }

    func sleep() {
        stopRecording()
        camera.stop()
        motion.stopGyroUpdates()
        live = false
    }

    func wake() {
        guard cameraAccess == .granted, !broken else { return }
        camera.start()
        startMotion()
        live = true
    }

    /// Front camera for shooting yourself, back camera for everything else.
    func flipCamera() {
        guard cameraAccess == .granted, !recording else { return }
        position = position == .back ? .front : .back
        camera.configure(position: position, audio: micAccess == .granted) { [weak self] found in
            guard let self else { return }
            if !found { self.broken = true }
            if self.zoom > 1 { self.camera.setZoom(CGFloat(self.zoom)) }
        }
    }

    /// Called whenever the window changes size or turns. Opening or folding the Duo moves
    /// the app to another screen without the interface turning, so the camera is always told.
    func setInterfaceOrientation(_ o: UIInterfaceOrientation) {
        guard o != .unknown else { return }
        camera.setOrientation(o)
        guard o != orientation else { return }
        orientation = o
        if motion.isGyroActive {
            motion.stopGyroUpdates()
            startMotion()
        }
    }

    private func wire() {
        guard !wired, let renderer else { return }
        wired = true
        let look = self.look, recorder = self.recorder, fx = self.audioFX
        let originals = self.originals, takeLog = self.takeLog
        camera.onVideo = { sample in
            guard let pb = CMSampleBufferGetImageBuffer(sample) else { return }
            let time = CMSampleBufferGetPresentationTimeStamp(sample)
            let input = look.current
            if recorder.isActive {
                originals.appendVideo(pb, at: time)
                takeLog.note(time, input)
                renderer.render(pb, input: input) { out in recorder.appendVideo(out, at: time) }
            } else {
                renderer.render(pb, input: input)
            }
        }
        camera.onAudio = { [weak self] sample in
            if let d = CMSampleBufferGetFormatDescription(sample),
               let a = CMAudioFormatDescriptionGetStreamBasicDescription(d) {
                self?.noteMicRate(a.pointee.mSampleRate)
            }
            guard recorder.isActive else { return }
            originals.appendAudio(sample)
            recorder.appendAudio(fx.process(sample, format: look.current.format) ?? sample)
        }
    }

    private func noteMicRate(_ r: Double) {
        rateLock.lock(); micRate = r.isFinite ? r : 0; rateLock.unlock()
    }

    private var currentMicRate: Double? {
        rateLock.lock(); defer { rateLock.unlock() }
        return micRate >= 8000 ? micRate : nil
    }

    // MARK: Recording

    /// The tape counter: everything this format has shot, and the take running now.
    var counter: Double {
        library.roll(format).reduce(0.0) { $0 + ($1.duration.isFinite ? max($1.duration, 0) : 0) }
            + (recording ? elapsed : 0)
    }

    /// The pocket camera's memory: minutes of video the phone has room for.
    var memoryMinutes: Int? {
        guard let free = TapeLibrary.freeSpace else { return nil }
        let bytesPerMinute = 1_600_000.0 / 8 * 60
        let m = Double(max(free - Self.reserve, 0)) / bytesPerMinute
        guard m.isFinite else { return nil }
        return min(Int(m), 999)
    }

    /// Set by the cassette door: time to look at what's been shot, and make tapes of it.
    var wantsShelf = false

    func openShelf() {
        guard !recording, !finishing else { return }
        wantsShelf = true
    }

    /// Below this much room on the phone, the camcorder won't start a take.
    private static let reserve: Int64 = 300_000_000

    func pressStartStop() {
        if recording {
            if fader == .armed {
                // Fade to black, then stop.
                runFade(to: 1) { [weak self] in
                    self?.stopRecording()
                    self?.runFade(to: 0, duration: 0) {}
                }
            } else if fader != .running {
                stopRecording()
            }
            return
        }
        guard fader != .running else { return }
        guard live, !finishing else { return }
        if let free = TapeLibrary.freeSpace, free < Self.reserve {
            flash(format == .pocket ? "MEMORY FULL" : "TAPE END")
            return
        }
        let name = UUID().uuidString
        let file = name + ".mov", original = name + "-original.mov"
        let url = TapeLibrary.clipFolder.appendingPathComponent(file)
        let fx = audioFX
        camera.audioQueue.async { fx.reset() }
        let rate = micAccess == .granted ? currentMicRate : nil
        do {
            try recorder.start(url: url, format: format, sampleRate: rate)
        } catch {
            flash("CAUTION")
            return
        }
        originals.start(url: TapeLibrary.clipFolder.appendingPathComponent(original), sampleRate: rate)
        takeLog.begin()
        var t = tweaks.safe
        t.stamp = dateStamp
        take = (file, original, format, machine.id, ClipLook(format: format, tweaks: t), Date())
        elapsed = 0
        recording = true
        if fader == .armed {
            // Fade in from black: the picture is already dark when the first frame lands.
            look.update { $0.fade = 1 }
            fade = 1
            runFade(to: 0) {}
        }
        tick?.invalidate()
        tick = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.tickFired()
        }
    }

    func stopRecording() {
        guard recording else { return }
        recording = false
        tick?.invalidate()
        tick = nil
        let current = take
        take = nil
        finishing = true
        // Leaving the app mid-take still gets the file closed properly.
        let bg = UIApplication.shared.beginBackgroundTask(withName: "finish take", expirationHandler: nil)
        let log = takeLog.end()
        let group = DispatchGroup()
        let end = TakeEnd()
        group.enter()
        recorder.stop { url, seconds in
            end.url = url
            end.seconds = seconds
            group.leave()
        }
        group.enter()
        originals.stop { ok in
            end.keptOriginal = ok
            group.leave()
        }
        group.notify(queue: .main) { [weak self] in
            if bg != .invalid { UIApplication.shared.endBackgroundTask(bg) }
            let originalURL = current.map { TapeLibrary.clipFolder.appendingPathComponent($0.original) }
            let keptOriginal = end.keptOriginal
            guard let self, let current, end.url != nil, end.seconds >= 0.3 else {
                if let originalURL { try? FileManager.default.removeItem(at: originalURL) }
                self?.finishing = false
                self?.elapsed = 0
                return
            }
            self.finishing = false
            self.elapsed = 0
            if keptOriginal, let originalURL, let data = try? JSONEncoder().encode(log) {
                try? data.write(to: TakeLog.url(for: originalURL), options: .atomic)
            }
            self.library.add(Clip(file: current.file, duration: end.seconds, recordedAt: current.started,
                                  format: current.format, machine: current.machine,
                                  original: keptOriginal ? current.original : nil, look: current.look))
        }
    }

    private func tickFired() {
        guard recording, let current = take else { return }
        let e = Date().timeIntervalSince(current.started)
        elapsed = e.isFinite ? max(e, 0) : 0
        // The phone filling up ends the take, the way the end of the tape would.
        if Int(elapsed) % 10 == 0, let free = TapeLibrary.freeSpace, free < Self.reserve / 3 {
            stopRecording()
            flash(format == .pocket ? "MEMORY FULL" : "TAPE END")
        }
    }

    // MARK: Zoom, fader, night

    func startZoom(_ direction: Int) {
        guard live else { return }
        zooming = direction < 0 ? -1 : 1
        zoomTimer?.invalidate()
        zoomTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            self?.zoomStep()
        }
    }

    func stopZoom() {
        zooming = 0
        zoomTimer?.invalidate()
        zoomTimer = nil
    }

    private func zoomStep() {
        guard zooming != 0 else { return stopZoom() }
        // A zoom motor's steady crawl: the same feel at wide and tele.
        let next = zoom * exp(Double(zooming) * 0.9 / 30)
        let z = max(1, min(next.isFinite ? next : 1, maxZoom))
        guard z != zoom else { return }
        zoom = z
        camera.setZoom(CGFloat(z))
    }

    func toggleNight() {
        guard machine.nightShot else { return }
        night.toggle()
    }

    /// FADER: arms (or disarms) a fade for the next press of START/STOP.
    func toggleFader() {
        guard fader != .running, !finishing else { return }
        fader = fader == .armed ? .off : .armed
    }

    private(set) var fade: Float = 0

    private func runFade(to target: Float, duration: Double = 1.6, done: @escaping () -> Void) {
        fadeTimer?.invalidate()
        let from = fade
        guard duration > 0 else {
            fade = target
            look.update { $0.fade = target }
            if fader == .running { fader = .off }
            return done()
        }
        fader = .running
        let start = Date()
        fadeTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] t in
            guard let self else { return t.invalidate() }
            let k = Float(min(Date().timeIntervalSince(start) / duration, 1))
            let v = from + (target - from) * k
            self.fade = v
            self.look.update { $0.fade = v }
            if k >= 1 {
                t.invalidate()
                self.fadeTimer = nil
                self.fader = .off
                done()
            }
        }
    }

    // MARK: Playback

    /// Set by PLAY: what this machine has shot, wanted on the TV.
    var wantsPlay: Tape?

    func pressPlay() {
        guard !recording, !finishing else { return }
        let tape = library.rollTape(format)
        guard !tape.clips.isEmpty else {
            flash("NO VIDEOS")
            return
        }
        wantsPlay = tape
    }

    /// The last scene this format shot, if there is one to delete.
    var lastScene: Clip? {
        library.roll(format).last
    }

    /// The trash key, once confirmed: the last scene goes.
    func deleteLastScene() {
        guard !recording, !finishing, let c = lastScene else { return }
        library.deleteClips([c.id])
        flash("DELETED")
    }

    func flash(_ text: String) {
        message = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { [weak self] in
            if self?.message == text { self?.message = nil }
        }
    }

    /// Panning speed feeds the pocket camera's rolling shutter.
    private func startMotion() {
        guard motion.isGyroAvailable, !motion.isGyroActive else { return }
        motion.gyroUpdateInterval = 1.0 / 60.0
        let look = self.look
        let o = orientation
        motion.startGyroUpdates(to: motionQueue) { data, _ in
            guard let r = data?.rotationRate else { return }
            // Pans turn the phone about its long axis in portrait, its short axis in landscape.
            let rate: Double
            switch o {
            case .landscapeLeft: rate = -r.x
            case .landscapeRight: rate = r.x
            default: rate = r.y
            }
            let skew = Float(rate * 22)
            look.update { $0.skew = skew.isFinite ? skew : 0 }
        }
    }
}

/// How the two files of a take came out (both report on the main queue).
private final class TakeEnd: @unchecked Sendable {
    var url: URL?
    var seconds = 0.0
    var keptOriginal = false
}
