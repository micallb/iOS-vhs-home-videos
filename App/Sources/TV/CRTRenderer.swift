import Foundation
import Metal
import QuartzCore
import CoreVideo

private struct CRTUniforms {
    var width: Float = 1, height: Float = 1, time: Float = 0, power: Float = 0
    var search: Float = 0, hasFrame: Float = 0, pad1: Float = 0, pad2: Float = 0
}

/// Draws the television's tube: the tape's picture through curved glass, scanlines,
/// glow and the power-on line. Runs on the main thread from a display link.
final class CRTRenderer {
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private var textureCache: CVMetalTextureCache?
    private let blank: MTLTexture
    private let start = CACurrentMediaTime()
    weak var layer: CAMetalLayer?

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let lib = device.makeDefaultLibrary(),
              let vtx = lib.makeFunction(name: "fullscreen_vertex"),
              let frag = lib.makeFunction(name: "crt_fragment") else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = vtx
        d.fragmentFunction = frag
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let p = try? device.makeRenderPipelineState(descriptor: d) else { return nil }
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false)
        td.usage = [.shaderRead]
        guard let b = device.makeTexture(descriptor: td) else { return nil }
        var black: [UInt8] = [0, 0, 0, 255]
        b.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &black, bytesPerRow: 4)
        self.device = device
        self.queue = queue
        pipeline = p
        blank = b
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
        textureCache = cache
    }

    func render(frame: CVPixelBuffer?, power: Double, search: Double) {
        guard let layer, layer.drawableSize.width >= 1, layer.drawableSize.height >= 1 else { return }
        var cvTex: CVMetalTexture?
        var tex: MTLTexture = blank
        var hasFrame = false
        if let frame, let cache = textureCache {
            let w = CVPixelBufferGetWidth(frame), h = CVPixelBufferGetHeight(frame)
            if w > 0, h > 0,
               CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, frame, nil, .bgra8Unorm, w, h, 0, &cvTex) == kCVReturnSuccess,
               let cvTex, let t = CVMetalTextureGetTexture(cvTex) {
                tex = t
                hasFrame = true
            }
        }
        guard let drawable = layer.nextDrawable(), let cmd = queue.makeCommandBuffer() else { return }
        var u = CRTUniforms()
        u.width = Float(tex.width)
        u.height = Float(tex.height)
        u.time = Float(CACurrentMediaTime() - start).truncatingRemainder(dividingBy: 10_000)
        u.power = Float(power.isFinite ? max(0, min(power, 1)) : 0)
        u.search = Float(search.isFinite ? max(0, min(search, 1)) : 0)
        u.hasFrame = hasFrame ? 1 : 0
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        pass.colorAttachments[0].storeAction = .store
        guard let e = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }
        e.setRenderPipelineState(pipeline)
        e.setFragmentTexture(tex, index: 0)
        e.setFragmentBytes(&u, length: MemoryLayout<CRTUniforms>.stride, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
        let keep = cvTex
        cmd.addCompletedHandler { _ in withExtendedLifetime(keep) {} }
        cmd.present(drawable)
        cmd.commit()
    }
}
