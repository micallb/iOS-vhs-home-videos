import AVFoundation
import Observation
import QuartzCore
import UIKit

/// The deck under the television: plays a tape's timeline, winds it like a real
/// transport (rewind and fast-forward speed up as the reels get going), and drives the
/// picture tube.
@Observable
final class TVPlayer {
    enum Mode { case stopped, play, pause, rewind, forward }

    private(set) var mode: Mode = .stopped
    private(set) var position: Double = 0
    private(set) var duration: Double = 0
    private(set) var loaded = false
    /// None of the tape's videos could be found.
    private(set) var failed = false
    /// The tube is warming up (or going dark).
    private(set) var powered = false

    @ObservationIgnored let player = AVPlayer()
    @ObservationIgnored let crt = CRTRenderer()
    @ObservationIgnored private var output: AVPlayerItemVideoOutput?
    @ObservationIgnored private var frame: CVPixelBuffer?
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var power: Double = 0
    @ObservationIgnored private var powerTarget: Double = 0
    @ObservationIgnored private var windStarted: CFTimeInterval = 0
    @ObservationIgnored private var seeking = false
    @ObservationIgnored private var lastTick: CFTimeInterval = 0
    @ObservationIgnored private var offDone: (() -> Void)?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    /// Lays each clip's look on its frames as they play.
    @ObservationIgnored private let looker = LookRenderer()
    private(set) var segments: [TapeComposer.Segment] = []
    @ObservationIgnored private var logs: [UUID: TakeLog] = [:]

    deinit {
        link?.invalidate()
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    func load(_ tape: Tape, library: TapeLibrary) async {
        guard let built = await TapeComposer.build(tape, library: library) else {
            await MainActor.run { failed = true }
            return
        }
        let item = AVPlayerItem(asset: built.composition)
        let out = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        item.add(out)
        if let track = built.audio {
            let spans = built.segments.map { seg in
                LiveSound.Span(start: seg.start, end: seg.start + seg.duration,
                               format: seg.clip.original != nil ? seg.clip.currentLook.format : nil)
            }
            item.audioMix = LiveSound.mix(for: track, spans: spans)
        }
        var logs: [UUID: TakeLog] = [:]
        for seg in built.segments {
            if let o = library.originalURL(of: seg.clip), let log = TakeLog.load(for: o) { logs[seg.clip.id] = log }
        }
        let found = logs
        await MainActor.run {
            output = out
            segments = built.segments
            self.logs = found
            player.replaceCurrentItem(with: item)
            duration = built.duration
            loaded = true
            if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
            endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                // Like the decks that rewind themselves at the end of the tape.
                self?.rewind()
            }
        }
    }

    // MARK: Power

    func powerOn() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        powered = true
        powerTarget = 1
        startLink()
    }

    func powerOff(_ done: @escaping () -> Void) {
        player.pause()
        mode = .stopped
        powerTarget = 0
        offDone = done
        startLink()
    }

    // MARK: Transport

    func play() {
        guard loaded else { return }
        if position >= duration - 0.05 { seek(0) }
        player.isMuted = false
        player.rate = 1
        mode = .play
    }

    func pause() {
        guard loaded, mode == .play || mode == .pause else { return }
        if mode == .pause {
            play()
        } else {
            player.pause()
            mode = .pause
        }
    }

    func stop() {
        player.pause()
        mode = .stopped
    }

    func rewind() {
        guard loaded else { return }
        if mode == .rewind { stop(); return }
        wind(.rewind)
    }

    func forward() {
        guard loaded else { return }
        if mode == .forward { stop(); return }
        wind(.forward)
    }

    /// Winds straight to a point (to start at a chosen scene).
    func cue(_ t: Double) {
        guard loaded, t.isFinite else { return }
        position = max(0, min(t, duration))
        seek(position)
    }

    /// The scene under the heads.
    var index: Int { segments.lastIndex { $0.start <= position + 0.001 } ?? 0 }

    /// The deck's index search: straight to the start of a scene, a few seconds of grace
    /// before "back" means the one before.
    func skip(_ by: Int) {
        guard loaded, segments.indices.contains(index) else { return }
        let i = by < 0 && position - segments[index].start > 2 ? index : index + by
        guard segments.indices.contains(i) else { return }
        let was = mode
        cue(segments[i].start)
        if was == .rewind || was == .forward { play() }
    }

    func start(of clip: UUID) -> Double? { segments.first { $0.clip.id == clip }?.start }

    private func wind(_ m: Mode) {
        player.pause()
        player.isMuted = true
        mode = m
        windStarted = CACurrentMediaTime()
    }

    private func seek(_ t: Double) {
        guard t.isFinite else { return }
        let target = CMTime(seconds: max(0, min(t, duration)), preferredTimescale: 600)
        seeking = true
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: CMTime(seconds: 0.5, preferredTimescale: 600)) { [weak self] _ in
            DispatchQueue.main.async { self?.seeking = false }
        }
    }

    // MARK: Display link

    private func startLink() {
        guard link == nil else { return }
        let l = CADisplayLink(target: LinkTarget(self), selector: #selector(LinkTarget.tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        l.add(to: .main, forMode: .common)
        link = l
        lastTick = CACurrentMediaTime()
    }

    fileprivate func tick() {
        let now = CACurrentMediaTime()
        let dt = min(max(now - lastTick, 0), 0.1)
        lastTick = now

        // the tube warms up slowly and collapses quickly
        if power < powerTarget {
            power = min(powerTarget, power + dt / 0.7)
        } else if power > powerTarget {
            power = max(powerTarget, power - dt / 0.35)
            if power <= 0.0001 {
                crt?.render(frame: nil, power: 0, search: 0)
                link?.invalidate()
                link = nil
                powered = false
                let done = offDone
                offDone = nil
                done?()
                return
            }
        }

        // winding: the reels spin up from 2x to 16x
        var search = 0.0
        if mode == .rewind || mode == .forward {
            let speed = min(2 + (now - windStarted) * 9, 16)
            let next = position + (mode == .forward ? speed : -speed) * dt
            if next <= 0 {
                position = 0
                seek(0)
                stop()
            } else if next >= duration {
                position = duration
                seek(duration)
                stop()
            } else {
                position = next
                if !seeking { seek(next) }
                search = min(speed / 8, 1)
            }
        } else if mode == .play {
            let t = CMTimeGetSeconds(player.currentTime())
            if t.isFinite { position = max(0, min(t, duration)) }
            // Headphones pulled out, a call: the system paused it, so the deck shows PAUSE.
            if player.rate == 0, position < duration - 0.3 { mode = .pause }
        }

        if let output {
            let itemTime = output.itemTime(forHostTime: now)
            if output.hasNewPixelBuffer(forItemTime: itemTime),
               let pb = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) {
                show(pb, at: CMTimeGetSeconds(itemTime))
            }
        }
        let showPicture = loaded && mode != .stopped
        crt?.render(frame: showPicture ? frame : nil, power: power, search: search)
    }
}

extension TVPlayer {
    /// A frame off the tape: through its clip's look, unless the look is already in it.
    fileprivate func show(_ pb: CVPixelBuffer, at t: Double) {
        guard t.isFinite, let looker,
              let seg = segments.last(where: { $0.start <= t + 0.001 }) ?? segments.first,
              seg.clip.original != nil else {
            frame = pb
            return
        }
        let input = seg.clip.currentLook.input(at: t - seg.start + seg.clip.inPoint, recordedAt: seg.clip.recordedAt, log: logs[seg.clip.id])
        let sent = looker.render(pb, input: input) { [weak self] out in
            DispatchQueue.main.async { self?.frame = out }
        }
        if !sent { frame = pb }
    }
}

/// Breaks the retain cycle between CADisplayLink and its target.
private final class LinkTarget: NSObject {
    weak var owner: TVPlayer?
    init(_ owner: TVPlayer) { self.owner = owner }
    @objc func tick(_ link: CADisplayLink) {
        guard let owner else {
            link.invalidate()
            return
        }
        owner.tick()
    }
}
