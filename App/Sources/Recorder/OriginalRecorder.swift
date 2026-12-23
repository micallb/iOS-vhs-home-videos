import AVFoundation
import Foundation

/// Writes the camera's own picture and the microphone as they are, at full quality. This
/// is the only file a take makes: the look is laid on as it plays, and baked in only when
/// a video is saved out with it. The file is opened at the first frame, so it takes
/// whatever size and way up the camera is giving.
final class OriginalRecorder {
    private let queue = DispatchQueue(label: "homegrain.original")
    private let lock = NSLock()
    private var active = false
    private var stuck = false

    private var writer: AVAssetWriter?
    private var videoIn: AVAssetWriterInput?
    private var audioIn: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var sessionStarted = false
    private var failed = false
    private var firstTime = CMTime.invalid
    private var lastVideoTime = CMTime.invalid
    private var url: URL?
    private var sampleRate: Double?
    private var openW = 0, openH = 0

    var isActive: Bool {
        lock.lock(); defer { lock.unlock() }
        return active
    }

    /// The file has stopped taking frames mid-take (usually a full phone).
    var hasFailed: Bool {
        lock.lock(); defer { lock.unlock() }
        return stuck
    }

    private func setStuck(_ v: Bool) {
        lock.lock(); stuck = v; lock.unlock()
    }

    private func setActive(_ v: Bool) {
        lock.lock(); active = v; lock.unlock()
    }

    func start(url: URL, sampleRate: Double?) {
        queue.sync {
            try? FileManager.default.removeItem(at: url)
            writer = nil
            videoIn = nil
            audioIn = nil
            adaptor = nil
            sessionStarted = false
            failed = false
            firstTime = .invalid
            lastVideoTime = .invalid
            self.url = url
            self.sampleRate = sampleRate
        }
        setStuck(false)
        setActive(true)
    }

    static func bitrate(pixels: Double) -> Double { min(max(pixels * 30 * 0.18, 4_000_000), 40_000_000) }
    /// At the size the camera is asked for.
    static var usualBitrate: Double { bitrate(pixels: 1920 * 1440) }

    /// Opens the file for frames of this size.
    private func open(width: Int, height: Int) -> Bool {
        guard let url, width >= 16, height >= 16, let w = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return false }
        // The file is made whole every few seconds, so a take that's cut off (the app quits,
        // the battery dies) still opens up to there.
        w.movieFragmentInterval = CMTime(value: 4, timescale: 1)
        // Every phone iOS 17 runs on encodes HEVC in hardware.
        let bitrate = Int(Self.bitrate(pixels: Double(width * height)))
        let video: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate,
                AVVideoExpectedSourceFrameRateKey: 30,
                AVVideoMaxKeyFrameIntervalKey: 30,
            ],
        ]
        let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: video)
        vIn.expectsMediaDataInRealTime = true
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ]
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vIn, sourcePixelBufferAttributes: attrs)
        guard w.canAdd(vIn) else { return false }
        w.add(vIn)
        if let sr = sampleRate, sr.isFinite, sr >= 8000 {
            let audio: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVNumberOfChannelsKey: 1,
                AVSampleRateKey: sr,
                AVEncoderBitRateKey: 160_000,
            ]
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audio)
            input.expectsMediaDataInRealTime = true
            if w.canAdd(input) {
                w.add(input)
                audioIn = input
            }
        }
        guard w.startWriting() else { return false }
        writer = w
        videoIn = vIn
        adaptor = ad
        openW = width
        openH = height
        return true
    }

    func appendVideo(_ pb: CVPixelBuffer, at time: CMTime) {
        guard isActive, time.isValid else { return }
        queue.async { [self] in
            guard !failed else { return }
            if writer == nil {
                guard open(width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb)) else {
                    failed = true
                    setStuck(true)
                    return
                }
            }
            guard let writer, let videoIn, let adaptor else { return }
            guard writer.status == .writing else {
                setStuck(true)
                return
            }
            // The camera turned mid-take: the file keeps the size it opened with.
            guard CVPixelBufferGetWidth(pb) == openW, CVPixelBufferGetHeight(pb) == openH else { return }
            if !sessionStarted {
                writer.startSession(atSourceTime: time)
                sessionStarted = true
                firstTime = time
            }
            if lastVideoTime.isValid, CMTimeCompare(time, lastVideoTime) <= 0 { return }
            guard videoIn.isReadyForMoreMediaData else { return }
            if adaptor.append(pb, withPresentationTime: time) { lastVideoTime = time }
        }
    }

    func appendAudio(_ sample: CMSampleBuffer) {
        guard isActive else { return }
        queue.async { [self] in
            guard sessionStarted, let writer, writer.status == .writing, let audioIn, let sampleRate else { return }
            if let d = CMSampleBufferGetFormatDescription(sample),
               let a = CMAudioFormatDescriptionGetStreamBasicDescription(d),
               abs(a.pointee.mSampleRate - sampleRate) > 1 { return }
            let t = CMSampleBufferGetPresentationTimeStamp(sample)
            guard t.isValid, CMTimeCompare(t, firstTime) >= 0, audioIn.isReadyForMoreMediaData else { return }
            audioIn.append(sample)
        }
    }

    /// Closes the file; `done` runs on the main queue with whether it closed cleanly, and its
    /// length in seconds. A file that holds any picture is never deleted here, however it
    /// ended: whoever asked decides what can be saved of it.
    func stop(_ done: @escaping (Bool, Double) -> Void) {
        setActive(false)
        queue.async { [self] in
            let file = url
            guard let writer else {
                if let file { try? FileManager.default.removeItem(at: file) }
                DispatchQueue.main.async { done(false, 0) }
                return
            }
            let started = sessionStarted
            let last = lastVideoTime
            let length = (started && last.isValid && firstTime.isValid)
                ? CMTimeGetSeconds(CMTimeSubtract(last, firstTime)) + 1.0 / 30.0 : 0
            let secs = length.isFinite ? max(length, 0) : 0
            self.writer = nil
            if writer.status == .writing {
                videoIn?.markAsFinished()
                audioIn?.markAsFinished()
            }
            videoIn = nil
            audioIn = nil
            adaptor = nil
            guard started, last.isValid else {
                // Not one frame arrived: there's nothing to keep.
                writer.cancelWriting()
                if let file { try? FileManager.default.removeItem(at: file) }
                DispatchQueue.main.async { done(false, 0) }
                return
            }
            guard writer.status == .writing else {
                DispatchQueue.main.async { done(false, secs) }
                return
            }
            writer.endSession(atSourceTime: CMTimeAdd(last, CMTime(value: 1, timescale: 30)))
            writer.finishWriting {
                let ok = writer.status == .completed
                DispatchQueue.main.async { done(ok, secs) }
            }
        }
    }
}

/// What the camcorder was doing frame by frame while a take ran: the gyro's pull on the
/// rolling shutter, the fader, night mode. Kept beside the original, so a look made again
/// later moves the way the first one did.
struct TakeLog: Codable {
    var t: [Float] = []
    var skew: [Float] = []
    var fade: [Float] = []
    var night: [Bool] = []

    /// The frame nearest `seconds` into the take.
    func at(_ seconds: Double) -> (skew: Float, fade: Float, night: Bool) {
        guard !t.isEmpty, t.count == skew.count, t.count == fade.count, t.count == night.count else { return (0, 0, false) }
        let s = Float(seconds.isFinite ? seconds : 0)
        var lo = 0, hi = t.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if t[mid] < s { lo = mid + 1 } else { hi = mid }
        }
        if lo > 0, abs(t[lo - 1] - s) < abs(t[lo] - s) { lo -= 1 }
        return (skew[lo], fade[lo], night[lo])
    }

    static func url(for original: URL) -> URL {
        original.deletingPathExtension().appendingPathExtension("json")
    }

    static func load(for original: URL) -> TakeLog? {
        guard let data = try? Data(contentsOf: url(for: original)) else { return nil }
        return try? JSONDecoder().decode(TakeLog.self, from: data)
    }
}

/// Collects a TakeLog from the video queue.
final class TakeLogger {
    private let lock = NSLock()
    private var log = TakeLog()
    private var first = CMTime.invalid
    private var running = false

    func begin() {
        lock.lock()
        log = TakeLog()
        first = .invalid
        running = true
        lock.unlock()
    }

    func note(_ time: CMTime, _ input: LookInput) {
        lock.lock(); defer { lock.unlock() }
        guard running, time.isValid else { return }
        if !first.isValid { first = time }
        let s = CMTimeGetSeconds(CMTimeSubtract(time, first))
        guard s.isFinite, log.t.count < 200_000 else { return }
        log.t.append(Float(s))
        log.skew.append(input.skew.isFinite ? input.skew : 0)
        log.fade.append(input.fade.isFinite ? input.fade : 0)
        log.night.append(input.night)
    }

    func end() -> TakeLog {
        lock.lock(); defer { lock.unlock() }
        running = false
        return log
    }
}
