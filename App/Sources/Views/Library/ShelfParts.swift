import SwiftUI
import UIKit

/// A tape in progress: a print of its first scenes, taped up where you'll see it, with its
/// label written underneath.
struct DraftCard: View {
    let tape: Tape

    var body: some View {
        let hand = tape.hand
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                still(0).frame(width: tape.clips.count > 1 ? 144 : 200, height: 110).clipped()
                if tape.clips.count > 1 {
                    VStack(spacing: 2) {
                        still(1).frame(width: 54, height: 54).clipped()
                        still(2).frame(width: 54, height: 54).clipped()
                    }
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Handwriting(text: tape.label.isEmpty ? "untitled" : tape.label, size: 17, color: hand.ink, lines: 1, face: hand.font)
                Spacer(minLength: 8)
                Handwriting(text: tape.running.shortText, size: 13, color: Palette.pencil, lines: 1, face: hand.font)
            }
            .padding(.horizontal, 4)
            .frame(height: 36)
        }
        .frame(width: 200)
        .padding([.horizontal, .top], 7)
        .background(Paper())
        .clipShape(HandCut())
        .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
        .shadow(color: .black.opacity(0.35), radius: 12, x: 2, y: 9)
        .overlay(alignment: .top) {
            MaskingTape().frame(width: 62, height: 20).rotationEffect(.degrees(-2.5)).offset(y: -10)
        }
        .rotationEffect(.degrees(hand.tilt * 0.8))
    }

    @ViewBuilder private func still(_ i: Int) -> some View {
        if tape.clips.indices.contains(i) {
            ClipThumbnail(clip: tape.clips[i])
        } else {
            Palette.deep
        }
    }
}

/// One bay of the bookcase: the first tape turned to face you, the rest spines out, all
/// standing on the plank in the light from the room.
struct ShelfRow: View {
    let tapes: [Tape]
    let format: TapeFormat
    let selected: UUID?
    let pick: (Tape) -> Void

    var body: some View {
        let h = CassetteSpine.size(format).height
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(Array(tapes.enumerated()), id: \.element.id) { i, t in
                        Button { pick(t) } label: {
                            Group {
                                if i == 0 { FacingTape(tape: t).padding(.trailing, 16) } else { CassetteSpine(tape: t) }
                            }
                            .background(alignment: .bottom) { contact }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(TakeDown())
                        .opacity(selected == t.id ? 0 : 1)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(t.spoken)
                        .accessibilityAddTraits(.isButton)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 26)
                .frame(height: h + 26, alignment: .bottom)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .padding(.horizontal, Case.side)
            .zIndex(1)
            ShelfEdge(format: format)
        }
        .background {
            // The bay is deep: dark under the plank above and beside the uprights, lit lower down.
            ZStack {
                Color.clear.overlay {
                    if let bay = Skin.image("shelf_bay") ?? Skin.image("shelf_back") {
                        Image(uiImage: bay).resizable().scaledToFill()
                    } else {
                        Color(red: 0.14, green: 0.09, blue: 0.06)
                    }
                }
                .clipped()
                HStack {
                    LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 26)
                    Spacer()
                    LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .leading, endPoint: .trailing).frame(width: 34)
                }
            LinearGradient(stops: [.init(color: .black.opacity(0.62), location: 0), .init(color: .black.opacity(0.1), location: 0.42),
                                   .init(color: .clear, location: 0.8), .init(color: .black.opacity(0.3), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                HStack {
                    Upright()
                    Spacer()
                    Upright()
                }
            }
            .clipped()
        }
    }

    /// Where it touches the wood.
    private var contact: some View {
        Ellipse().fill(.black.opacity(0.75)).frame(height: 9).blur(radius: 4).offset(y: 4)
    }
}

/// A tape standing face out, leaning back a little.
private struct FacingTape: View {
    @Environment(MotionLight.self) private var light
    let tape: Tape

    var body: some View {
        let h = CassetteSpine.size(tape.format).height * (tape.format == .pocket ? 1.25 : 0.86)
        let w = h * CassetteStyle.aspect(tape.format)
        Group {
            if tape.format == .pocket {
                MemoryCard(tape: tape)
            } else {
                CassetteFace(tape: tape).overlay(Glint(at: light.tilt.x))
                    .overlay {
                        // The clear case it stands in: only its reflections, on nothing.
                        if let gloss = Skin.image("case_gloss") {
                            Image(uiImage: gloss).resizable().allowsHitTesting(false)
                        }
                    }
            }
        }
        .frame(width: w, height: h)
        .rotation3DEffect(.degrees(5), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.5)
    }
}

/// A soft band of light across a cassette, moving as the phone tips.
struct Glint: View {
    let at: Double

    var body: some View {
        let c = 0.32 + (at.isFinite ? at : 0) * 0.4
        LinearGradient(stops: [.init(color: .clear, location: max(0, min(c - 0.2, 0.98))),
                               .init(color: .white.opacity(0.13), location: max(0.01, min(c, 0.99))),
                               .init(color: .clear, location: max(0.02, min(c + 0.14, 1)))],
                       startPoint: UnitPoint(x: 0, y: 0.2), endPoint: UnitPoint(x: 1, y: 0.8))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A tape tipping out under your finger.
private struct TakeDown: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .offset(y: configuration.isPressed ? -8 : 0)
            .brightness(configuration.isPressed ? 0.05 : 0)
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// The bookcase's own measurements.
enum Case {
    /// How thick its sides are.
    static let side: CGFloat = 13
}

/// One of its sides, seen edge on.
struct Upright: View {
    var body: some View {
        Color.clear.overlay {
            if let skin = Skin.image("shelf_back") {
                // The front edges catch the lamp; the back doesn't.
                Image(uiImage: skin).resizable().scaledToFill().contrast(1.1).saturation(1.15)
                    .overlay { Rectangle().fill(Color(red: 0.86, green: 0.50, blue: 0.27)).opacity(0.38).blendMode(.screen) }
            } else {
                Color(red: 0.32, green: 0.20, blue: 0.13)
            }
        }
        .frame(width: Case.side)
        .clipped()
        .overlay(LinearGradient(colors: [Color(red: 1, green: 0.85, blue: 0.65).opacity(0.14), .clear, .black.opacity(0.35)], startPoint: .leading, endPoint: .trailing))
        .shadow(color: .black.opacity(0.7), radius: 4)
    }
}

/// A shelf's front edge, let into both sides with a dovetail.
struct Dovetailed: Shape {
    func path(in r: CGRect) -> Path {
        let s = Case.side, neck = r.height * 0.24, tail = r.height * 0.05
        return Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY + tail))
            p.addLine(to: CGPoint(x: r.minX + s, y: r.minY + neck))
            p.addLine(to: CGPoint(x: r.minX + s, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - s, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - s, y: r.minY + neck))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY + tail))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - tail))
            p.addLine(to: CGPoint(x: r.maxX - s, y: r.maxY - neck))
            p.addLine(to: CGPoint(x: r.maxX - s, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + s, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + s, y: r.maxY - neck))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY - tail))
            p.closeSubpath()
        }
    }
}

/// The board across the top of the bookcase, a little wider than it.
struct CaseTop: View {
    var body: some View {
        WoodPlank().frame(height: 17)
            .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
            .shadow(color: .black.opacity(0.6), radius: 6, y: 5)
            .padding(.horizontal, -5)
            .zIndex(1)
            .accessibilityHidden(true)
    }
}

/// The front of a shelf: the board's top just showing, its thick edge, and the holder with
/// the printed name of what stands there.
struct ShelfEdge: View {
    let format: TapeFormat

    var body: some View {
        VStack(spacing: 0) {
            WoodPlank().frame(height: 9).clipped()
                .overlay(LinearGradient(colors: [.black.opacity(0.62), .black.opacity(0.3)], startPoint: .top, endPoint: .bottom))
                .padding(.horizontal, Case.side)
            WoodPlank().frame(height: 26)
                .clipShape(Dovetailed())
                .overlay(Dovetailed().stroke(.black.opacity(0.45), lineWidth: 0.8))
                .overlay(alignment: .leading) { holder.padding(.leading, Case.side + 14) }
                .shadow(color: .black.opacity(0.7), radius: 7, y: 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(format == .pocket ? "Pocket camera memory cards" : "\(format.legend) tapes")
        .accessibilityAddTraits(.isHeader)
    }

    private var holder: some View {
        let name = Handwriting(text: format == .pocket ? "Pocket" : format.legend, size: 12, lines: 1)
        return Group {
            if let photo = HoledPhoto.load("label_holder") {
                // The photographed brass holder, our card in its window.
                let size = CGSize(width: 68, height: 21), r = photo.hole(in: CGRect(origin: .zero, size: size))
                ZStack(alignment: .topLeading) {
                    name.frame(width: r.width, height: r.height).background(Paper()).offset(x: r.minX, y: r.minY)
                    Image(uiImage: photo.image).resizable().frame(width: size.width, height: size.height)
                }
                .frame(width: size.width, height: size.height)
            } else {
                drawnHolder(name)
            }
        }
        .shadow(color: .black.opacity(0.6), radius: 1.5, y: 1)
    }

    private func drawnHolder(_ name: some View) -> some View {
        name
            .fixedSize()
            .padding(.horizontal, 9)
            .frame(height: 15)
            .background(Paper())
            .padding(.vertical, 1.8)
            .padding(.horizontal, 7)
            .background(Palette.brass)
            .clipShape(RoundedRectangle(cornerRadius: 1.8))
            .overlay {
                // A brass pin at each end.
                HStack {
                    pin
                    Spacer()
                    pin
                }
                .padding(.horizontal, 2)
            }
    }

    private var pin: some View {
        Circle().fill(RadialGradient(colors: [Color(red: 1, green: 0.92, blue: 0.7), Color(red: 0.5, green: 0.36, blue: 0.17)],
                                     center: .topLeading, startRadius: 0, endRadius: 4))
            .frame(width: 3.4, height: 3.4)
            .shadow(color: .black.opacity(0.6), radius: 0.5, y: 0.5)
    }
}

/// The shelf's back panel.
struct ShelfBack: View {
    var body: some View {
        // Laid over a clear colour: a filling picture would push out whatever it's behind.
        Color.clear.overlay {
            if let skin = Skin.image("shelf_back") {
                Image(uiImage: skin).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [Color(red: 0.16, green: 0.10, blue: 0.07), Color(red: 0.08, green: 0.05, blue: 0.04)],
                               startPoint: .top, endPoint: .bottom)
                    .grain(0.1)
            }
        }
        // Lamplight from the upper left, falling off into the corners.
        .overlay(RadialGradient(colors: [Color(red: 1, green: 0.82, blue: 0.58).opacity(0.16), .clear, .black.opacity(0.42)],
                                center: UnitPoint(x: 0.3, y: 0.18), startRadius: 0, endRadius: 720))
        .clipped()
    }
}

/// A plank of oiled wood with a front lip.
struct WoodPlank: View {
    var body: some View {
        ZStack {
            if let walnut = Skin.image("shelf_walnut") {
                Color.clear.overlay { Image(uiImage: walnut).resizable().scaledToFill() }.clipped()
            } else if let skin = Skin.image("shelf_plank") {
                // Stained down to the walnut of the back it's fixed to.
                Color.clear.overlay { Image(uiImage: skin).resizable().scaledToFill() }.clipped()
                    .colorMultiply(Color(red: 0.50, green: 0.43, blue: 0.40))
            } else {
                LinearGradient(colors: [Color(red: 0.55, green: 0.36, blue: 0.20), Color(red: 0.38, green: 0.23, blue: 0.12)],
                               startPoint: .top, endPoint: .bottom)
                Canvas { ctx, size in
                    var seed: UInt64 = 7
                    func rnd() -> CGFloat {
                        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                        return CGFloat(seed >> 33) / CGFloat(UInt32.max >> 1)
                    }
                    for _ in 0..<40 {
                        let y = rnd() * size.height
                        var p = Path()
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addCurve(to: CGPoint(x: size.width, y: y + (rnd() - 0.5) * 4),
                                   control1: CGPoint(x: size.width * 0.3, y: y + (rnd() - 0.5) * 5),
                                   control2: CGPoint(x: size.width * 0.7, y: y + (rnd() - 0.5) * 5))
                        ctx.stroke(p, with: .color(.black.opacity(0.06 + rnd() * 0.08)), lineWidth: 0.5 + rnd())
                    }
                }
            }
            VStack(spacing: 0) {
                Rectangle().fill(Color(red: 1, green: 0.85, blue: 0.65).opacity(0.28)).frame(height: 0.8)
                Spacer()
                Rectangle().fill(Color.black.opacity(0.4)).frame(height: 2)
            }
        }
        .shadow(color: .black.opacity(0.6), radius: 5, y: 4)
    }
}
