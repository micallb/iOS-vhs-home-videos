import AVFoundation
import MediaToolbox

/// The camcorder's sound laid on a tape as it plays, clip by clip: each clip through the
/// mic of the format its look is set to. Clips left as the original, and takes from
/// before originals (their sound already has it), pass through untouched.
enum LiveSound {
    /// Where each clip sits on the timeline, and which mic it goes through (nil: none).
    struct Span {
        let start: Double
        let end: Double
        let format: TapeFormat?
    }

    static func mix(for track: AVAssetTrack, spans: [Span]) -> AVAudioMix? {
        guard spans.contains(where: { $0.format != nil }) else { return nil }
        let info = Unmanaged.passRetained(TapContext(spans: spans)).toOpaque()
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: info,
            init: tapInit,
            finalize: tapFinalize,
            prepare: tapPrepare,
            unprepare: nil,
            process: tapProcess)
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap) == noErr,
              let tap else {
            // The tap never took ownership: let the context go.
            Unmanaged<TapContext>.fromOpaque(info).release()
            return nil
        }
        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        return mix
    }
}

/// What the tap keeps between buffers. Touched only on the playback's audio thread.
private final class TapContext {
    let spans: [LiveSound.Span]
    let fx = CamcorderAudio()
    var format = AudioStreamBasicDescription()
    var last = -1

    init(spans: [LiveSound.Span]) { self.spans = spans }

    func span(at t: Double) -> Int? {
        guard t.isFinite else { return nil }
        return spans.lastIndex { $0.start <= t + 0.001 }
    }
}

private let tapInit: MTAudioProcessingTapInitCallback = { _, clientInfo, storageOut in
    storageOut.pointee = clientInfo
}

private let tapFinalize: MTAudioProcessingTapFinalizeCallback = { tap in
    Unmanaged<TapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
}

private let tapPrepare: MTAudioProcessingTapPrepareCallback = { tap, _, format in
    let context = Unmanaged<TapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    context.format = format.pointee
    context.last = -1
}

private let tapProcess: MTAudioProcessingTapProcessCallback = { tap, frames, _, buffers, framesOut, flagsOut in
    var range = CMTimeRange()
    guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, &range, framesOut) == noErr else { return }
    let context = Unmanaged<TapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    let start = CMTimeGetSeconds(range.start)
    guard let i = context.span(at: start), let format = context.spans[i].format else {
        context.last = -1
        return
    }
    if i != context.last {
        // A new clip: its mic starts from rest.
        context.fx.reset()
        context.last = i
    }
    context.fx.processInPlace(buffers, frames: Int(framesOut.pointee), asbd: context.format, format: format)
}
