import Foundation
import Metal
import QuartzCore
import CoreVideo

/// What the camcorder is set to, read by the renderer for every frame.
struct LookInput {
    var format: TapeFormat = .vhsc
    var stampOn = true
    /// Seconds added to the real clock (the camcorder's own clock can be set).
    var clockOffset: TimeInterval = 0
    /// Rolling-shutter skew from the gyro, in output pixels before the format's factor.
    var skew: Float = 0
    var zoom: Double = 1
    /// The fader: 0 is a clear picture, 1 is black.
    var fade: Float = 0
    /// Infrared-style night mode: green, grainy, gained up.
    var night = false
    /// The viewfinder is a little black-and-white tube (the tape still gets colour).
    var monoFinder = false
    /// How strongly the look is laid on.
    var tweaks = LookTweaks()
    /// The date to burn in; nil is now (a recorded clip gives the time it was shot).
    var stampDate: Date?
    /// No look at all: the picture only cropped to 4:3 and sized, for the original.
    var clean = false
    /// A single still: nothing carried over from the frame before.
    var noHistory = false
}

/// Thread-safe holder for the current LookInput (UI writes, video queue reads).
final class LookBox {
    private let lock = NSLock()
    private var value = LookInput()

    var current: LookInput {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    func update(_ change: (inout LookInput) -> Void) {
        lock.lock()
        change(&value)
        lock.unlock()
    }
}

// Keep in step with Shaders.metal (all floats, same order).
private struct SourceUniforms {
    var cropX: Float = 0, cropY: Float = 0, cropW: Float = 1, cropH: Float = 1
    var stampX: Float = 0, stampY: Float = 0, stampW: Float = 0, stampH: Float = 0
    var stampOn: Float = 0, outW: Float = 1, outH: Float = 1, pad: Float = 0
}

private struct TapeUniforms {
    var width: Float = 1, height: Float = 1, time: Float = 0, frame: Float = 0
    var lumaBlur: Float = 0, chromaBlur: Float = 0, chromaShift: Float = 0, chromaLag: Float = 0
    var sharpen: Float = 0, noise: Float = 0, chromaNoise: Float = 0, saturation: Float = 1
    var warmth: Float = 0, blackLift: Float = 0, highlightClip: Float = 0, headSwitch: Float = 0
    var wobble: Float = 0, dropout: Float = 0, interlace: Float = 0, blockSoft: Float = 0
    var crunch: Float = 0, skew: Float = 0, vignette: Float = 0, gamma: Float = 1
    var bloom: Float = 0, hasPrev: Float = 0, fade: Float = 0, night: Float = 0

    init(_ p: LookParams, width: Int, height: Int, time: Float, frame: Float, skew: Float, hasPrev: Bool,
         fade: Float, night: Bool) {
        self.width = Float(width); self.height = Float(height)
        self.time = time; self.frame = frame
        lumaBlur = p.lumaBlur; chromaBlur = p.chromaBlur; chromaShift = p.chromaShift; chromaLag = p.chromaLag
        sharpen = p.sharpen; noise = p.noise; chromaNoise = p.chromaNoise; saturation = p.saturation
        warmth = p.warmth; blackLift = p.blackLift; highlightClip = p.highlightClip; headSwitch = p.headSwitch
        wobble = p.wobble; dropout = p.dropout; interlace = p.interlace; blockSoft = p.blockSoft
        crunch = p.crunch; vignette = p.vignette; gamma = p.gamma; bloom = p.bloom
        let s = skew * p.rollingShutter
        self.skew = s.isFinite ? max(-40, min(40, s)) : 0
        self.hasPrev = hasPrev ? 1 : 0
        self.fade = fade.isFinite ? max(0, min(fade, 1)) : 0
        self.night = night ? 1 : 0
    }
}

/// The look, in Metal: camera frame → 4:3 crop with the date burned in → the format's
/// tape picture → viewfinder (and, when recording, the frame that gets written).
final class LookRenderer {
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let sourcePipeline: MTLRenderPipelineState
    private let tapePipeline: MTLRenderPipelineState
    private let displayPipeline: MTLRenderPipelineState
    private var textureCache: CVMetalTextureCache?

    private var pool: CVPixelBufferPool?
    private var poolW = 0, poolH = 0
    private var sourceTexture: MTLTexture?
    private var previous: Frame?
    private var stampKey = ""
    private var stamp: (texture: MTLTexture, width: Int, height: Int)?
    private var frameCount: Float = 0
    private let start = CACurrentMediaTime()

    private let layerLock = NSLock()
    private struct WeakLayer { weak var layer: CAMetalLayer? }
    /// Every viewfinder currently on screen, newest last. The newest one shows the picture;
    /// when it goes, the one before it takes over, so a view on its way out never leaves
    /// the picture with nowhere to go.
    private var screens: [WeakLayer] = []

    /// A Metal texture that views a CVPixelBuffer; the CVMetalTexture must outlive GPU use.
    struct Frame {
        let pixelBuffer: CVPixelBuffer
        let texture: MTLTexture
        let cvTexture: CVMetalTexture
    }

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let lib = device.makeDefaultLibrary(),
              let vtx = lib.makeFunction(name: "fullscreen_vertex"),
              let src = lib.makeFunction(name: "source_fragment"),
              let tape = lib.makeFunction(name: "tape_fragment"),
              let disp = lib.makeFunction(name: "display_fragment") else { return nil }
        func pipeline(_ f: MTLFunction) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = vtx
            d.fragmentFunction = f
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        guard let p1 = pipeline(src), let p2 = pipeline(tape), let p3 = pipeline(disp) else { return nil }
        self.device = device
        self.queue = queue
        sourcePipeline = p1
        tapePipeline = p2
        displayPipeline = p3
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
        textureCache = cache
    }

    /// The viewfinder's layer, drawn into on the video queue.
    var layer: CAMetalLayer? {
        layerLock.lock(); defer { layerLock.unlock() }
        return screens.last(where: { $0.layer != nil })?.layer
    }

    /// A viewfinder came on screen: it shows the picture from now on.
    func claim(_ l: CAMetalLayer) {
        layerLock.lock()
        screens.removeAll { $0.layer == nil || $0.layer === l }
        screens.append(WeakLayer(layer: l))
        layerLock.unlock()
    }

    /// A viewfinder left the screen.
    func release(_ l: CAMetalLayer) {
        layerLock.lock()
        screens.removeAll { $0.layer == nil || $0.layer === l }
        layerLock.unlock()
    }

    /// Runs one camera frame through the look. Call on the camera's video queue.
    /// `finished` gets the processed frame once the GPU is done with it.
    /// Returns whether the frame went to the GPU; `finished` is called only if it did and
    /// the GPU got through it.
    @discardableResult
    func render(_ camera: CVPixelBuffer, input: LookInput, finished: ((CVPixelBuffer) -> Void)? = nil) -> Bool {
        let sw = CGFloat(CVPixelBufferGetWidth(camera)), sh = CGFloat(CVPixelBufferGetHeight(camera))
        guard sw >= 2, sh >= 2, let cam = wrap(camera) else { return false }
        let format = input.format
        let (ow, oh) = format.outputSize
        guard let out = makeOutput(width: ow, height: oh),
              let srcTex = sourceTarget(width: ow, height: oh),
              let cmd = queue.makeCommandBuffer() else { return false }

        // 4:3 crop from the middle of the sensor, narrowed by the zoom.
        let aspect = CGFloat(ow) / CGFloat(oh)
        var cw = sw, ch = sw / aspect
        if ch > sh { ch = sh; cw = sh * aspect }
        let zoom = input.zoom.isFinite ? CGFloat(max(1, min(input.zoom, 10))) : 1
        cw /= zoom; ch /= zoom
        var su = SourceUniforms()
        su.cropW = Float(cw / sw); su.cropH = Float(ch / sh)
        su.cropX = (1 - su.cropW) / 2; su.cropY = (1 - su.cropH) / 2
        su.outW = Float(ow); su.outH = Float(oh)

        let now = input.stampDate ?? Date().addingTimeInterval(input.clockOffset.isFinite ? input.clockOffset : 0)
        if input.stampOn, input.tweaks.stamp, !input.clean, let st = stampTexture(format: format, date: now) {
            let w = Float(st.width) / Float(ow), h = Float(st.height) / Float(oh)
            let mx: Float = format == .pocket ? 0.05 : 0.07, my: Float = format == .pocket ? 0.06 : 0.08
            su.stampW = w; su.stampH = h
            su.stampY = 1 - my - h
            su.stampX = format.stampCorner == .bottomLeft ? mx : 1 - mx - w
            su.stampOn = 1
        }

        let pass1 = MTLRenderPassDescriptor()
        pass1.colorAttachments[0].texture = srcTex
        pass1.colorAttachments[0].loadAction = .dontCare
        pass1.colorAttachments[0].storeAction = .store
        guard let e1 = cmd.makeRenderCommandEncoder(descriptor: pass1) else { return false }
        e1.setRenderPipelineState(sourcePipeline)
        e1.setFragmentTexture(cam.texture, index: 0)
        e1.setFragmentTexture(su.stampOn > 0 ? stamp?.texture : cam.texture, index: 1)
        e1.setFragmentBytes(&su, length: MemoryLayout<SourceUniforms>.stride, index: 0)
        e1.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e1.endEncoding()

        frameCount += 1
        if frameCount > 1_000_000 { frameCount = 0 }
        let t = Float(CACurrentMediaTime() - start).truncatingRemainder(dividingBy: 10_000)
        let prev = input.noHistory ? nil : previous
        let params = input.clean ? LookParams.clean : input.tweaks.apply(format.look)
        var tu = TapeUniforms(params, width: ow, height: oh, time: t, frame: frameCount,
                              skew: input.skew, hasPrev: prev != nil,
                              fade: input.clean ? 0 : input.fade, night: input.night && !input.clean)
        let pass2 = MTLRenderPassDescriptor()
        pass2.colorAttachments[0].texture = out.texture
        pass2.colorAttachments[0].loadAction = .dontCare
        pass2.colorAttachments[0].storeAction = .store
        guard let e2 = cmd.makeRenderCommandEncoder(descriptor: pass2) else { return false }
        e2.setRenderPipelineState(tapePipeline)
        e2.setFragmentTexture(srcTex, index: 0)
        e2.setFragmentTexture(prev?.texture ?? srcTex, index: 1)
        e2.setFragmentBytes(&tu, length: MemoryLayout<TapeUniforms>.stride, index: 0)
        e2.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e2.endEncoding()

        if let layer = self.layer, layer.drawableSize.width >= 1, layer.drawableSize.height >= 1,
           let drawable = layer.nextDrawable() {
            let pass3 = MTLRenderPassDescriptor()
            pass3.colorAttachments[0].texture = drawable.texture
            pass3.colorAttachments[0].loadAction = .clear
            pass3.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
            pass3.colorAttachments[0].storeAction = .store
            if let e3 = cmd.makeRenderCommandEncoder(descriptor: pass3) {
                e3.setRenderPipelineState(displayPipeline)
                e3.setFragmentTexture(out.texture, index: 0)
                var mono: SIMD4<Float> = [input.monoFinder ? 1 : 0, 0, 0, 0]
                e3.setFragmentBytes(&mono, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                e3.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                e3.endEncoding()
                cmd.present(drawable)
            }
        }

        cmd.addCompletedHandler { buffer in
            // Holding cam and prev here keeps their textures alive until the GPU is done.
            withExtendedLifetime((cam, prev)) {}
            guard buffer.status == .completed else { return }
            finished?(out.pixelBuffer)
        }
        cmd.commit()
        previous = input.noHistory ? nil : out
        return true
    }

    // MARK: Textures

    private func wrap(_ pb: CVPixelBuffer) -> Frame? {
        guard let cache = textureCache else { return nil }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        var cv: CVMetalTexture?
        let r = CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, pb, nil, .bgra8Unorm, w, h, 0, &cv)
        guard r == kCVReturnSuccess, let cv, let tex = CVMetalTextureGetTexture(cv) else { return nil }
        return Frame(pixelBuffer: pb, texture: tex, cvTexture: cv)
    }

    private func makeOutput(width: Int, height: Int) -> Frame? {
        if pool == nil || poolW != width || poolH != height {
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferMetalCompatibilityKey as String: true,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            ]
            var p: CVPixelBufferPool?
            CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attrs as CFDictionary, &p)
            pool = p
            poolW = width
            poolH = height
            previous = nil
        }
        guard let pool = pool else { return nil }
        var pb: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pb) == kCVReturnSuccess, let pb else { return nil }
        return wrap(pb)
    }

    private func sourceTarget(width: Int, height: Int) -> MTLTexture? {
        if let t = sourceTexture, t.width == width, t.height == height { return t }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        sourceTexture = device.makeTexture(descriptor: d)
        return sourceTexture
    }

    /// The burned-in date, rebuilt only when its text changes.
    private func stampTexture(format: TapeFormat, date: Date) -> (texture: MTLTexture, width: Int, height: Int)? {
        let lines = format.stampLines(date)
        let key = format.rawValue + "|" + lines.joined(separator: "|")
        if key == stampKey, let stamp { return stamp }
        guard let bmp = DateStamp.bitmap(lines: lines, scale: format.stampScale, color: format.stampColor,
                                         outline: format.stampOutline, alignRight: format.stampCorner == .bottomRight) else { return nil }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: bmp.width, height: bmp.height, mipmapped: false)
        d.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: d) else { return nil }
        bmp.bytes.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                tex.replace(region: MTLRegionMake2D(0, 0, bmp.width, bmp.height), mipmapLevel: 0,
                            withBytes: base, bytesPerRow: bmp.width * 4)
            }
        }
        stampKey = key
        stamp = (tex, bmp.width, bmp.height)
        return stamp
    }
}

/// Rasterises date-stamp text in the pixel font, as BGRA bytes.
enum DateStamp {
    struct Bitmap {
        let width: Int
        let height: Int
        let bytes: [UInt8]
    }

    static func bitmap(lines: [String], scale: Int, color: (r: UInt8, g: UInt8, b: UInt8),
                       outline: Bool, alignRight: Bool) -> Bitmap? {
        let m = PixelFont.layout(lines, alignRight: alignRight)
        guard m.cols > 0, m.rows > 0 else { return nil }
        let pad = 1
        let gw = m.cols + pad * 2, gh = m.rows + pad * 2
        // 0 empty, 1 outline, 2 lit
        var grid = [UInt8](repeating: 0, count: gw * gh)
        for d in m.dots {
            let x = d.x + pad, y = d.y + pad
            if x >= 0, y >= 0, x < gw, y < gh { grid[y * gw + x] = 2 }
        }
        if outline {
            for y in 0..<gh {
                for x in 0..<gw where grid[y * gw + x] == 2 {
                    for dy in -1...1 {
                        for dx in -1...1 {
                            let nx = x + dx, ny = y + dy
                            if nx >= 0, ny >= 0, nx < gw, ny < gh, grid[ny * gw + nx] == 0 {
                                grid[ny * gw + nx] = 1
                            }
                        }
                    }
                }
            }
        }
        let s = max(1, min(scale, 8))
        let w = gw * s, h = gh * s
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let g = grid[(y / s) * gw + (x / s)]
                if g == 0 { continue }
                let i = (y * w + x) * 4
                if g == 2 {
                    bytes[i] = color.b
                    bytes[i + 1] = color.g
                    bytes[i + 2] = color.r
                    bytes[i + 3] = 255
                } else {
                    bytes[i + 3] = 190
                }
            }
        }
        return Bitmap(width: w, height: h, bytes: bytes)
    }
}
