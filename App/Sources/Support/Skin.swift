import SwiftUI
import UIKit
import CoreMotion
import Observation

/// Optional photographic artwork. Any image placed in App/Resources/Skin replaces the
/// drawn version of that part (see ASSETS.md for the list and prompts).
enum Skin {
    /// Decoded photographs, dropped under memory pressure rather than held forever.
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 140 << 20
        return c
    }()
    private static let thumbs = NSCache<NSString, UIImage>()
    private static let lock = NSLock()
    private static var missing: Set<String> = []

    private static func url(_ name: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Skin")
            ?? Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Skin")
            ?? Bundle.main.url(forResource: name, withExtension: "webp", subdirectory: "Skin")
    }

    private static func isMissing(_ name: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return missing.contains(name)
    }

    private static func markMissing(_ name: String) {
        lock.lock(); missing.insert(name); lock.unlock()
    }

    static func image(_ name: String) -> UIImage? {
        if let img = cache.object(forKey: name as NSString) { return img }
        if isMissing(name) { return nil }
        guard let url = url(name), let raw = UIImage(contentsOfFile: url.path) else {
            markMissing(name)
            return nil
        }
        let img = raw.preparingForDisplay() ?? raw
        let px = img.size.width * img.scale * img.size.height * img.scale
        let cost = px.isFinite ? Int(min(max(px * 4, 0), 1e9)) : 0
        cache.setObject(img, forKey: name as NSString, cost: cost)
        return img
    }

    /// A small copy for lists and pickers.
    static func thumbnail(_ name: String, maxPixels: CGFloat = 480) -> UIImage? {
        if let img = thumbs.object(forKey: name as NSString) { return img }
        if isMissing(name) { return nil }
        guard let url = url(name), let raw = UIImage(contentsOfFile: url.path) else {
            markMissing(name)
            return nil
        }
        let w = raw.size.width * raw.scale, h = raw.size.height * raw.scale
        let k = min(1, maxPixels / max(w, h, 1))
        let img = raw.preparingThumbnail(of: CGSize(width: max(1, w * k), height: max(1, h * k))) ?? raw
        thumbs.setObject(img, forKey: name as NSString)
        return img
    }

    static func has(_ name: String) -> Bool { image(name) != nil }

    private static var averages: [String: (r: CGFloat, g: CGFloat, b: CGFloat)] = [:]

    /// The overall colour of a photo (nil if it isn't there).
    static func average(_ name: String) -> (r: CGFloat, g: CGFloat, b: CGFloat)? {
        lock.lock()
        if let a = averages[name] { lock.unlock(); return a }
        lock.unlock()
        guard let cg = thumbnail(name, maxPixels: 64)?.cgImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let drawn: Bool = px.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drawn else { return nil }
        let a = (r: CGFloat(px[0]) / 255, g: CGFloat(px[1]) / 255, b: CGFloat(px[2]) / 255)
        lock.lock(); averages[name] = a; lock.unlock()
        return a
    }

    /// A layout file written next to an image by scripts/import_skin.py.
    static func decode<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        let key = (name + ".json") as NSString
        let data: Data
        if let d = layouts.object(forKey: key) {
            data = d as Data
        } else {
            if isMissing(name + ".json") { return nil }
            guard let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Skin"),
                  let d = try? Data(contentsOf: url) else {
                markMissing(name + ".json")
                return nil
            }
            layouts.setObject(d as NSData, forKey: key)
            data = d
        }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    /// Layout files, read once (views ask for them on every redraw).
    private static let layouts = NSCache<NSString, NSData>()
}

/// Generated textures used when no photographic skin is supplied.
enum Texture {
    private static let cache = NSCache<NSString, UIImage>()

    /// Fine grain noise (tiles). Gives plastic, rubber and paint a physical surface.
    static func noise(size: Int = 192, alpha: CGFloat = 1) -> UIImage {
        let key = "noise\(size)\(alpha)" as NSString
        if let img = cache.object(forKey: key) { return img }
        let n = max(size, 8)
        var seed: UInt32 = 0x9E37_79B9
        let img = UIGraphicsImageRenderer(size: CGSize(width: n, height: n), format: {
            let f = UIGraphicsImageRendererFormat()
            f.scale = 1
            return f
        }()).image { ctx in
            let c = ctx.cgContext
            for y in 0..<n {
                for x in 0..<n {
                    seed = seed &* 1_664_525 &+ 1_013_904_223
                    let v = CGFloat(seed >> 24) / 255
                    c.setFillColor(UIColor(white: v, alpha: alpha).cgColor)
                    c.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        cache.setObject(img, forKey: key)
        return img
    }
}

/// Tilt of the phone, used to move specular highlights so plastic, glass and metal
/// catch the light the way real surfaces do.
@Observable
final class MotionLight {
    /// -1...1 each axis; (0, 0) is the phone held normally.
    private(set) var tilt: CGPoint = .zero
    private let manager = CMMotionManager()
    @ObservationIgnored private var rest: CGPoint?

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1 / 30
        manager.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let self, let g = m?.gravity, g.x.isFinite, g.y.isFinite else { return }
            let raw = CGPoint(x: g.x, y: g.y)
            if self.rest == nil { self.rest = raw }
            guard var rest = self.rest else { return }
            rest.x += (raw.x - rest.x) * 0.004
            rest.y += (raw.y - rest.y) * 0.004
            self.rest = rest
            let target = CGPoint(x: max(-1, min(1, (raw.x - rest.x) * 2.6)), y: max(-1, min(1, (raw.y - rest.y) * 2.6)))
            let next = CGPoint(x: self.tilt.x + (target.x - self.tilt.x) * 0.25,
                               y: self.tilt.y + (target.y - self.tilt.y) * 0.25)
            if abs(next.x - self.tilt.x) + abs(next.y - self.tilt.y) > 0.006 { self.tilt = next }
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        tilt = .zero
    }
}

extension View {
    /// Grain overlay that makes flat fills read as real material.
    func grain(_ opacity: Double, blend: BlendMode = .overlay) -> some View {
        overlay(
            Image(uiImage: Texture.noise())
                .resizable(resizingMode: .tile)
                .opacity(opacity)
                .blendMode(blend)
                .allowsHitTesting(false)
        )
    }
}
