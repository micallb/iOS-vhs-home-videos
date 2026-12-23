import SwiftUI
import Observation

/// Folded (cover screen) or opened (inner screen), the same split Spindle makes.
enum LayoutMode: String, CaseIterable, Identifiable {
    case auto, cover, inner
    var id: String { rawValue }
    var name: String {
        switch self {
        case .auto: "Automatic (follows the fold)"
        case .cover: "Always the camcorder"
        case .inner: "Always camcorder and shelf"
        }
    }
}

/// User preferences, persisted to UserDefaults when `save()` is called.
@Observable
final class AppSettings {
    var layoutMode: LayoutMode = .auto
    var haptics = true
    var motionLighting = true
    /// Tapes play on the television (or as just the picture): whichever was used last.
    var television = true

    private let d = UserDefaults.standard

    init() {
        if let v = d.string(forKey: "layoutMode").flatMap(LayoutMode.init(rawValue:)) { layoutMode = v }
        if d.object(forKey: "television") != nil { television = d.bool(forKey: "television") }
        if d.object(forKey: "haptics") != nil { haptics = d.bool(forKey: "haptics") }
        if d.object(forKey: "motionLighting") != nil { motionLighting = d.bool(forKey: "motionLighting") }
    }

    func save() {
        d.set(television, forKey: "television")
        d.set(layoutMode.rawValue, forKey: "layoutMode")
        d.set(haptics, forKey: "haptics")
        d.set(motionLighting, forKey: "motionLighting")
    }

    /// The opened Duo (and iPads) are close to square; the cover screen is a phone.
    func isInner(_ size: CGSize) -> Bool {
        switch layoutMode {
        case .cover: return false
        case .inner: return true
        case .auto:
            let short = min(size.width, size.height), long = max(size.width, size.height)
            guard short.isFinite, long.isFinite, long > 0 else { return false }
            return short >= 560 && short / long >= 0.6
        }
    }
}
