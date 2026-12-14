import AVFoundation
import Observation
import QuartzCore
import SwiftUI

/// Plays a clip's original over and over with a look laid on live, picture and sound, so a
/// look can be judged moving while its settings change.
@Observable
final class LookPlayer {
    private(set) var playing = false
    private(set) var position: Double = 0
    private(set) var duration: Double = 0

    @ObservationIgnored let renderer = LookRenderer()
    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var output: AVPlayerItemVideoOutput?
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var clip: Clip?
    @ObservationIgnored private var log: TakeLog?
    @ObservationIgnored private var soundTrack: AVAssetTrack?
    @ObservationIgnored private var frame: CVPixelBuffer?
    @ObservationIgnored private var frameTime: Double = 0
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var soundFormat: TapeFormat??

    /// The look to show; changing it shows at once, even while paused.
    @ObservationIgnored var look = ClipLook() {
        didSet {
            if soundFormat != .some(look.format) { updateSound() }
            if !playing, let frame { draw(frame, at: frameTime) }
        }
    }

    deinit {
        link?.invalidate()
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    func load(_ clip: Clip, url: URL) async {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let asset = AVURLAsset(url: url)
        let length = (try? await asset.load(.duration)).map(CMTimeGetSeconds) ?? 0
        let track = (try? await asset.loadTracks(withMediaType: .audio))?.first
        let log = TakeLog.load(for: url)
        let item = AVPlayerItem(asset: asset)
        let out = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        item.add(out)
        await MainActor.run {
            self.clip = clip
            self.log = log
            soundTrack = track
            duration = length.isFinite ? max(length, 0) : 0
            output = out
            player.replaceCurrentItem(with: item)
            soundFormat = nil
            updateSound()
            if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
            endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                // Round again.
                self?.player.seek(to: .zero)
                if self?.playing == true { self?.player.play() }
            }
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            startLink()
            play()
        }
    }

    func play() {
        guard output != nil else { return }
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
        let c = max(0, min(t, duration))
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

    /// The camcorder mic of the look's format on the sound (none for the original).
    private func updateSound() {
        soundFormat = .some(look.format)
        guard let item = player.currentItem else { return }
        guard let track = soundTrack, let f = look.format else {
            item.audioMix = nil
            return
        }
        item.audioMix = LiveSound.mix(for: track, spans: [LiveSound.Span(start: 0, end: .greatestFiniteMagnitude, format: f)])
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
            frameTime = t.isFinite ? t : 0
            draw(pb, at: frameTime)
        }
        let now = CMTimeGetSeconds(player.currentTime())
        if playing, now.isFinite { position = max(0, min(now, duration)) }
    }

    private func draw(_ pb: CVPixelBuffer, at t: Double) {
        guard let renderer, let clip else { return }
        var input = look.input(at: t, recordedAt: clip.recordedAt, log: log)
        input.noHistory = !playing
        renderer.render(pb, input: input)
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

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Color.black
                ViewfinderScreen(renderer: player.renderer)
                if !player.playing {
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
            HStack(spacing: 12) {
                Button { player.toggle() } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill")
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel(player.playing ? "Pause" : "Play")
                Slider(value: Binding(get: { player.position }, set: { player.seek($0) }),
                       in: 0...max(player.duration, 0.1))
                    .accessibilityLabel("Position")
                Text(player.position.counterText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}
