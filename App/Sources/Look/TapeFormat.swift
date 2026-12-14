import Foundation

/// The four machines' recording formats. Each one has its own picture, frame size and
/// the date stamp its character generator burned in.
enum TapeFormat: String, CaseIterable, Identifiable, Codable {
    case vhsc, hi8, minidv, pocket
    var id: String { rawValue }

    /// Printed on the selector.
    var legend: String {
        switch self {
        case .vhsc: "VHS-C"
        case .hi8: "Hi8"
        case .minidv: "DV"
        case .pocket: "POCKET"
        }
    }

    /// The lengths its cassettes were sold in, in minutes, shortest first
    /// (the pocket camera's are memory cards, by how much video they held).
    var tapeLengths: [Int] {
        switch self {
        case .vhsc: [20, 30, 40]
        case .hi8: [60, 90, 120]
        case .minidv: [60, 80]
        case .pocket: [60, 120]
        }
    }

    /// Frame size written to the recording (always 4:3, always even).
    var outputSize: (width: Int, height: Int) {
        switch self {
        case .vhsc, .pocket: (640, 480)
        case .hi8, .minidv: (720, 540)
        }
    }

    var look: LookParams {
        switch self {
        case .vhsc:
            LookParams(lumaBlur: 2.4, chromaBlur: 7.5, chromaShift: 3.2, chromaLag: 0.35,
                       sharpen: 0.65, noise: 0.06, chromaNoise: 0.05, saturation: 0.86,
                       warmth: 0.3, blackLift: 0.045, highlightClip: 0.2, headSwitch: 0.026,
                       wobble: 0.8, dropout: 0.004, interlace: 0, blockSoft: 0, crunch: 0,
                       rollingShutter: 0, vignette: 0.25, gamma: 1.0, bloom: 0.3)
        case .hi8:
            LookParams(lumaBlur: 1.2, chromaBlur: 4.5, chromaShift: 1.5, chromaLag: 0.2,
                       sharpen: 0.45, noise: 0.035, chromaNoise: 0.03, saturation: 0.96,
                       warmth: 0.55, blackLift: 0.03, highlightClip: 0.15, headSwitch: 0.018,
                       wobble: 0.35, dropout: 0.0015, interlace: 0, blockSoft: 0, crunch: 0,
                       rollingShutter: 0, vignette: 0.2, gamma: 0.98, bloom: 0.25)
        case .minidv:
            LookParams(lumaBlur: 0.6, chromaBlur: 2.5, chromaShift: 0.3, chromaLag: 0,
                       sharpen: 0.25, noise: 0.012, chromaNoise: 0.008, saturation: 1.0,
                       warmth: -0.45, blackLift: 0.015, highlightClip: 0.1, headSwitch: 0,
                       wobble: 0, dropout: 0, interlace: 0.5, blockSoft: 0.18, crunch: 0,
                       rollingShutter: 0, vignette: 0.08, gamma: 1.0, bloom: 0.1)
        case .pocket:
            LookParams(lumaBlur: 0.9, chromaBlur: 3, chromaShift: 0.6, chromaLag: 0,
                       sharpen: 1.4, noise: 0.03, chromaNoise: 0.03, saturation: 1.1,
                       warmth: 0.1, blackLift: 0, highlightClip: 0.85, headSwitch: 0,
                       wobble: 0, dropout: 0, interlace: 0, blockSoft: 0, crunch: 0.7,
                       rollingShutter: 1, vignette: 0.15, gamma: 0.95, bloom: 0.4)
        }
    }

    // MARK: Date stamp, the way each format's camcorders did it

    enum Corner { case bottomLeft, bottomRight }

    var stampCorner: Corner { self == .vhsc ? .bottomLeft : .bottomRight }
    /// Output pixels per font pixel.
    var stampScale: Int { self == .vhsc ? 3 : 2 }
    var stampColor: (r: UInt8, g: UInt8, b: UInt8) {
        if self == .pocket { return (r: 255, g: 146, b: 34) }
        return (r: 242, g: 242, b: 236)
    }
    var stampOutline: Bool { self != .pocket }

    func stampLines(_ date: Date) -> [String] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        func s(_ fmt: String) -> String {
            f.dateFormat = fmt
            return f.string(from: date).uppercased()
        }
        switch self {
        case .vhsc: return [s("a h:mm"), s("MMM. d yyyy")]
        case .hi8: return [s("h:mm a"), s("MMM d yyyy")]
        case .minidv: return [s("MMM d yyyy"), s("h:mm:ss a")]
        case .pocket: return [s("''yy M d")]
        }
    }
}

/// Shader settings for one format. Distances are in output pixels.
struct LookParams {
    var lumaBlur: Float
    var chromaBlur: Float
    var chromaShift: Float
    var chromaLag: Float
    var sharpen: Float
    var noise: Float
    var chromaNoise: Float
    var saturation: Float
    var warmth: Float
    var blackLift: Float
    var highlightClip: Float
    var headSwitch: Float
    var wobble: Float
    var dropout: Float
    var interlace: Float
    var blockSoft: Float
    var crunch: Float
    /// How much panning skews the frame (CMOS pocket cams); 0 for the CCD camcorders.
    var rollingShutter: Float
    var vignette: Float
    var gamma: Float
    var bloom: Float
}
