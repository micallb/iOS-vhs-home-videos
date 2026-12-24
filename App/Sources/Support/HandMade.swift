import SwiftUI

/// How one tape was labelled: whose hand, which pen, how straight. It comes from the tape's
/// own id, so a tape always looks the way it did when it was put on the shelf.
struct Hand: Equatable {
    let font: String
    let ink: Color
    /// Degrees off straight. Small: it was done with care.
    let tilt: Double

    static let house = Hand(font: "Noteworthy-Bold", ink: inks[0], tilt: 0)
    private static let inks = [Color(red: 0.08, green: 0.10, blue: 0.28), Color(red: 0.13, green: 0.24, blue: 0.47),
                               Color(red: 0.10, green: 0.09, blue: 0.09), Color(red: 0.08, green: 0.10, blue: 0.28),
                               Color(red: 0.10, green: 0.25, blue: 0.19)]

    private init(font: String, ink: Color, tilt: Double) {
        self.font = font
        self.ink = ink
        self.tilt = tilt
    }

    init(for id: UUID) {
        let u = id.uuid
        font = u.0 % 3 == 0 ? "BradleyHandITCTT-Bold" : "Noteworthy-Bold"
        ink = Self.inks[Int(u.1) % Self.inks.count]
        tilt = (Double(u.2) / 255 - 0.5) * 2.4
    }
}

extension Tape {
    var hand: Hand { Hand(for: id) }

    /// The year written at the foot of a spine: '96. Left off when the label already says it.
    var spineYear: String? {
        guard let shot else { return nil }
        let y = Calendar.current.component(.year, from: shot.lowerBound), two = String(format: "%02d", y % 100)
        return label.contains(String(y)) || label.contains("'" + two) || label.contains("\u{2019}" + two) ? nil : "\u{2019}" + two
    }

    /// A tape with a marked moment on it gets a gold star.
    var starred: Bool { clips.contains { !$0.visibleMoments.isEmpty } }
}

/// Paper cut with scissors: nearly a rectangle.
struct HandCut: Shape {
    var by: CGFloat = 1.4

    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX + by * 0.3, y: r.minY + by))
            p.addLine(to: CGPoint(x: r.minX + r.width * 0.46, y: r.minY + by * 0.35))
            p.addLine(to: CGPoint(x: r.maxX - by * 0.2, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - by, y: r.maxY - by * 0.5))
            p.addLine(to: CGPoint(x: r.minX + r.width * 0.58, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY - by * 0.7))
            p.closeSubpath()
        }
    }
}

/// The outline of a strip torn off a roll: straight sides, ragged ends.
struct TornStrip: Shape {
    func path(in r: CGRect) -> Path {
        let bite: [CGFloat] = [0.2, 1, 0.35, 0.8, 0.1, 0.7, 0.3, 0.95, 0.25]
        let n = bite.count - 1, deep = min(r.height * 0.13, 3.2)
        return Path { p in
            p.move(to: CGPoint(x: r.minX + bite[0] * deep, y: r.minY))
            for i in 0...n {
                p.addLine(to: CGPoint(x: r.maxX - bite[n - i] * deep, y: r.minY + r.height * CGFloat(i) / CGFloat(n)))
            }
            for i in (0...n).reversed() {
                p.addLine(to: CGPoint(x: r.minX + bite[i] * deep, y: r.minY + r.height * CGFloat(i) / CGFloat(n)))
            }
            p.closeSubpath()
        }
    }
}

/// Masking tape: a little see-through, creped along its length.
struct MaskingTape: View {
    var body: some View {
        TornStrip().fill(Color(red: 0.88, green: 0.80, blue: 0.61).opacity(0.86))
            .grain(0.16, blend: .multiply)
            .overlay(LinearGradient(colors: [.white.opacity(0.22), .clear, .black.opacity(0.08)], startPoint: .top, endPoint: .bottom))
            .clipShape(TornStrip())
            .shadow(color: .black.opacity(0.35), radius: 1.2, y: 0.8)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A foil star from the packet in the kitchen drawer.
struct GoldStar: View {
    var body: some View {
        Image(systemName: "star.fill").resizable().scaledToFit()
            .foregroundStyle(LinearGradient(colors: [Color(red: 0.98, green: 0.84, blue: 0.46), Color(red: 0.72, green: 0.50, blue: 0.16)],
                                            startPoint: .topLeading, endPoint: .bottomTrailing))
            .shadow(color: .black.opacity(0.35), radius: 0.6, y: 0.5)
            .rotationEffect(.degrees(-9))
            .accessibilityHidden(true)
    }
}

/// A line ruled in pen by hand.
struct HandRule: View {
    var color = Color(red: 0.62, green: 0.1, blue: 0.1).opacity(0.6)

    var body: some View {
        GeometryReader { g in
            Path { p in
                let w = g.size.width, m = g.size.height / 2
                p.move(to: CGPoint(x: 0, y: m + 0.6))
                p.addCurve(to: CGPoint(x: w, y: m - 0.5), control1: CGPoint(x: w * 0.3, y: m - 1), control2: CGPoint(x: w * 0.7, y: m + 1.2))
            }
            .stroke(color, lineWidth: 1.1)
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

extension Palette {
    static let brass = LinearGradient(colors: [Color(red: 0.93, green: 0.80, blue: 0.53), Color(red: 0.68, green: 0.51, blue: 0.27), Color(red: 0.45, green: 0.32, blue: 0.16)],
                                      startPoint: .top, endPoint: .bottom)
}

/// The painted wall the bookcase hangs on, in lamplight.
struct Wall: View {
    var body: some View {
        // Laid over a clear colour: a filling picture would push out whatever it's behind.
        Color(red: 0.185, green: 0.215, blue: 0.175).overlay {
            if let skin = Skin.image("wall_paint") { Image(uiImage: skin).resizable().scaledToFill() } else { Color.clear.grain(0.16) }
        }
        .overlay(RadialGradient(colors: [Color(red: 1, green: 0.82, blue: 0.55).opacity(0.20), .clear, .black.opacity(0.5)],
                                center: UnitPoint(x: 0.3, y: 0.12), startRadius: 0, endRadius: 760))
        .clipped()
        .accessibilityHidden(true)
    }
}

/// The cutting mat the editor's things lie on: dark green, with its faint printed grid.
struct CuttingMat: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 0.105, green: 0.150, blue: 0.128), Color(red: 0.055, green: 0.082, blue: 0.070)],
                       startPoint: .top, endPoint: .bottom)
            .overlay {
                if let skin = Skin.image("bench") {
                    Image(uiImage: skin).resizable().scaledToFill()
                } else {
                    Canvas { ctx, size in
                        let step: CGFloat = 20
                        for (length, across) in [(size.width, true), (size.height, false)] {
                            for i in 0...max(Int(length / step), 0) {
                                let v = CGFloat(i) * step + 10
                                var p = Path()
                                p.move(to: across ? CGPoint(x: v, y: 0) : CGPoint(x: 0, y: v))
                                p.addLine(to: across ? CGPoint(x: v, y: size.height) : CGPoint(x: size.width, y: v))
                                ctx.stroke(p, with: .color(Color(red: 0.8, green: 0.95, blue: 0.8).opacity(i % 5 == 0 ? 0.085 : 0.035)), lineWidth: 0.6)
                            }
                        }
                    }
                    .grain(0.10)
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }
}
