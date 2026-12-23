import SwiftUI

/// Homegrain's colours and surfaces, shared with the website. Red is kept for recording
/// and for what can't be undone; it's never the only sign of either.
enum Palette {
    static let charcoal = Color(red: 0x21 / 255, green: 0x1F / 255, blue: 0x1D / 255)
    static let deep = Color(red: 0x14 / 255, green: 0x14 / 255, blue: 0x13 / 255)
    static let paper = Color(red: 0xF4 / 255, green: 0xE9 / 255, blue: 0xD5 / 255)
    static let white = Color(red: 0xFF / 255, green: 0xFA / 255, blue: 0xEE / 255)
    static let amber = Color(red: 0xC8 / 255, green: 0x8B / 255, blue: 0x45 / 255)
    static let record = Color(red: 0xD8 / 255, green: 0x2B / 255, blue: 0x25 / 255)
    static let ink = Color(red: 0x26 / 255, green: 0x3F / 255, blue: 0x68 / 255)
    /// Secondary writing on paper, dark enough to read.
    static let pencil = Color(red: 0x5D / 255, green: 0x5F / 255, blue: 0x5B / 255)
}

/// Cream card stock.
struct Paper: View {
    var body: some View {
        Palette.paper.overlay {
            if let img = Skin.image("mat_paper") {
                Image(uiImage: img).resizable().scaledToFill().opacity(0.7)
            } else {
                Color.clear.grain(0.08, blend: .multiply)
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

/// The black moulded plastic the finder's keys sit in.
struct MouldedPlastic: View {
    var body: some View {
        Palette.charcoal.overlay {
            if let img = Skin.image("mat_abs") {
                // Kept at its photographed size, so the grain stays the size of real grain.
                Image(uiImage: img).resizable(resizingMode: .tile).opacity(0.55)
            } else {
                Color.clear.grain(0.14)
            }
        }
        .overlay(LinearGradient(colors: [.white.opacity(0.05), .clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom))
        .clipped()
        .accessibilityHidden(true)
    }
}

/// A small printed key for the library's own controls: 44 points to press, however small
/// it's drawn.
struct PlateButton: ButtonStyle {
    var filled = false
    var tint = Color.white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.footnote, weight: .heavy).width(.condensed))
            .foregroundStyle(filled ? .white : tint.opacity(0.92))
            .padding(.horizontal, 12)
            .frame(minHeight: 30)
            .background(Capsule().fill(filled ? Palette.record : Color.white.opacity(0.13)))
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .black.opacity(0.3)],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
            .brightness(configuration.isPressed ? -0.1 : 0)
            .offset(y: configuration.isPressed ? 1 : 0)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}
