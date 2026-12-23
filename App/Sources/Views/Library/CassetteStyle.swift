import SwiftUI

/// What each format's cassettes look like: shell colours and proportions.
enum CassetteStyle {
    /// Width : height of the cassette seen face on.
    static func aspect(_ f: TapeFormat) -> CGFloat {
        switch f {
        case .vhsc: return 92.0 / 59.0     // VHS-C: 92 × 59 mm
        case .hi8: return 95.0 / 62.5      // 8 mm: 95 × 62.5 mm
        case .minidv: return 66.0 / 48.0   // MiniDV: 66 × 48 mm
        case .pocket: return 24.0 / 32.0   // the pocket camera's memory card
        }
    }

    static func shells(_ f: TapeFormat) -> [Color] {
        switch f {
        case .vhsc: return [Color(white: 0.10), Color(white: 0.22), Color(red: 0.16, green: 0.16, blue: 0.18), Color(white: 0.86)]
        case .hi8: return [Color(white: 0.08), Color(white: 0.18), Color(red: 0.42, green: 0.43, blue: 0.46), Color(red: 0.55, green: 0.47, blue: 0.30)]
        case .minidv: return [Color(red: 0.55, green: 0.57, blue: 0.60), Color(red: 0.20, green: 0.34, blue: 0.58), Color(white: 0.12), Color(white: 0.88)]
        case .pocket: return [Color(red: 0.12, green: 0.30, blue: 0.62)]
        }
    }

    static func shell(_ t: Tape) -> Color {
        let all = shells(t.format)
        guard !all.isEmpty else { return .gray }
        return all[((t.shell % all.count) + all.count) % all.count]
    }

    static func labelPaper(_ f: TapeFormat) -> Color {
        switch f {
        case .vhsc: return Color(red: 0.95, green: 0.93, blue: 0.86)
        case .hi8: return Color(red: 0.96, green: 0.95, blue: 0.92)
        case .minidv: return Color(red: 0.97, green: 0.97, blue: 0.97)
        case .pocket: return Color(red: 0.92, green: 0.92, blue: 0.90)
        }
    }
}
