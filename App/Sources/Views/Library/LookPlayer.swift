import AVFoundation
import Observation
import QuartzCore
import SwiftUI

/// Plays a tape (or one clip) over and over with each clip's look laid on live, picture and
/// sound: for judging a look while its settings change, and for watching a tape while it's
/// put together.
@Observable
final class LookPlayer {
    private(set) var playing = false
    private(set) var position: Double = 0
    private(set) var duration: Double = 0
    /// Nothing could be put on: its files are gone.
    private(set) var failed = false
    /// Round and round (judging a look); otherwise it stops at the end.
    @ObservationIgnored var loops = true
    /// Plays just this stretch, over and over, until it's cleared.
    var again: ClosedRange<Double>? {
        didSet { if let again, position < again.lowerBound || position > again.upperBound { seek(again.lowerBound) } }
    }
    /// Where each clip sits on the timeline.
    private(set) var segments: [TapeComposer.Segment] = []

    /// A first picture has come up.
    private(set) var showing = false

    @ObservationIgnored let renderer = LookRenderer()
    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var output: AVPlayerItemVideoOutput?
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var logs: [UUID: TakeLog] = [:]
    @ObservationIgnored private var soundTrack: AVAssetTrack?
    @ObservationIgnored private var frame: CVPixelBuffer?
    @ObservationIgnored private var frameTime: Double = 0
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var loads = 0

    /// One look for everything playing (the look editor's); nil: each clip its own.
    @ObservationIgnored var lookOverride: ClipLook? {
        didSet {
            if oldValue?.format != lookOverride?.format || (oldValue == nil) != (lookOverride == nil) { updateSound() }
            if !playing, let frame { draw(frame, at: frameTime) }
        }
    }

    deinit {
        link?.invalidate()
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    /// Puts the tape on, at `start` seconds, playing or not.
    func load(_ tape: Tape, library: TapeLibrary, at start: Double = 0, autoplay: Bool = true) async {
        loads += 1
        let mine = loads
        guard let built = await TapeComposer.build(tape, library: library) else {
            await MainActor.run {
                guard mine == loads else { return }
                failed = !tape.clips.isEmpty
                player.replaceCurrentItem(with: nil)
                output = nil
                segments = []
                duration = 0
                position = 0
                frame = nil
                playing = false
            }
            return
        }
        var found: [UUID: TakeLog] = [:]
        for seg in built.segments {
            if let o = library.originalURL(of: seg.clip), let log = TakeLog.load(for: o) { found[seg.clip.id] = log }
        }
        let item = AVPlayerItem(asset: built.composition)
        let out = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        item.add(out)
        let logs = found
        await MainActor.run {
            // A newer tape went on while this one was being put together.
            guard mine == loads else { return }
            failed = false
            self.logs = logs
            segments = built.segments
            soundTrack = built.audio
            duration = built.duration.isFinite ? max(built.duration, 0) : 0
            output = out
            player.replaceCurrentItem(with: item)
            updateSound()
            if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
            endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                self?.reachedEnd()
            }
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            startLink()
            if start > 0 { seek(start) } else { position = 0 }
            if autoplay { play() } else { pause() }
        }
    }

    private func reachedEnd() {
        if let again {
            seek(again.lowerBound)
            player.play()
        } else if loops {
            // Round again.
            player.seek(to: .zero)
            if playing { player.play() }
        } else {
            playing = false
            position = duration
        }
    }

    func play() {
        guard output != nil else { return }
        if !loops, again == nil, position >= duration - 0.1 { seek(0) }
        player.play()
        playing = true
    }

    func pause() {
        player.pause()
        playing = false
    }

    func toggle() { playing ? pause() : play() }

    func seek(_ t: Double) {
        guard t.isFinite, duration > 0 else { return }
        let c = max(0, min(t, max(duration - 0.05, 0)))
        position = c
        player.seek(to: CMTime(seconds: c, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func stop() {
        player.pause()
        playing = false
        link?.invalidate()
        link = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
    }

    /// The look a clip plays with: the override, its own, or (shot before originals, the
    /// look already in it) none laid on top.
    private func look(for clip: Clip) -> ClipLook {
        guard clip.original != nil else { return ClipLook(format: nil) }
        return lookOverride ?? clip.currentLook
    }

    /// Each clip's camcorder mic on the sound (none for the original, or older takes).
    private func updateSound() {
        guard let item = player.currentItem else { return }
        guard let track = soundTrack else {
            item.audioMix = nil
            return
        }
        let spans = segments.map { seg in
            LiveSound.Span(start: seg.start, end: seg.start + seg.duration, format: look(for: seg.clip).format)
        }
        item.audioMix = LiveSound.mix(for: track, spans: spans)
    }

    private func startLink() {
        guard link == nil else { return }
        let l = CADisplayLink(target: LookLinkTarget(self), selector: #selector(LookLinkTarget.tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 30)
        l.add(to: .main, forMode: .common)
        link = l
    }

    fileprivate func tick() {
        guard let output else { return }
        let itemTime = output.itemTime(forHostTime: CACurrentMediaTime())
        if output.hasNewPixelBuffer(forItemTime: itemTime),
           let pb = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) {
            let t = CMTimeGetSeconds(itemTime)
            frame = pb
            if !showing { showing = true }
            frameTime = t.isFinite ? t : 0
            draw(pb, at: frameTime)
        }
        let now = CMTimeGetSeconds(player.currentTime())
        if playing, now.isFinite { position = max(0, min(now, duration)) }
        if playing, let again, now >= again.upperBound { seek(again.lowerBound) }
        // Headphones pulled out, a call: the system paused it, so show it paused.
        if playing, player.rate == 0, position < duration - 0.3 { playing = false }
    }

    private func draw(_ pb: CVPixelBuffer, at t: Double) {
        guard let renderer, let seg = segments.last(where: { $0.start <= t + 0.001 }) ?? segments.first else { return }
        let clip = seg.clip
        var input = look(for: clip).input(at: t - seg.start + clip.inPoint, recordedAt: clip.recordedAt, log: logs[clip.id])
        input.noHistory = !playing
        renderer.render(pb, input: input)
    }
}

extension LookPlayer {
    /// The scene playing, as its place on the tape.
    var index: Int { segments.lastIndex { $0.start <= position + 0.001 } ?? 0 }
    var segment: TapeComposer.Segment? { segments.indices.contains(index) ? segments[index] : nil }
    /// How far into the scene's own video the picture is.
    var videoSeconds: Double? { segment.map { min(max(position - $0.start, 0) + $0.clip.inPoint, $0.clip.outPoint) } }

    /// To the start of this scene, or the one before if it's only just started.
    func back() {
        guard let s = segment else { return }
        if position - s.start > 2 || index == 0 { seek(s.start) } else { seek(segments[index - 1].start) }
    }

    func skip() {
        guard index + 1 < segments.count else { return }
        seek(segments[index + 1].start)
    }
}

/// Keeps the display link from holding the player.
private final class LookLinkTarget: NSObject {
    weak var owner: LookPlayer?
    init(_ owner: LookPlayer) { self.owner = owner }
    @objc func tick(_ link: CADisplayLink) {
        guard let owner else {
            link.invalidate()
            return
        }
        owner.tick()
    }
}

/// The clip playing with its look, and its transport under it.
struct LookPlayerView: View {
    let player: LookPlayer
    var transport = true
    /// The still to look at until the first picture's ready.
    var poster: Clip?

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Color.black
                ViewfinderScreen(renderer: player.renderer)
                if !player.showing, !player.failed, let poster { ClipThumbnail(clip: poster).clipped() }
                if player.failed {
                    Text("This video isn't on this iPhone any more.")
                        .font(.callout)
                        .foregroundStyle(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .padding()
                } else if !player.playing {
                    Image(systemName: "play.fill")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .shadow(color: .black.opacity(0.6), radius: 6)
                        .allowsHitTesting(false)
                }
            }
            .aspectRatio(4 / 3, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
            .onTapGesture { player.toggle() }
            .accessibilityElement()
            .accessibilityLabel("Video")
            .accessibilityValue(player.playing ? "Playing" : "Paused")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { player.toggle() }
            if transport { HStack(spacing: 12) {
                Button { player.toggle() } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(player.playing ? "Pause" : "Play")
                Slider(value: Binding(get: { player.position }, set: { player.seek($0) }),
                       in: 0...max(player.duration, 0.1))
                    .accessibilityLabel("Position")
                Text(player.position.counterText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            } }
        }
    }
}
