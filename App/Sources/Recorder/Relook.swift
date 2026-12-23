import AVFoundation
import CoreImage
import Foundation
import UIKit

/// Bakes a clip's look into a new file, for saving out: picture through the look renderer,
/// sound through the camcorder's mic, the take's fades and wobble from its log, the date as
/// it was when it was shot. The original (no look) comes out cropped to 4:3 only.
enum Relook {
    /// `from`/`to`: the part of the take to make, in seconds (nil: all of it).
    static func render(original: URL, look: ClipLook, recordedAt: Date, from: Double = 0, until end: Double? = nil, to out: URL,
                       stop: StopFlag = StopFlag(), progress: @escaping (Double) -> Void = { _ in }) async -> Bool {
        guard FileManager.default.fileExists(atPath: original.path) else { return false }
        let format = look.format ?? .minidv
        let asset = AVURLAsset(url: original)
        guard let video = (try? await asset.loadTracks(withMediaType: .video))?.first else { return false }
        let audio = (try? await asset.loadTracks(withMediaType: .audio))?.first
        let duration = (try? await asset.load(.duration)).map(CMTimeGetSeconds) ?? 0
        var sampleRate = 44_100.0
        if let audio, let desc = (try? await audio.load(.formatDescriptions))?.first,
           let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc), asbd.pointee.mSampleRate >= 8000 {
            sampleRate = asbd.pointee.mSampleRate
        }
        let log = TakeLog.load(for: original)
        return await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let ok = run(asset: asset, video: video, audio: audio, duration: duration, sampleRate: sampleRate,
                             format: format, look: look, log: log, recordedAt: recordedAt,
                             from: from.isFinite ? max(from, 0) : 0, end: end, out: out, stop: stop, progress: progress)
                done.resume(returning: ok)
            }
        }
    }

    private static func run(asset: AVURLAsset, video: AVAssetTrack, audio: AVAssetTrack?, duration: Double,
                            sampleRate: Double, format: TapeFormat, look: ClipLook, log: TakeLog?,
                            recordedAt: Date, from: Double, end: Double?, out: URL, stop: StopFlag,
                            progress: @escaping (Double) -> Void) -> Bool {
        guard let renderer = LookRenderer(), let reader = try? AVAssetReader(asset: asset) else { return false }
        let videoOut = AVAssetReaderTrackOutput(track: video, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        videoOut.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOut) else { return false }
        reader.add(videoOut)
        var audioOut: AVAssetReaderTrackOutput?
        if let audio {
            let o = AVAssetReaderTrackOutput(track: audio, outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ])
            if reader.canAdd(o) {
                reader.add(o)
                audioOut = o
            }
        }

        try? FileManager.default.removeItem(at: out)
        guard let writer = try? AVAssetWriter(outputURL: out, fileType: .mov) else { return false }
        let (w, h) = format.outputSize
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: Recorder.videoSettings(format))
        videoIn.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoIn, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w,
            kCVPixelBufferHeightKey as String: h,
        ])
        guard writer.canAdd(videoIn) else { return false }
        writer.add(videoIn)
        var audioIn: AVAssetWriterInput?
        if audioOut != nil {
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: Recorder.audioSettings(format, sampleRate: sampleRate))
            a.expectsMediaDataInRealTime = false
            if writer.canAdd(a) {
                writer.add(a)
                audioIn = a
            }
        }
        if audioIn == nil { audioOut = nil }

        // When it was shot travels with the file (and nothing else does: no place, no phone).
        writer.metadata = [Self.dateItem(recordedAt.addingTimeInterval(from))]

        let until = end.map { $0.isFinite ? $0 : duration } ?? duration
        if from > 0 || end != nil {
            if until > from + 0.05 {
                reader.timeRange = CMTimeRange(start: CMTime(seconds: from, preferredTimescale: 600),
                                               end: CMTime(seconds: until, preferredTimescale: 600))
            }
        }
        guard reader.startReading() else { return false }
        // The first frame sets where the new file starts.
        guard let firstSample = videoOut.copyNextSampleBuffer() else {
            reader.cancelReading()
            return false
        }
        let first = CMSampleBufferGetPresentationTimeStamp(firstSample)
        guard first.isValid, writer.startWriting() else {
            reader.cancelReading()
            return false
        }
        writer.startSession(atSourceTime: first)

        let group = DispatchGroup()
        let state = RelookState(first: firstSample)

        // Picture
        group.enter()
        let vq = DispatchQueue(label: "homegrain.relook.video")
        let aq = DispatchQueue(label: "homegrain.relook.audio")
        videoIn.requestMediaDataWhenReady(on: vq) {
            while videoIn.isReadyForMoreMediaData, !state.videoDone {
                if stop.isSet { state.fail() }
                let next = state.takePending() ?? videoOut.copyNextSampleBuffer()
                guard !state.broken, let sample = next, let pb = CMSampleBufferGetImageBuffer(sample) else {
                    state.videoDone = true
                    videoIn.markAsFinished()
                    group.leave()
                    return
                }
                let pts = CMSampleBufferGetPresentationTimeStamp(sample)
                let secs = CMTimeGetSeconds(CMTimeSubtract(pts, first))
                // Seconds into the take, wherever the scene starts.
                let s = (secs.isFinite ? max(secs, 0) : 0) + from
                let input = look.input(at: s, recordedAt: recordedAt, log: log)
                let sema = DispatchSemaphore(value: 0)
                var made: CVPixelBuffer?
                let sent = renderer.render(pb, input: input) { outPB in
                    made = outPB
                    sema.signal()
                }
                // The GPU stops when the app goes to the background: give up rather than hang.
                guard sent, sema.wait(timeout: .now() + 3) == .success, let made else {
                    state.fail()
                    continue
                }
                if !adaptor.append(made, withPresentationTime: pts) {
                    state.fail()
                    continue
                }
                state.moved()
                if until > from { progress(max(0, min((s - from) / (until - from), 1))) }
            }
        }

        // Sound
        if let audioOut, let audioIn {
            group.enter()
            let fx = CamcorderAudio()
            audioIn.requestMediaDataWhenReady(on: aq) {
                while audioIn.isReadyForMoreMediaData, !state.audioDone {
                    guard !state.broken, let sample = audioOut.copyNextSampleBuffer() else {
                        state.audioDone = true
                        audioIn.markAsFinished()
                        group.leave()
                        return
                    }
                    let sound = look.format == nil ? sample : (fx.process(sample, format: format) ?? sample)
                    if audioIn.append(sound) { state.moved() } else { state.fail() }
                }
            }
        }

        // An input whose writer has failed is never asked for more, so waiting on the inputs
        // alone could be for ever. Watch the work instead, and give up on it if it fails, is
        // stopped, or stands still. (Counted in turns, not time: a phone asleep isn't a stall.)
        var seen = -1, still = 0
        while group.wait(timeout: .now() + 0.25) == .timedOut {
            let n = state.count
            still = n == seen ? still + 1 : 0
            seen = n
            guard state.broken || stop.isSet || writer.status != .writing || still >= 160 else { continue }
            if !stop.isSet {
                NSLog("Relook gave up after %d buffers: reader %d %@, writer %d %@, picture ready %d done %d, sound ready %d done %d", n,
                      reader.status.rawValue, String(describing: reader.error), writer.status.rawValue, String(describing: writer.error),
                      videoIn.isReadyForMoreMediaData ? 1 : 0, state.videoDone ? 1 : 0,
                      audioIn?.isReadyForMoreMediaData == true ? 1 : 0, state.audioDone ? 1 : 0)
            }
            state.fail()
            reader.cancelReading()
            // On each input's own queue, so nothing is still being appended after this.
            vq.sync {
                if !state.videoDone { state.videoDone = true; group.leave() }
            }
            aq.sync {
                if audioIn != nil, !state.audioDone { state.audioDone = true; group.leave() }
            }
            break
        }
        if state.broken || stop.isSet || reader.status == .failed || writer.status == .failed {
            reader.cancelReading()
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: out)
            return false
        }
        let finished = DispatchSemaphore(value: 0)
        writer.finishWriting { finished.signal() }
        finished.wait()
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: out)
            return false
        }
        return true
    }

    static func dateItem(_ date: Date) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = .quickTimeMetadataCreationDate
        item.dataType = kCMMetadataBaseDataType_UTF8 as String
        item.value = ISO8601DateFormatter().string(from: date) as NSString
        return item
    }
}

/// Asks work on other queues to stop.
final class StopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var on = false
    var isSet: Bool {
        lock.lock(); defer { lock.unlock() }
        return on
    }
    func set() { lock.lock(); on = true; lock.unlock() }
}

/// Where a re-render has got to, shared by its picture and sound queues. Each flag is
/// touched by one queue only; `broken` by both, under the lock.
private final class RelookState: @unchecked Sendable {
    private let lock = NSLock()
    private var failed = false
    private var pending: CMSampleBuffer?
    private var done = 0
    var videoDone = false
    var audioDone = false

    init(first: CMSampleBuffer) { pending = first }

    var broken: Bool {
        lock.lock(); defer { lock.unlock() }
        return failed
    }

    func fail() {
        lock.lock(); failed = true; lock.unlock()
    }

    /// Buffers written so far, picture and sound.
    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return done
    }

    func moved() {
        lock.lock(); done += 1; lock.unlock()
    }

    func takePending() -> CMSampleBuffer? {
        defer { pending = nil }
        return pending
    }
}

/// Lays a look on single stills (thumbnails, the look editor's preview), one at a time.
final class StillLook: @unchecked Sendable {
    static let shared = StillLook()
    private let queue = DispatchQueue(label: "homegrain.stills")
    private let renderer = LookRenderer()
    private let context = CIContext()

    /// Blocks while the GPU works: call it off the main thread.
    func render(_ cg: CGImage, look: ClipLook, date: Date) -> UIImage? {
        queue.sync {
            guard let renderer, let pb = Self.pixelBuffer(cg) else { return nil }
            var input = look.input(at: 0, recordedAt: date, log: nil)
            input.noHistory = true
            let sema = DispatchSemaphore(value: 0)
            let box = PixelBox()
            let sent = renderer.render(pb, input: input) { out in
                box.value = out
                sema.signal()
            }
            guard sent, sema.wait(timeout: .now() + 2) == .success, let made = box.value else { return nil }
            let ci = CIImage(cvPixelBuffer: made)
            guard let out = context.createCGImage(ci, from: ci.extent) else { return nil }
            return UIImage(cgImage: out)
        }
    }

    static func pixelBuffer(_ cg: CGImage) -> CVPixelBuffer? {
        let w = cg.width, h = cg.height
        guard w >= 2, h >= 2 else { return nil }
        let attrs: [String: Any] = [
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ]
        var pb: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, w, h, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb) == kCVReturnSuccess,
              let pb else { return nil }
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return pb
    }
}

private final class PixelBox: @unchecked Sendable {
    var value: CVPixelBuffer?
}
