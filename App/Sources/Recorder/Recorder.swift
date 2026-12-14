import AVFoundation
import Foundation

/// Writes the processed frames and the camcorder's sound to a movie file.
/// Video arrives from the GPU completion thread, audio from the audio queue; both are
/// funnelled onto one writer queue.
final class Recorder {
    private let queue = DispatchQueue(label: "homegrain.writer")
    private let lock = NSLock()
    private var active = false

    private var writer: AVAssetWriter?
    private var videoIn: AVAssetWriterInput?
    private var audioIn: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var sessionStarted = false
    private var firstTime = CMTime.invalid
    private var lastVideoTime = CMTime.invalid
    private var url: URL?
    private var audioRate: Double = 0

    /// True between start() and stop(): cheap to check from any thread.
    var isActive: Bool {
        lock.lock(); defer { lock.unlock() }
        return active
    }

    private func setActive(_ v: Bool) {
        lock.lock(); active = v; lock.unlock()
    }

    enum Failure: Error { case writer }

    /// Opens a new file. `sampleRate` is the microphone's, or nil to record picture only.
    func start(url: URL, format: TapeFormat, sampleRate: Double?) throws {
        try? FileManager.default.removeItem(at: url)
        guard let w = try? AVAssetWriter(outputURL: url, fileType: .mov) else { throw Failure.writer }
        let (width, height) = format.outputSize
        let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: Self.videoSettings(format))
        vIn.expectsMediaDataInRealTime = true
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ]
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vIn, sourcePixelBufferAttributes: attrs)
        guard w.canAdd(vIn) else { throw Failure.writer }
        w.add(vIn)

        var aIn: AVAssetWriterInput?
        if let sr = sampleRate, sr.isFinite, sr >= 8000 {
            let audio: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVNumberOfChannelsKey: 1,
                AVSampleRateKey: sr,
                AVEncoderBitRateKey: format == .minidv ? 128_000 : 96_000,
            ]
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audio)
            input.expectsMediaDataInRealTime = true
            if w.canAdd(input) {
                w.add(input)
                aIn = input
            }
        }
        let rate = aIn == nil ? 0 : (sampleRate ?? 0)
        guard w.startWriting() else { throw Failure.writer }

        queue.sync {
            writer = w
            videoIn = vIn
            audioIn = aIn
            adaptor = ad
            sessionStarted = false
            firstTime = .invalid
            lastVideoTime = .invalid
            self.url = url
            audioRate = rate
        }
        setActive(true)
    }

    /// The tape's picture: the format's frame size and roughly its bandwidth.
    static func videoSettings(_ format: TapeFormat) -> [String: Any] {
        let (width, height) = format.outputSize
        let bitrate: Int
        switch format {
        case .vhsc: bitrate = 3_000_000
        case .hi8: bitrate = 4_500_000
        case .minidv: bitrate = 8_000_000
        case .pocket: bitrate = 1_400_000
        }
        return [
            AVVideoCodecKey: AVVideoCodecType.h264,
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
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ]
    }

    /// The tape's sound.
    static func audioSettings(_ format: TapeFormat, sampleRate: Double) -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: sampleRate,
            AVEncoderBitRateKey: format == .minidv ? 128_000 : 96_000,
        ]
    }

    func appendVideo(_ pb: CVPixelBuffer, at time: CMTime) {
        guard isActive, time.isValid else { return }
        queue.async { [self] in
            guard let writer, writer.status == .writing, let videoIn, let adaptor else { return }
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
            guard sessionStarted, let writer, writer.status == .writing, let audioIn else { return }
            // A route change (headphones, a Bluetooth mic) can change the rate mid-take;
            // appending the wrong rate would fail the whole file, so skip those buffers.
            if let d = CMSampleBufferGetFormatDescription(sample),
               let a = CMAudioFormatDescriptionGetStreamBasicDescription(d),
               abs(a.pointee.mSampleRate - audioRate) > 1 { return }
            let t = CMSampleBufferGetPresentationTimeStamp(sample)
            guard t.isValid, CMTimeCompare(t, firstTime) >= 0, audioIn.isReadyForMoreMediaData else { return }
            audioIn.append(sample)
        }
    }

    /// Closes the file. `done` runs on the main queue with the file and its length in
    /// seconds, or nil if nothing was recorded.
    func stop(_ done: @escaping (URL?, Double) -> Void) {
        setActive(false)
        queue.async { [self] in
            guard let writer else {
                DispatchQueue.main.async { done(nil, 0) }
                return
            }
            let file = url
            let length = (sessionStarted && lastVideoTime.isValid && firstTime.isValid)
                ? CMTimeGetSeconds(CMTimeSubtract(lastVideoTime, firstTime)) + 1.0 / 30.0 : 0
            let started = sessionStarted
            self.writer = nil
            videoIn?.markAsFinished()
            audioIn?.markAsFinished()
            videoIn = nil
            audioIn = nil
            adaptor = nil
            guard started, writer.status == .writing else {
                writer.cancelWriting()
                if let file { try? FileManager.default.removeItem(at: file) }
                DispatchQueue.main.async { done(nil, 0) }
                return
            }
            writer.endSession(atSourceTime: CMTimeAdd(lastVideoTime, CMTime(value: 1, timescale: 30)))
            writer.finishWriting {
                let ok = writer.status == .completed
                if !ok, let file { try? FileManager.default.removeItem(at: file) }
                let secs = length.isFinite ? max(length, 0) : 0
                DispatchQueue.main.async { done(ok ? file : nil, ok ? secs : 0) }
            }
        }
    }
}
