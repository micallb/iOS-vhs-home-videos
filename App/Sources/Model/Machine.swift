import SwiftUI
import UIKit

/// What you look at while you shoot.
enum ScreenKind {
    /// A flip-out or built-in colour LCD.
    case lcd
    /// An eyepiece viewfinder with a little black-and-white tube.
    case evfMono
    /// An eyepiece viewfinder in colour.
    case evfColor
}

/// A control on a machine's body. Every one of them does something.
enum Control: String {
    case record, zoomOut, zoomIn, date, selfie, eject, play, menu, night, fade, trash
    /// The phone's own light. On no machine's body: it's a key of the full-screen finder.
    case light

    /// What's printed beside it on a drawn body.
    var legend: String {
        switch self {
        case .record: return "START/STOP"
        case .zoomOut: return "W"
        case .zoomIn: return "T"
        case .date: return "DATE"
        case .selfie: return "SELF"
        case .eject: return "EJECT"
        case .play: return "PLAY"
        case .menu: return "MENU"
        case .night: return "NIGHT"
        case .fade: return "FADER"
        case .trash: return "DELETE"
        case .light: return "LIGHT"
        }
    }

    var spoken: String {
        switch self {
        case .record: return "Start or stop recording"
        case .zoomOut: return "Zoom out"
        case .zoomIn: return "Zoom in"
        case .date: return "Date stamp"
        case .selfie: return "Turn the camera around"
        case .eject: return "Eject"
        case .play: return "Play back"
        case .menu: return "Menu"
        case .night: return "Night mode"
        case .fade: return "Fader"
        case .trash: return "Delete last scene"
        case .light: return "Light"
        }
    }
}

/// A camcorder you can pick. Each one is modelled on a real machine (its shape, colours,
/// controls and quirks) without its badges; the real names live only in ASSETS.md, where
/// ChatGPT needs them as references.
struct Machine: Identifiable, Equatable {
    let id: String
    /// Our name for it, printed nowhere but the camera bag.
    let name: String
    let year: Int
    let format: TapeFormat
    let screen: ScreenKind
    /// The keys on its key panel in reading order (top row first, left to right),
    /// as the keys photo has them.
    let controls: [Control]
    /// Drawn body, top to bottom, used until its photograph exists.
    let bodyTop: Color
    let bodyBottom: Color
    var gloss: Double = 0.1
    /// Pinstripes moulded across the body, top to bottom.
    var stripe: [Color] = []
    /// Infrared night mode, like the late-90s camcorders had.
    var nightShot = false

    static func == (a: Machine, b: Machine) -> Bool { a.id == b.id }

    static let all: [Machine] = [
        // VHS-C
        Machine(id: "shoulder84", name: "Shoulder C", year: 1984, format: .vhsc, screen: .evfMono,
                controls: [.record, .zoomOut, .zoomIn, .date, .eject, .menu],
                bodyTop: Color(white: 0.30), bodyBottom: Color(white: 0.14),
                stripe: [Color(red: 0.85, green: 0.12, blue: 0.10), Color(red: 0.95, green: 0.55, blue: 0.10)]),
        Machine(id: "palm91", name: "Palm", year: 1991, format: .vhsc, screen: .evfMono,
                controls: [.record, .zoomOut, .zoomIn, .fade, .date, .eject, .menu],
                bodyTop: Color(white: 0.22), bodyBottom: Color(white: 0.09)),
        Machine(id: "compact93", name: "Compact", year: 1993, format: .vhsc, screen: .evfMono,
                controls: [.record, .zoomOut, .zoomIn, .fade, .eject, .menu],
                bodyTop: Color(red: 0.25, green: 0.26, blue: 0.28), bodyBottom: Color(white: 0.10),
                stripe: [Color(red: 0.15, green: 0.45, blue: 0.85)]),
        // 8 mm / Hi8
        Machine(id: "passport89", name: "Passport", year: 1989, format: .hi8, screen: .evfMono,
                controls: [.record, .zoomOut, .zoomIn, .date, .eject, .menu],
                bodyTop: Color(white: 0.17), bodyBottom: Color(white: 0.06)),
        Machine(id: "bigview92", name: "Big View", year: 1992, format: .hi8, screen: .lcd,
                controls: [.record, .zoomOut, .zoomIn, .selfie, .date, .eject, .menu],
                bodyTop: Color(red: 0.36, green: 0.36, blue: 0.38), bodyBottom: Color(red: 0.16, green: 0.16, blue: 0.18)),
        Machine(id: "vision99", name: "Vision", year: 1999, format: .hi8, screen: .lcd,
                controls: [.record, .zoomOut, .zoomIn, .night, .fade, .date, .eject, .menu],
                bodyTop: Color(red: 0.46, green: 0.47, blue: 0.50), bodyBottom: Color(red: 0.24, green: 0.25, blue: 0.27),
                gloss: 0.14, nightShot: true),
        // MiniDV
        Machine(id: "vx95", name: "VX", year: 1995, format: .minidv, screen: .evfColor,
                controls: [.record, .zoomOut, .zoomIn, .fade, .date, .eject, .menu],
                bodyTop: Color(white: 0.20), bodyBottom: Color(white: 0.07)),
        Machine(id: "upright99", name: "Upright", year: 1999, format: .minidv, screen: .lcd,
                controls: [.record, .zoomOut, .zoomIn, .night, .date, .eject, .menu],
                bodyTop: Color(red: 0.58, green: 0.59, blue: 0.62), bodyBottom: Color(red: 0.34, green: 0.35, blue: 0.38),
                gloss: 0.18, nightShot: true),
        Machine(id: "indie02", name: "Indie 24", year: 2002, format: .minidv, screen: .lcd,
                controls: [.record, .zoomOut, .zoomIn, .fade, .date, .eject, .menu],
                bodyTop: Color(white: 0.16), bodyBottom: Color(white: 0.05),
                stripe: [Color(red: 0.75, green: 0.10, blue: 0.08)]),
        // Pocket cameras
        Machine(id: "ultra07", name: "Pocket", year: 2007, format: .pocket, screen: .lcd,
                controls: [.zoomIn, .play, .record, .trash, .zoomOut, .menu],
                bodyTop: Color(white: 0.96), bodyBottom: Color(white: 0.80), gloss: 0.25),
        Machine(id: "mino08", name: "Pocket Slim", year: 2008, format: .pocket, screen: .lcd,
                controls: [.zoomIn, .play, .record, .trash, .zoomOut, .menu],
                bodyTop: Color(white: 0.18), bodyBottom: Color(white: 0.04), gloss: 0.28),
        Machine(id: "zi09", name: "Pocket Z", year: 2009, format: .pocket, screen: .lcd,
                controls: [.zoomIn, .play, .record, .trash, .zoomOut, .menu],
                bodyTop: Color(red: 0.62, green: 0.10, blue: 0.14), bodyBottom: Color(red: 0.36, green: 0.04, blue: 0.07), gloss: 0.22),
    ]

    static func find(_ id: String) -> Machine? { all.first { $0.id == id } }

    /// The machine you get when you just pick a format.
    static func standard(for f: TapeFormat) -> Machine {
        let id: String
        switch f {
        case .vhsc: id = "palm91"
        case .hi8: id = "vision99"
        case .minidv: id = "vx95"
        case .pocket: id = "ultra07"
        }
        return find(id) ?? all.first { $0.format == f } ?? all[0]
    }

    /// Light bodies need dark printing.
    var isLight: Bool {
        var w: CGFloat = 0, a: CGFloat = 0
        UIColor(bodyTop).getWhite(&w, alpha: &a)
        return w > 0.6
    }
}
