import SwiftUI
import UIKit

/// A tape in progress, as it lies on the bench: its first scenes as prints, and a paper
/// strip with its label and running time.
struct DraftCard: View {
    let tape: Tape

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                still(0).frame(width: tape.clips.count > 1 ? 148 : 204, height: 112).clipped()
                if tape.clips.count > 1 {
                    VStack(spacing: 2) {
                        still(1).frame(width: 54, height: 55).clipped()
                        still(2).frame(width: 54, height: 55).clipped()
                    }
                }
            }
            .background(Color.black)
            HStack(alignment: .firstTextBaseline) {
                Handwriting(text: tape.label.isEmpty ? "untitled" : tape.label, size: 17, lines: 1)
                Spacer(minLength: 8)
                Text(tape.running.counterText)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Palette.pencil)
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
            .background(Paper())
        }
        .frame(width: 204)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.45), radius: 3, y: 2)
        .shadow(color: .black.opacity(0.4), radius: 14, y: 10)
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
                .padding(.horizontal, 22)
                .padding(.top, 26)
                .frame(height: h + 26, alignment: .bottom)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .zIndex(1)
            ShelfEdge(format: format)
        }
        .background {
            // The bay is deep: dark under the plank above, lit lower down.
            if let bay = Skin.image("shelf_bay") {
                Color.clear.overlay { Image(uiImage: bay).resizable().scaledToFill() }.clipped()
            }
            LinearGradient(stops: [.init(color: .black.opacity(0.62), location: 0), .init(color: .black.opacity(0.1), location: 0.42),
                                   .init(color: .clear, location: 0.8), .init(color: .black.opacity(0.3), location: 1)],
                           startPoint: .top, endPoint: .bottom)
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
                        // The clear case it stands in: only its reflections, photographed on black.
                        if let gloss = Skin.image("case_gloss") {
                            Image(uiImage: gloss).resizable().blendMode(.screen).allowsHitTesting(false)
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

/// The front of a shelf: the board's top just showing, its thick edge, and the holder with
/// the printed name of what stands there.
struct ShelfEdge: View {
    let format: TapeFormat

    var body: some View {
        VStack(spacing: 0) {
            WoodPlank().frame(height: 9)
                .overlay(LinearGradient(colors: [.black.opacity(0.62), .black.opacity(0.3)], startPoint: .top, endPoint: .bottom))
                .clipped()
            WoodPlank().frame(height: 24)
                .overlay(alignment: .leading) { holder.padding(.leading, 22) }
        }
        .shadow(color: .black.opacity(0.7), radius: 9, y: 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(format == .pocket ? "Pocket camera memory cards" : "\(format.legend) tapes")
        .accessibilityAddTraits(.isHeader)
    }

    private var holder: some View {
        let name = Text(format.legend)
            .font(.system(size: 9.5, weight: .bold).width(.expanded))
            .tracking(0.8)
            .foregroundStyle(.black.opacity(0.72))
        return Group {
            if let photo = HoledPhoto.load("label_holder") {
                // The photographed brass holder, our card in its window.
                let size = CGSize(width: 66, height: 20), r = photo.hole(in: CGRect(origin: .zero, size: size))
                ZStack(alignment: .topLeading) {
                    name.minimumScaleFactor(0.6).lineLimit(1).frame(width: r.width, height: r.height).background(Paper()).offset(x: r.minX, y: r.minY)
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
            .padding(.horizontal, 9)
            .frame(height: 14)
            .background(Paper())
            .padding(1.5)
            .background(LinearGradient(colors: [Color(red: 0.80, green: 0.66, blue: 0.42), Color(red: 0.45, green: 0.34, blue: 0.19)],
                                       startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 1.5))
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
                    .overlay { Rectangle().fill(Color(red: 0.62, green: 0.44, blue: 0.34)).blendMode(.multiply) }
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
