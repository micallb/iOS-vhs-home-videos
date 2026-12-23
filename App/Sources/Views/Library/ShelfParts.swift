import SwiftUI
import UIKit

/// A tape in progress: the first scene, and a paper strip with its label and running time.
struct DraftCard: View {
    let tape: Tape

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let first = tape.clips.first {
                    ClipThumbnail(clip: first)
                } else {
                    Color.black.overlay(Image(systemName: "film").foregroundStyle(.white.opacity(0.35)))
                }
            }
            .frame(width: 140, height: 105)
            .clipped()
            VStack(alignment: .leading, spacing: 1) {
                Handwriting(text: tape.label.isEmpty ? "untitled" : tape.label, size: 14)
                    .lineLimit(1)
                Handwriting(text: "\(tape.clips.count) \(tape.clips.count == 1 ? "scene" : "scenes")  \(tape.running.counterText)",
                            size: 12, color: Color(white: 0.35))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(red: 0.97, green: 0.96, blue: 0.93))
        }
        .frame(width: 140)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .shadow(color: .black.opacity(0.5), radius: 4, y: 2)
    }
}

/// One plank of tapes, newest nearest.
struct ShelfRow: View {
    let tapes: [Tape]
    let format: TapeFormat
    let selected: UUID?
    let pick: (Tape) -> Void

    var body: some View {
        let h = CassetteSpine.size(format).height
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(tapes) { t in
                        CassetteSpine(tape: t)
                            .offset(y: selected == t.id ? -14 : 0)
                            .contentShape(Rectangle().inset(by: -2))
                            .onTapGesture { pick(t) }
                            .accessibilityElement()
                            .accessibilityLabel(t.spoken)
                            .accessibilityAddTraits(.isButton)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .frame(height: h + 18, alignment: .bottom)
            }
            WoodPlank()
                .frame(height: 16)
        }
        .padding(.bottom, 14)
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
        .clipped()
    }
}

/// A plank of oiled wood with a front lip.
struct WoodPlank: View {
    var body: some View {
        ZStack {
            if let skin = Skin.image("shelf_plank") {
                Image(uiImage: skin).resizable(resizingMode: .tile)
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
                Rectangle().fill(Color.white.opacity(0.18)).frame(height: 1)
                Spacer()
                Rectangle().fill(Color.black.opacity(0.4)).frame(height: 2)
            }
        }
        .shadow(color: .black.opacity(0.6), radius: 5, y: 4)
    }
}
