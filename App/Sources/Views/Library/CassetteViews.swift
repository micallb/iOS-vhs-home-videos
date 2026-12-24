import SwiftUI

/// Handwriting on a label: a felt-tip pen on paper.
struct Handwriting: View {
    let text: String
    let size: CGFloat
    var color = Color(red: 0.08, green: 0.1, blue: 0.28)
    /// Follows the text size set on the phone (lists), or stays the size of the object it's on.
    var scales = false
    var lines = 2
    var face = Hand.house.font

    private var font: Font {
        // Bradley Hand is drawn smaller than Noteworthy.
        let s = max(size, 4) * (face == Hand.house.font ? 1 : 1.14)
        return scales ? .custom(face, size: s, relativeTo: .body) : .custom(face, fixedSize: s)
    }

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(color.opacity(0.88))
            .background(Text(text).font(font)
                .foregroundStyle(color.opacity(0.25)).blur(radius: max(0.3, size * 0.03)))
            .lineLimit(lines)
            .minimumScaleFactor(lines == 1 ? 0.45 : 0.5)
            .multilineTextAlignment(.leading)
    }
}

/// A cassette's case standing on the shelf, spine out, with its handwritten spine label.
struct CassetteSpine: View {
    let tape: Tape

    static func size(_ f: TapeFormat) -> CGSize {
        switch f {
        case .vhsc: return CGSize(width: 46, height: 160)
        case .hi8: return CGSize(width: 36, height: 147)
        case .minidv: return CGSize(width: 32, height: 122)
        case .pocket: return CGSize(width: 48, height: 64)
        }
    }

    var body: some View {
        let s = Self.size(tape.format)
        if tape.format == .pocket {
            MemoryCard(tape: tape).frame(width: s.width, height: s.height)
        } else if let photo = HoledPhoto.load("spine_\(tape.format.rawValue)_\(tape.shell)") {
            // The photographed case: our label paper and handwriting show through its label window.
            let r = photo.hole(in: CGRect(origin: .zero, size: s))
            ZStack(alignment: .topLeading) {
                ZStack {
                    CassetteStyle.labelPaper(tape.format).grain(0.08, blend: .multiply)
                    let hand = tape.hand, year = tape.spineYear
                    let foot = (year == nil ? 0 : 13) + (tape.starred ? 12 : 0) as CGFloat
                    Handwriting(text: tape.label.isEmpty ? " " : tape.label, size: min(r.width * 0.58, 19), color: hand.ink, lines: 1, face: hand.font)
                        .frame(width: max(r.height * 0.94 - foot, 10))
                        .rotationEffect(.degrees(-90 + hand.tilt))
                        .offset(y: -foot / 2)
                    // The year at the foot, and a star if there's a marked moment on it.
                    VStack(spacing: 1) {
                        if tape.starred { GoldStar().frame(width: 11, height: 11) }
                        if let year { Handwriting(text: year, size: 10.5, color: hand.ink, lines: 1, face: hand.font).frame(height: 12) }
                    }
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 2)
                }
                .frame(width: r.width, height: r.height)
                .clipped()
                .offset(x: r.minX, y: r.minY)
                Image(uiImage: photo.image).resizable().frame(width: s.width, height: s.height)
            }
            .frame(width: s.width, height: s.height)
            .shadow(color: .black.opacity(0.5), radius: 1.5, x: 1, y: 1)
        } else {
            let shape = RoundedRectangle(cornerRadius: 2.5, style: .continuous)
            ZStack {
                shape.fill(LinearGradient(colors: [CassetteStyle.shell(tape).opacity(0.95), CassetteStyle.shell(tape)],
                                          startPoint: .leading, endPoint: .trailing))
                    .grain(0.12)
                // clear case sleeve sheen
                LinearGradient(colors: [.white.opacity(0.22), .clear, .white.opacity(0.06), .black.opacity(0.25)],
                               startPoint: .leading, endPoint: .trailing)
                // spine label
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(CassetteStyle.labelPaper(tape.format))
                    .grain(0.08, blend: .multiply)
                    .padding(.horizontal, 3.5)
                    .padding(.vertical, s.height * 0.08)
                    .overlay {
                        Handwriting(text: tape.label.isEmpty ? " " : tape.label, size: s.width * 0.42, lines: 1)
                            .frame(width: s.height * 0.8)
                            .rotationEffect(.degrees(-90))
                    }
                VStack {
                    Spacer()
                    Text("\(tape.minutes)")
                        .font(.system(size: 7, weight: .heavy).width(.condensed))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.bottom, 2)
                }
            }
            .frame(width: s.width, height: s.height)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.black.opacity(0.5), lineWidth: 0.6))
            .shadow(color: .black.opacity(0.5), radius: 1.5, x: 1, y: 1)
        }
    }
}

/// The pocket camera keeps its films in memory; on the shelf they're memory cards.
struct MemoryCard: View {
    let tape: Tape

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let shape = Path { p in
                p.move(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: w * 0.72, y: 0))
                p.addLine(to: CGPoint(x: w, y: h * 0.2))
                p.addLine(to: CGPoint(x: w, y: h))
                p.addLine(to: CGPoint(x: 0, y: h))
                p.closeSubpath()
            }
            ZStack {
                shape.fill(CassetteStyle.shell(tape))
                Rectangle().fill(CassetteStyle.labelPaper(.pocket))
                    .frame(width: w * 0.8, height: h * 0.45)
                    .position(x: w / 2, y: h * 0.6)
                    .overlay {
                        Handwriting(text: tape.label.isEmpty ? " " : tape.label, size: h * 0.16)
                            .frame(width: w * 0.76, height: h * 0.4)
                            .position(x: w / 2, y: h * 0.6)
                    }
                HStack(spacing: w * 0.06) {
                    ForEach(0..<5, id: \.self) { _ in
                        Rectangle().fill(Color(red: 0.85, green: 0.72, blue: 0.38)).frame(width: w * 0.08, height: h * 0.12)
                    }
                }
                .position(x: w / 2, y: h * 0.12)
            }
            .clipShape(shape)
            .shadow(color: .black.opacity(0.5), radius: 1.5, x: 1, y: 1)
        }
    }
}

/// The cassette seen face on, label and all. The label is an editable field when
/// `editing` is bound.
struct CassetteFace: View {
    let tape: Tape
    var label: Binding<String>?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let shape = RoundedRectangle(cornerRadius: max(w * 0.03, 2), style: .continuous)
            ZStack {
                shape.fill(LinearGradient(colors: [CassetteStyle.shell(tape).opacity(0.9), CassetteStyle.shell(tape)],
                                          startPoint: .top, endPoint: .bottom))
                    .grain(0.14)
                if let skin = Skin.image(Self.skinName(tape)) {
                    // A photographed shell has its own windows; only the label is ours.
                    Image(uiImage: skin).resizable().clipShape(shape)
                } else {
                    windows(w: w, h: h)
                }
                labelArea(w: w, h: h)
                // moulded sheen
                LinearGradient(colors: [.white.opacity(0.18), .clear, .black.opacity(0.2)], startPoint: .top, endPoint: .bottom)
                    .clipShape(shape)
                    .allowsHitTesting(false)
            }
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.3), .black.opacity(0.5)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.55), radius: 8, y: 5)
        }
        .aspectRatio(CassetteStyle.aspect(tape.format), contentMode: .fit)
    }

    /// Photographed shells from ASSETS.md replace the drawn body when present.
    static func skinName(_ t: Tape) -> String {
        "shell_\(t.format.rawValue)_\(t.shell)"
    }

    /// Where the label sits, as fractions of the face.
    static func labelRect(_ f: TapeFormat) -> CGRect {
        switch f {
        case .vhsc: return CGRect(x: 0.07, y: 0.08, width: 0.62, height: 0.56)
        case .hi8: return CGRect(x: 0.08, y: 0.52, width: 0.84, height: 0.38)
        case .minidv: return CGRect(x: 0.08, y: 0.08, width: 0.84, height: 0.42)
        case .pocket: return CGRect(x: 0.1, y: 0.42, width: 0.8, height: 0.45)
        }
    }

    @ViewBuilder private func windows(w: CGFloat, h: CGFloat) -> some View {
        switch tape.format {
        case .vhsc:
            // one small window over the take-up reel
            window(CGRect(x: w * 0.74, y: h * 0.18, width: w * 0.19, height: h * 0.36), reels: 1)
        case .hi8:
            window(CGRect(x: w * 0.2, y: h * 0.12, width: w * 0.6, height: h * 0.3), reels: 2)
        case .minidv:
            window(CGRect(x: w * 0.25, y: h * 0.58, width: w * 0.5, height: h * 0.26), reels: 2)
        case .pocket:
            EmptyView()
        }
    }

    private func window(_ r: CGRect, reels: Int) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: r.height * 0.25).fill(Color.black.opacity(0.9))
            HStack(spacing: r.width * 0.2) {
                ForEach(0..<reels, id: \.self) { _ in
                    Circle().fill(Color(red: 0.16, green: 0.12, blue: 0.1))
                        .overlay(Circle().fill(Color(white: 0.85)).padding(r.height * 0.28))
                        .frame(width: r.height * 0.8, height: r.height * 0.8)
                }
            }
            LinearGradient(colors: [.white.opacity(0.25), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                .clipShape(RoundedRectangle(cornerRadius: r.height * 0.25))
        }
        .frame(width: r.width, height: r.height)
        .position(x: r.midX, y: r.midY)
    }

    @ViewBuilder private func labelArea(w: CGFloat, h: CGFloat) -> some View {
        let lr = Self.labelRect(tape.format)
        let r = CGRect(x: lr.minX * w, y: lr.minY * h, width: lr.width * w, height: lr.height * h)
        let fontSize = max(8, min(r.height * 0.3, r.width * 0.11))
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(CassetteStyle.labelPaper(tape.format))
                .grain(0.1, blend: .multiply)
            // ruled lines
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { _ in
                    Spacer()
                    Rectangle().fill(Color(red: 0.4, green: 0.5, blue: 0.7).opacity(0.25)).frame(height: 0.7)
                }
                Spacer().frame(height: r.height * 0.1)
            }
            .padding(.horizontal, r.width * 0.04)
            Text("\(tape.minutes)")
                .font(.system(size: max(6, fontSize * 0.42), weight: .heavy).width(.condensed))
                .foregroundStyle(Color.black.opacity(0.55))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(r.width * 0.03)
            if let label {
                TextField("", text: label)
                    .font(.custom(tape.hand.font, size: fontSize * (tape.hand.font == Hand.house.font ? 1 : 1.14)))
                    .foregroundStyle(tape.hand.ink.opacity(0.9))
                    .tint(tape.hand.ink)
                    .submitLabel(.done)
                    .padding(.horizontal, r.width * 0.05)
                    .padding(.top, r.height * 0.12)
                    .accessibilityLabel("Label")
            } else {
                Handwriting(text: tape.label, size: fontSize, color: tape.hand.ink, face: tape.hand.font)
                    .rotationEffect(.degrees(tape.hand.tilt * 0.6), anchor: .leading)
                    .padding(.horizontal, r.width * 0.05)
                    .padding(.top, r.height * 0.12)
            }
        }
        .frame(width: r.width, height: r.height)
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .position(x: r.midX, y: r.midY)
    }
}

/// A shrink-wrapped pack of blank tapes on the end of the shelf.
struct BlankPack: View {
    let format: TapeFormat
    let minutes: Int

    var body: some View {
        let s = CassetteSpine.size(format)
        let size = CGSize(width: s.width * 3 + 2, height: s.height)
        if let photo = HoledPhoto.load("pack_\(format.rawValue)") {
            // The photographed pack, its length printed in the band left for it.
            let r = photo.hole(in: CGRect(origin: .zero, size: size))
            let band = photo.panelColor
            ZStack(alignment: .topLeading) {
                ZStack {
                    band
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(minutes)")
                            .font(.system(size: r.height * 0.72, weight: .black).width(.compressed))
                        Text(format == .pocket ? "GB" : "MIN")
                            .font(.system(size: r.height * 0.26, weight: .heavy).width(.condensed))
                    }
                    .foregroundStyle(photo.isDark ? Color.white.opacity(0.92) : Color.black.opacity(0.82))
                    .minimumScaleFactor(0.4)
                    .lineLimit(1)
                }
                .frame(width: r.width, height: r.height)
                .clipped()
                .offset(x: r.minX, y: r.minY)
                Image(uiImage: photo.image).resizable().frame(width: size.width, height: size.height)
            }
            .frame(width: size.width, height: size.height)
            .shadow(color: .black.opacity(0.5), radius: 1.5, x: 1, y: 1)
            .accessibilityElement()
            .accessibilityLabel("Pack of blank \(minutes) minute tapes")
            .accessibilityAddTraits(.isButton)
        } else {
            drawn(s)
        }
    }

    private func drawn(_ s: CGSize) -> some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        return ZStack {
            HStack(spacing: 1) {
                ForEach(0..<3, id: \.self) { i in
                    Rectangle().fill(CassetteStyle.shells(format)[i % CassetteStyle.shells(format).count])
                }
            }
            // printed card band
            VStack(spacing: 2) {
                Text("\(minutes)")
                    .font(.system(size: s.width * 0.55, weight: .black).width(.compressed))
                Text(format == .pocket ? "GB" : "MIN")
                    .font(.system(size: 7, weight: .heavy).width(.condensed))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(Color(red: 0.8, green: 0.16, blue: 0.12))
            // cellophane
            LinearGradient(colors: [.white.opacity(0.35), .clear, .white.opacity(0.12), .clear],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .frame(width: s.width * 3 + 2, height: s.height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.35), lineWidth: 0.6))
        .shadow(color: .black.opacity(0.5), radius: 1.5, x: 1, y: 1)
        .accessibilityElement()
        .accessibilityLabel("Pack of blank \(minutes) minute tapes")
        .accessibilityAddTraits(.isButton)
    }
}

/// A photographed cut-out with one window the app fills (a spine's label, a pack's band),
/// measured by scripts/import_skin.py.
struct HoledPhoto {
    private struct Layout: Decodable {
        let size: [Double]
        let hole: [Double]
        let panel: [Int]?
    }

    let image: UIImage
    private let layout: Layout

    static func load(_ name: String) -> HoledPhoto? {
        guard let img = Skin.image(name), let l = Skin.decode(Layout.self, name), l.hole.count == 4 else { return nil }
        return HoledPhoto(image: img, layout: l)
    }

    func hole(in box: CGRect) -> CGRect {
        CGRect(fractions: layout.hole, in: box) ?? box.insetBy(dx: box.width * 0.2, dy: box.height * 0.2)
    }

    var panelColor: Color {
        guard let p = layout.panel, p.count == 3 else { return Color(white: 0.15) }
        return Color(red: Double(p[0]) / 255, green: Double(p[1]) / 255, blue: Double(p[2]) / 255)
    }

    var isDark: Bool {
        guard let p = layout.panel, p.count == 3 else { return true }
        return Double(p[0]) * 0.299 + Double(p[1]) * 0.587 + Double(p[2]) * 0.114 < 140
    }
}
