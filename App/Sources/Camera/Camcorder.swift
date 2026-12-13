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
            // A different machine: the tape that was in the old one comes out.
            if let t = library.loaded, t.format != format { library.loadedID = nil }
        }
    }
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
    @ObservationIgnored let audioFX = CamcorderAudio()
    @ObservationIgnored private let rateLock = NSLock()
    @ObservationIgnored private var micRate: Double = 0
    @ObservationIgnored private var take: (tape: UUID, file: String, started: Date)?
    @ObservationIgnored private var tick: Timer?

    init(library: TapeLibrary) {
        self.library = library
        let d = UserDefaults.standard
        format = d.string(forKey: "format").flatMap(TapeFormat.init(rawValue:)) ?? .vhsc
        dateStamp = d.object(forKey: "dateStamp") == nil ? true : d.bool(forKey: "dateStamp")
        let f = format, s = dateStamp
        look.update {
            $0.format = f
            $0.stampOn = s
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
            if !found { self?.broken = true }
        }
    }

    func setInterfaceOrientation(_ o: UIInterfaceOrientation) {
        guard o != .unknown, o != orientation else { return }
        orientation = o
        camera.setOrientation(o)
        if motion.isGyroActive {
            motion.stopGyroUpdates()
            startMotion()
        }
    }

    private func wire() {
        guard !wired, let renderer else { return }
        wired = true
        let look = self.look, recorder = self.recorder, fx = self.audioFX
        camera.onVideo = { sample in
            guard let pb = CMSampleBufferGetImageBuffer(sample) else { return }
            let time = CMSampleBufferGetPresentationTimeStamp(sample)
            if recorder.isActive {
                renderer.render(pb, input: look.current) { out in recorder.appendVideo(out, at: time) }
            } else {
                renderer.render(pb, input: look.current)
            }
        }
        camera.onAudio = { [weak self] sample in
            if let d = CMSampleBufferGetFormatDescription(sample),
               let a = CMAudioFormatDescriptionGetStreamBasicDescription(d) {
                self?.noteMicRate(a.pointee.mSampleRate)
            }
            guard recorder.isActive else { return }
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

    // MARK: Tape and recording

    /// The tape counter: where the tape is now.
    var counter: Double {
        (library.loaded?.used ?? 0) + (recording ? elapsed : 0)
    }

    /// Minutes of tape left, as the camcorder shows it.
    var remainingMinutes: Int? {
        guard let t = library.loaded else { return nil }
        let left = t.remaining - (recording ? elapsed : 0)
        return max(Int((left / 60).rounded(.down)), 0)
    }

    /// Set when the empty tape door is opened: time to fetch a tape from the shelf.
    var wantsShelf = false

    /// The tape door: takes the cassette out, or (empty) asks for one from the shelf.
    func ejectOrLoad() {
        guard !recording, !finishing else { return }
        if library.loadedID != nil {
            library.loadedID = nil
        } else {
            wantsShelf = true
        }
    }

    /// Puts a tape from the shelf in, switching to the machine that takes it.
    func insert(_ tape: Tape) {
        guard !recording, !finishing else { return }
        if format != tape.format { format = tape.format }
        library.loadedID = tape.id
    }

    /// The pocket camera records into its own memory, which is always there.
    private func pocketMemory() -> Tape {
        if let t = library.loaded, t.format == .pocket { return t }
        let t = library.tapes.first { $0.format == .pocket && !$0.isFull } ?? library.newTape(format: .pocket)
        library.loadedID = t.id
        return t
    }

    func pressStartStop() {
        if recording {
            stopRecording()
            return
        }
        guard live, !finishing else { return }
        let tape: Tape
        if format == .pocket {
            tape = pocketMemory()
        } else {
            guard let t = library.loaded, t.format == format else {
                flash("NO TAPE")
                return
            }
            tape = t
        }
        guard !tape.isFull else {
            flash(format == .pocket ? "MEMORY FULL" : "TAPE END")
            return
        }
        let file = UUID().uuidString + ".mov"
        let url = library.folder(for: tape.id).appendingPathComponent(file)
        let fx = audioFX
        camera.audioQueue.async { fx.reset() }
        do {
            try recorder.start(url: url, format: format, sampleRate: micAccess == .granted ? currentMicRate : nil)
        } catch {
            flash("CAUTION")
            return
        }
        take = (tape.id, file, Date())
        elapsed = 0
        recording = true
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
        recorder.stop { [weak self] url, seconds in
            if bg != .invalid { UIApplication.shared.endBackgroundTask(bg) }
            guard let self else { return }
            self.finishing = false
            self.elapsed = 0
            guard let current, url != nil, seconds >= 0.3 else { return }
            self.library.append(Clip(file: current.file, duration: seconds, recordedAt: current.started), to: current.tape)
        }
    }

    private func tickFired() {
        guard recording, let current = take else { return }
        let e = Date().timeIntervalSince(current.started)
        elapsed = e.isFinite ? max(e, 0) : 0
        if let t = library.tape(current.tape), elapsed >= t.remaining {
            stopRecording()
            flash(format == .pocket ? "MEMORY FULL" : "TAPE END")
        }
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
