import AVFoundation
import Foundation

/// Gives the microphone a camcorder's sound: summed to mono, narrowed by the format's
/// bandwidth, an automatic gain control that pumps, a little motor hum and tape hiss.
/// Runs on the audio queue; keeps its filter state between buffers.
final class CamcorderAudio {
    struct Params {
        var highPass: Float
        var lowPass: Float
        var agcMax: Float
        var hum: Float
        var hiss: Float
        var drive: Float
    }

    static func params(_ f: TapeFormat) -> Params {
        switch f {
        case .vhsc: return Params(highPass: 150, lowPass: 8500, agcMax: 10, hum: 0.006, hiss: 0.006, drive: 1.6)
        case .hi8: return Params(highPass: 100, lowPass: 14000, agcMax: 7, hum: 0.004, hiss: 0.003, drive: 1.3)
        case .minidv: return Params(highPass: 60, lowPass: 18000, agcMax: 5, hum: 0.002, hiss: 0.0008, drive: 1.1)
        case .pocket: return Params(highPass: 220, lowPass: 11000, agcMax: 12, hum: 0, hiss: 0.002, drive: 1.5)
        }
    }

    private var hpIn: Float = 0, hpOut: Float = 0
    private var lp1: Float = 0, lp2: Float = 0
    private var env: Float = 0
    private var gain: Float = 1
    private var t: Double = 0
    private var rng: UInt32 = 0x2545_F491

    func reset() {
        hpIn = 0; hpOut = 0; lp1 = 0; lp2 = 0; env = 0; gain = 1; t = 0
    }

    /// A processed copy of `sample`, or nil if its layout isn't one we handle
    /// (the caller then writes the original).
    func process(_ sample: CMSampleBuffer, format: TapeFormat) -> CMSampleBuffer? {
        guard let desc = CMSampleBufferGetFormatDescription(sample),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(desc) else { return nil }
        let asbd = asbdPtr.pointee
        guard asbd.mFormatID == kAudioFormatLinearPCM, asbd.mSampleRate > 1000 else { return nil }
        let isFloat = asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0
        let bits = Int(asbd.mBitsPerChannel)
        let nonInterleaved = asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        let channels = Int(max(asbd.mChannelsPerFrame, 1))
        guard (isFloat && bits == 32) || (!isFloat && bits == 16) else { return nil }
        guard !nonInterleaved || channels == 1 else { return nil }
        let frames = CMSampleBufferGetNumSamples(sample)
        guard frames > 0 else { return nil }

        var abl = AudioBufferList()
        var block: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sample, bufferListSizeNeededOut: nil, bufferListOut: &abl,
            bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment, blockBufferOut: &block)
        guard status == noErr, let src = abl.mBuffers.mData else { return nil }
        let byteSize = Int(abl.mBuffers.mDataByteSize)
        let bytesPerSample = bits / 8
        let frameCount = min(frames, byteSize / max(bytesPerSample * channels, 1))
        guard frameCount > 0 else { return nil }

        var out = [UInt8](repeating: 0, count: byteSize)
        let c = coeffs(format, sampleRate: asbd.mSampleRate)

        out.withUnsafeMutableBytes { dstRaw in
            guard let dst = dstRaw.baseAddress else { return }
            for f in 0..<frameCount {
                // mono sum
                var m: Float = 0
                for ch in 0..<channels {
                    let i = f * channels + ch
                    if isFloat {
                        m += src.load(fromByteOffset: i * 4, as: Float.self)
                    } else {
                        m += Float(src.load(fromByteOffset: i * 2, as: Int16.self)) / 32768
                    }
                }
                let y = step(m / Float(channels), c)
                for ch in 0..<channels {
                    let i = f * channels + ch
                    if isFloat {
                        dst.storeBytes(of: y, toByteOffset: i * 4, as: Float.self)
                    } else {
                        let v = Int16(max(-32767, min(32767, y * 32767)))
                        dst.storeBytes(of: v, toByteOffset: i * 2, as: Int16.self)
                    }
                }
            }
        }

        var outBlock: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: byteSize,
                                                 blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
                                                 offsetToData: 0, dataLength: byteSize,
                                                 flags: kCMBlockBufferAssureMemoryNowFlag,
                                                 blockBufferOut: &outBlock) == kCMBlockBufferNoErr,
              let outBlock else { return nil }
        let copied: OSStatus = out.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(with: base, blockBuffer: outBlock, offsetIntoDestination: 0, dataLength: byteSize)
        }
        guard copied == kCMBlockBufferNoErr else { return nil }
        var result: CMSampleBuffer?
        let made = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault, dataBuffer: outBlock, formatDescription: desc,
            sampleCount: frames, presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(sample),
            packetDescriptions: nil, sampleBufferOut: &result)
        return made == noErr ? result : nil
    }

    /// Filter settings for one format at one sample rate.
    struct Coeffs {
        let p: Params
        let dt: Float
        let lpA: Float
        let hpA: Float
        let atk: Float, rel: Float
        let gainDown: Float, gainUp: Float
        let norm: Float
    }

    func coeffs(_ format: TapeFormat, sampleRate: Double) -> Coeffs {
        let p = Self.params(format)
        let sr = Float(sampleRate.isFinite && sampleRate > 1000 ? sampleRate : 44_100)
        let dt = 1 / sr
        let rc = 1 / (2 * .pi * p.highPass)
        return Coeffs(p: p, dt: dt, lpA: 1 - expf(-2 * .pi * p.lowPass / sr), hpA: rc / (rc + dt),
                      atk: 1 - expf(-dt / 0.005), rel: 1 - expf(-dt / 0.6),
                      gainDown: 1 - expf(-dt / 0.03), gainUp: 1 - expf(-dt / 1.6),
                      norm: tanhf(p.drive))
    }

    /// One mono sample through the camcorder's mic.
    @inline(__always)
    func step(_ input: Float, _ c: Coeffs) -> Float {
        var m = input.isFinite ? input : 0
        let p = c.p
        // the mic hears the transport motor
        if p.hum > 0 {
            let w = 2 * Double.pi * t
            let motor = sin(w * 29.97) * 0.6 + sin(w * 59.94) * 0.3
                + sin(w * 1850 * (1 + 0.003 * sin(w * 0.7))) * 0.08
            m += Float(motor) * p.hum / 3
        }
        t += Double(c.dt)
        if t > 3600 { t -= 3600 }

        // thin camcorder mic: high-pass, then the format's bandwidth
        hpOut = c.hpA * (hpOut + m - hpIn)
        hpIn = m
        lp1 += c.lpA * (hpOut - lp1)
        lp2 += c.lpA * (lp1 - lp2)
        var y = lp2

        // automatic gain control: quick to duck, slow to come back (the pumping)
        let level = abs(y)
        env += (level > env ? c.atk : c.rel) * (level - env)
        let want = min(0.22 / max(env, 0.0025), p.agcMax)
        gain += (want < gain ? c.gainDown : c.gainUp) * (want - gain)
        y *= gain

        // tape hiss, then soft saturation
        rng = rng &* 1_664_525 &+ 1_013_904_223
        y += (Float(rng >> 8) / Float(1 << 24) - 0.5) * 2 * p.hiss
        y = tanhf(y * p.drive) / c.norm
        return y.isFinite ? y : 0
    }

    /// Float audio in place, as a player hands it over (each channel its own buffer, or
    /// interleaved): every channel gets the same camcorder mono.
    func processInPlace(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int, asbd: AudioStreamBasicDescription,
                        format: TapeFormat) {
        guard frames > 0, asbd.mFormatID == kAudioFormatLinearPCM,
              asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0, asbd.mBitsPerChannel == 32 else { return }
        let c = coeffs(format, sampleRate: asbd.mSampleRate)
        let buffers = UnsafeMutableAudioBufferListPointer(list)
        if asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0 {
            let chans: [UnsafeMutablePointer<Float>] = buffers.compactMap { b in
                guard let d = b.mData, Int(b.mDataByteSize) >= frames * 4 else { return nil }
                return d.assumingMemoryBound(to: Float.self)
            }
            guard !chans.isEmpty else { return }
            let n = Float(chans.count)
            for f in 0..<frames {
                var m: Float = 0
                for ch in chans { m += ch[f] }
                let y = step(m / n, c)
                for ch in chans { ch[f] = y }
            }
        } else {
            guard let b = buffers.first, let d = b.mData else { return }
            let channels = Int(max(b.mNumberChannels, 1))
            let count = min(frames, Int(b.mDataByteSize) / (4 * channels))
            let x = d.assumingMemoryBound(to: Float.self)
            for f in 0..<count {
                var m: Float = 0
                for ch in 0..<channels { m += x[f * channels + ch] }
                let y = step(m / Float(channels), c)
                for ch in 0..<channels { x[f * channels + ch] = y }
            }
        }
    }
}
