import AVFoundation
import XCTest
@testable import Homegrain

/// A library folder of its own for each test, and small real movies to put in it.
class LibraryCase: XCTestCase {
    var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("lib-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        TapeLibrary.rootOverride = root
    }

    override func tearDownWithError() throws {
        TapeLibrary.rootOverride = nil
        try? FileManager.default.removeItem(at: root)
    }

    var clipsFolder: URL { TapeLibrary.clipFolder }

    func date(_ day: Int, _ hour: Int = 12) -> Date {
        Calendar.current.date(from: DateComponents(year: 1996, month: 7, day: day, hour: hour)) ?? Date()
    }

    /// A take recorded the way the app does it, grey frames and a tone.
    @discardableResult
    func film(_ name: String = UUID().uuidString + "-original.mov", seconds: Double = 1.5, width: Int = 960, height: Int = 720,
              sound: Bool = true) async throws -> URL {
        let url = clipsFolder.appendingPathComponent(name)
        try await Self.writeMovie(to: url, seconds: seconds, width: width, height: height, sound: sound)
        return url
    }

    func clip(_ day: Int, seconds: Double = 1.5, format: TapeFormat = .vhsc, sound: Bool = true) async throws -> Clip {
        let url = try await film(seconds: seconds, sound: sound)
        return Clip(file: url.lastPathComponent, duration: seconds, recordedAt: date(day), format: format,
                    original: url.lastPathComponent, look: ClipLook(format: format))
    }

    static func writeMovie(to url: URL, seconds: Double, width: Int, height: Int, sound: Bool) async throws {
        try? FileManager.default.removeItem(at: url)
        let w = try AVAssetWriter(outputURL: url, fileType: .mov)
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height])
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height])
        w.add(v)
        var a: AVAssetWriterInput?
        if sound {
            let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 1, AVSampleRateKey: 44_100, AVEncoderBitRateKey: 96_000])
            w.add(i)
            a = i
        }
        XCTAssertTrue(w.startWriting())
        w.startSession(atSourceTime: .zero)
        let frames = Int(seconds * 30)
        for n in 0..<frames {
            while !v.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            ad.append(try XCTUnwrap(picture(width, height, grey: 90)), withPresentationTime: CMTime(value: CMTimeValue(n), timescale: 30))
            if let a, n % 3 == 0 {
                while !a.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
                a.append(try tone(from: n * 1470, count: 1470 * min(3, frames - n)))
            }
        }
        v.markAsFinished()
        a?.markAsFinished()
        await w.finishWriting()
        XCTAssertEqual(w.status, .completed, "\(String(describing: w.error))")
    }

    static func picture(_ w: Int, _ h: Int, grey: UInt8) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &pb)
        guard let pb else { return nil }
        CVPixelBufferLockBaseAddress(pb, [])
        memset(CVPixelBufferGetBaseAddress(pb), Int32(grey), CVPixelBufferGetDataSize(pb))
        CVPixelBufferUnlockBaseAddress(pb, [])
        return pb
    }

    static func tone(from start: Int, count: Int) throws -> CMSampleBuffer {
        var asbd = AudioStreamBasicDescription(mSampleRate: 44_100, mFormatID: kAudioFormatLinearPCM,
                                               mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                                               mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1,
                                               mBitsPerChannel: 16, mReserved: 0)
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                       magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        let samples = (0..<count).map { Int16(9000 * sin(Double(start + $0) * 2 * .pi * 440 / 44_100)) }
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: count * 2, blockAllocator: nil,
                                           customBlockSource: nil, offsetToData: 0, dataLength: count * 2, flags: 0, blockBufferOut: &block)
        let b = try XCTUnwrap(block)
        samples.withUnsafeBytes { raw in
            _ = CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: b, offsetIntoDestination: 0, dataLength: count * 2)
        }
        var out: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: b, formatDescription: try XCTUnwrap(format),
                                                             sampleCount: count, presentationTimeStamp: CMTime(value: CMTimeValue(start), timescale: 44_100),
                                                             packetDescriptions: nil, sampleBufferOut: &out)
        return try XCTUnwrap(out)
    }
}

struct Seen {
    var seconds = 0.0, sound = 0.0
    var size = CGSize.zero
    var frames = 0
    var loudest: Int16 = 0
}

/// Reads a movie from start to end with the system's own reader: what any player would get.
func look(at url: URL) async throws -> Seen {
    let asset = AVURLAsset(url: url)
    var s = Seen()
    s.seconds = CMTimeGetSeconds(try await asset.load(.duration))
    let v = try await asset.loadTracks(withMediaType: .video)
    let track = try XCTUnwrap(v.first)
    s.size = try await track.load(.naturalSize)
    let r = try AVAssetReader(asset: asset)
    let vo = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    r.add(vo)
    var ao: AVAssetReaderTrackOutput?
    if let a = try await asset.loadTracks(withMediaType: .audio).first {
        s.sound = CMTimeGetSeconds(try await a.load(.timeRange).duration)
        let o = AVAssetReaderTrackOutput(track: a, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16,
                                                                    AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
                                                                    AVLinearPCMIsNonInterleaved: false])
        r.add(o)
        ao = o
    }
    XCTAssertTrue(r.startReading())
    while let b = vo.copyNextSampleBuffer() { if CMSampleBufferGetImageBuffer(b) != nil { s.frames += 1 } }
    while let b = ao?.copyNextSampleBuffer() {
        guard let d = CMSampleBufferGetDataBuffer(b) else { continue }
        var data = [Int16](repeating: 0, count: CMBlockBufferGetDataLength(d) / 2)
        CMBlockBufferCopyDataBytes(d, atOffset: 0, dataLength: data.count * 2, destination: &data)
        s.loudest = max(s.loudest, data.map { $0 == .min ? .max : abs($0) }.max() ?? 0)
    }
    XCTAssertEqual(r.status, .completed)
    return s
}
