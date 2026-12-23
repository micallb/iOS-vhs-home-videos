import SwiftUI
import UIKit

/// A tape playing back on a CRT television, with the deck it's in underneath.
struct TVView: View {
    let tape: Tape
    var startClip: UUID?
    /// Seconds into the tape to start at, when no scene was asked for.
    var startAt: Double = 0
    /// Turn to the plain picture, from here.
    var plain: ((Double) -> Void)?
    @Environment(\.dismiss) var dismiss
    @Environment(TapeLibrary.self) var library
    @Environment(Camcorder.self) var cam
    @Environment(AppSettings.self) var settings
    @State private var tv = TVPlayer()
    @State private var closing = false
    @State private var osd: String?
    @State private var osdToken = 0
    @State private var rested = false
    @State private var export: ExportRequest?

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            let deckH: CGFloat = landscape ? 118 : 150
            let availH = max(geo.size.height - deckH - 40 - (landscape ? 0 : 52), 100)
            let tvW = min(geo.size.width - 24, availH * 1.18)
            VStack(spacing: 14) {
                if !landscape { bar(landscape: false) }
                Spacer(minLength: 0)
                TVSet(tv: tv, osd: osd, closePower: close)
                    .frame(width: max(tvW, 100), height: max(tvW / 1.18, 85))
                DeckFront(tape: tape, tv: tv, act: act)
                    .frame(width: min(geo.size.width - 24, max(tvW, 300)), height: deckH)
                Spacer(minLength: 0)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .overlay { if landscape { bar(landscape: true) } }
        }
        .background(Backdrop())
        .sheet(item: $export) { ExportSheet(request: $0) }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task {
            guard !rested else { return }
            rested = true
            cam.beginRest()
            tv.powerOn()
            await tv.load(tape, library: library)
            guard !tv.failed else {
                osd = "NO TAPE"
                return
            }
            if let startClip, let t = tv.start(of: startClip) {
                tv.cue(t + startAt)
            } else if startAt > 0 {
                tv.cue(startAt)
            }
            tv.play()
            show("PLAY")
        }
        .onDisappear {
            library.leave(tape.id, at: tv.position)
            tv.stop()
            if rested { cam.endRest() }
            rested = false
        }
    }

    /// Scene by scene, and the ways off the television. In landscape they sit either side
    /// of the set; upright, above it.
    private func bar(landscape: Bool) -> some View {
        let many = tape.clips.count > 1
        let scenes = HStack(spacing: 4) {
            if many {
                Button { skip(-1) } label: { Image(systemName: "backward.end.fill") }
                    .accessibilityLabel("Previous scene")
                Text("\(min(tv.index + 1, tape.clips.count)) / \(tape.clips.count)")
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Palette.white)
                    .accessibilityLabel("Scene \(min(tv.index + 1, tape.clips.count)) of \(tape.clips.count)")
                Button { skip(1) } label: { Image(systemName: "forward.end.fill") }
                    .accessibilityLabel("Next scene")
            }
        }
        let ways = Group {
            Button {
                tv.pause()
                export = .tape(tape)
            } label: { Image(systemName: "square.and.arrow.up") }
                .accessibilityLabel("Save or share")
            if let plain {
                Button {
                    let at = tv.position
                    tv.stop()
                    plain(at)
                } label: { Image(systemName: "rectangle.inset.filled") }
                    .accessibilityLabel("Just the picture, without the television")
            }
        }
        return Group {
            if landscape {
                HStack(alignment: .top) {
                    VStack(spacing: 2) { scenes }
                    Spacer()
                    VStack(spacing: 2) { ways }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.horizontal, 10)
                .padding(.top, 8)
            } else {
                HStack { scenes; Spacer(); ways }.padding(.horizontal, 12).frame(height: 44)
            }
        }
        .buttonStyle(PlateButton())
    }

    private func skip(_ by: Int) {
        if settings.haptics { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
        tv.skip(by)
    }

    private func act(_ key: DeckKey.Kind) {
        if settings.haptics { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
        switch key {
        case .rewind: tv.rewind(); show(tv.mode == .rewind ? "REW" : "STOP")
        case .play: tv.play(); show("PLAY")
        case .pause: tv.pause(); show(tv.mode == .pause ? "PAUSE" : "PLAY")
        case .forward: tv.forward(); show(tv.mode == .forward ? "FF" : "STOP")
        case .stop: tv.stop(); show("STOP")
        case .eject: close()
        }
    }

    private func show(_ text: String) {
        osd = text
        osdToken += 1
        let token = osdToken
        let sticky = text == "PAUSE" || text == "REW" || text == "FF"
        guard !sticky else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            if osdToken == token { osd = nil }
        }
    }

    private func close() {
        guard !closing else { return }
        closing = true
        osd = nil
        tv.powerOff { dismiss() }
    }
}

/// The television: a moulded cabinet, the curved tube and its glass, speaker and power.
private struct TVSet: View {
    let tv: TVPlayer
    let osd: String?
    let closePower: () -> Void
    @Environment(MotionLight.self) var light
    @State private var blink = true

    var body: some View {
        if let photos = MachinePhotos.load(id: "tv", keys: 1) {
            PhotoTV(photos: photos, tv: tv, osd: osd, closePower: closePower)
        } else {
            drawn
        }
    }

    private var drawn: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let screenW = w * 0.80, screenH = screenW * 0.75
            let cabinet = RoundedRectangle(cornerRadius: w * 0.05, style: .continuous)
            ZStack(alignment: .top) {
                cabinet
                    .fill(LinearGradient(colors: [Color(white: 0.24), Color(white: 0.13)], startPoint: .top, endPoint: .bottom))
                    .overlay {
                        if let skin = Skin.image("tv_body") {
                            Image(uiImage: skin).resizable().clipShape(cabinet)
                        }
                    }
                    .grain(0.12)
                    .overlay(cabinet.strokeBorder(LinearGradient(colors: [.white.opacity(0.25), .black.opacity(0.6)],
                                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.7), radius: 18, y: 12)
                // the tube in its bezel
                ZStack {
                    RoundedRectangle(cornerRadius: screenW * 0.06, style: .continuous)
                        .fill(Color(white: 0.05))
                        .frame(width: screenW + w * 0.05, height: screenH + w * 0.05)
                    ZStack {
                        TubeScreen(tv: tv)
                        if let osd {
                            VStack {
                                HStack {
                                    PixelText(osd, dot: max(1.5, screenW / 170))
                                    Spacer()
                                }
                                Spacer()
                            }
                            .padding(screenW * 0.07)
                            .allowsHitTesting(false)
                        }
                        // reflections on the glass
                        RadialGradient(colors: [.white.opacity(0.10), .clear],
                                       center: UnitPoint(x: 0.25 + light.tilt.x * 0.2, y: 0.15 + light.tilt.y * 0.15),
                                       startRadius: 0, endRadius: screenW * 0.6)
                            .allowsHitTesting(false)
                        LinearGradient(colors: [.white.opacity(0.05), .clear, .clear], startPoint: .top, endPoint: .bottom)
                            .allowsHitTesting(false)
                    }
                    .frame(width: screenW, height: screenH)
                    .clipShape(RoundedRectangle(cornerRadius: screenW * 0.05, style: .continuous))
                }
                .padding(.top, h * 0.06)
                // speaker grille and power
                HStack(spacing: w * 0.04) {
                    Grille().frame(width: w * 0.42, height: h * 0.07)
                    Spacer()
                    Circle()
                        .fill(tv.powered ? Color(red: 0.35, green: 1, blue: 0.4) : Color(red: 0.6, green: 0.08, blue: 0.06))
                        .frame(width: 6, height: 6)
                        .shadow(color: tv.powered ? .green : .red, radius: 3)
                    Button(action: closePower) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(LinearGradient(colors: [Color(white: 0.35), Color(white: 0.18)], startPoint: .top, endPoint: .bottom))
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.black.opacity(0.6), lineWidth: 1))
                            .frame(width: w * 0.09, height: h * 0.05)
                    }
                    .buttonStyle(KeyPress())
                    .accessibilityLabel("Power")
                }
                .padding(.horizontal, w * 0.07)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, h * 0.045)
            }
        }
    }
}

/// Rows of punched holes over the speaker.
private struct Grille: View {
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 5
            var y: CGFloat = 2
            while y < size.height - 1 {
                var x: CGFloat = 2
                while x < size.width - 1 {
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2.2, height: 2.2)), with: .color(.black.opacity(0.75)))
                    x += step
                }
                y += step
            }
        }
    }
}

/// The tube, drawn by the CRT renderer.
private struct TubeScreen: UIViewRepresentable {
    let tv: TVPlayer

    func makeUIView(context: Context) -> MetalLayerView {
        let v = MetalLayerView()
        v.metalLayer.device = tv.crt?.device
        tv.crt?.layer = v.metalLayer
        return v
    }

    func updateUIView(_ v: MetalLayerView, context: Context) {
        if tv.crt?.layer !== v.metalLayer { tv.crt?.layer = v.metalLayer }
    }
}

/// The deck the tape plays in: its slot with the tape showing, the display and keys.
private struct DeckFront: View {
    let tape: Tape
    let tv: TVPlayer
    let act: (DeckKey.Kind) -> Void

    var body: some View {
        GeometryReader { geo in
            // A photographed deck whose keys come out too small to press is left drawn.
            if let photos = MachinePhotos.load(id: "deck", keys: DeckKey.Kind.allCases.count),
               photos.keysUsable(in: geo.size, controls: DeckKey.Kind.allCases.count) {
                PhotoDeck(photos: photos, tv: tv, mode: modeText, latched: latched, act: act)
            } else {
                drawn
            }
        }
    }

    private var drawn: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            ZStack {
                shape.fill(LinearGradient(colors: [Color(white: 0.66), Color(white: 0.46)], startPoint: .top, endPoint: .bottom))
                    .overlay {
                        if let skin = Skin.image("deck_face") {
                            Image(uiImage: skin).resizable().clipShape(shape)
                        } else {
                            // brushed finish
                            LinearGradient(colors: [.white.opacity(0.12), .clear, .white.opacity(0.06), .clear],
                                           startPoint: .leading, endPoint: .trailing)
                        }
                    }
                    .grain(0.12)
                    .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .black.opacity(0.4)],
                                                               startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    .shadow(color: .black.opacity(0.6), radius: 10, y: 6)
                VStack(spacing: h * 0.08) {
                    HStack(spacing: w * 0.04) {
                        // the slot, with the tape's label showing through the flap window
                        ZStack {
                            RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.06))
                            ZStack {
                                CassetteStyle.shell(tape)
                                Handwriting(text: tape.label.isEmpty ? " " : tape.label, size: h * 0.12)
                                    .lineLimit(1)
                                    .padding(.horizontal, 6)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(CassetteStyle.labelPaper(tape.format).padding(.vertical, h * 0.04))
                                    .padding(.horizontal, w * 0.03)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 2))
                            .padding(3)
                            LinearGradient(colors: [.white.opacity(0.25), .clear], startPoint: .top, endPoint: .bottom)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                        }
                        .frame(width: w * 0.48, height: h * 0.32)
                        // fluorescent display
                        ZStack {
                            RoundedRectangle(cornerRadius: 4).fill(Color(red: 0.03, green: 0.06, blue: 0.06))
                            HStack(spacing: 8) {
                                PixelText(modeText, dot: max(1, h * 0.018), color: Color(red: 0.45, green: 1, blue: 0.9), shadow: false)
                                PixelText(tv.position.counterText, dot: max(1.2, h * 0.022), color: Color(red: 0.45, green: 1, blue: 0.9), shadow: false)
                            }
                            .shadow(color: Color(red: 0.3, green: 1, blue: 0.85).opacity(0.8), radius: 3)
                        }
                        .frame(height: h * 0.32)
                    }
                    HStack(spacing: w * 0.02) {
                        ForEach(DeckKey.Kind.allCases, id: \.self) { k in
                            DeckKey(kind: k, latched: latched(k)) { act(k) }
                        }
                    }
                    .frame(height: h * 0.34)
                }
                .padding(.horizontal, w * 0.04)
            }
        }
    }

    private var modeText: String {
        switch tv.mode {
        case .play: return "PLAY"
        case .pause: return "PAUSE"
        case .rewind: return "REW"
        case .forward: return "FF"
        case .stopped: return "STOP"
        }
    }

    func latched(_ k: DeckKey.Kind) -> Bool {
        switch k {
        case .play: return tv.mode == .play
        case .pause: return tv.mode == .pause
        case .rewind: return tv.mode == .rewind
        case .forward: return tv.mode == .forward
        default: return false
        }
    }
}

/// A hard plastic transport key with its printed symbol; latches down while active.
struct DeckKey: View {
    enum Kind: CaseIterable { case rewind, play, pause, forward, stop, eject }
    let kind: Kind
    let latched: Bool
    let action: () -> Void

    private var symbol: String {
        switch kind {
        case .rewind: return "backward.fill"
        case .play: return "play.fill"
        case .pause: return "pause.fill"
        case .forward: return "forward.fill"
        case .stop: return "stop.fill"
        case .eject: return "eject.fill"
        }
    }

    private var name: String { Self.spokenName(kind) }

    static func spokenName(_ kind: Kind) -> String {
        switch kind {
        case .rewind: return "Rewind"
        case .play: return "Play"
        case .pause: return "Pause"
        case .forward: return "Fast forward"
        case .stop: return "Stop"
        case .eject: return "Eject"
        }
    }

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(LinearGradient(colors: latched ? [Color(white: 0.16), Color(white: 0.24)] : [Color(white: 0.30), Color(white: 0.16)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(latched ? 0.08 : 0.3), .black.opacity(0.6)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1))
                .overlay(
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(kind == .play && latched ? 1 : 0.75))
                )
                .offset(y: latched ? 1.5 : 0)
                .shadow(color: .black.opacity(latched ? 0.2 : 0.6), radius: latched ? 0.5 : 2, y: latched ? 0.5 : 2)
        }
        .buttonStyle(KeyPress())
        .accessibilityLabel(name)
        .accessibilityAddTraits(latched ? .isSelected : [])
    }
}

/// The photographed television: the tube glowing behind its glass, its own power key.
private struct PhotoTV: View {
    let photos: MachinePhotos
    let tv: TVPlayer
    let osd: String?
    let closePower: () -> Void
    @Environment(MotionLight.self) var light

    var body: some View {
        GeometryReader { geo in
            let box = photos.box(in: geo.size)
            ZStack(alignment: .topLeading) {
                if let r = CGRect(fractions: photos.layout.screen, in: box) {
                    let fw = max(r.width, r.height * 4 / 3), fh = fw * 3 / 4
                    ZStack {
                        Color.black
                        TubeScreen(tv: tv).frame(width: fw, height: fh)
                        if let osd {
                            PixelText(osd, dot: max(1.5, r.width / 170))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                .padding(r.width * 0.08)
                        }
                        RadialGradient(colors: [.white.opacity(0.10), .clear],
                                       center: UnitPoint(x: 0.25 + light.tilt.x * 0.2, y: 0.15 + light.tilt.y * 0.15),
                                       startRadius: 0, endRadius: r.width * 0.6)
                    }
                    .frame(width: r.width, height: r.height)
                    .clipped()
                    .offset(x: r.minX, y: r.minY)
                    .allowsHitTesting(false)
                }
                if let slot = CGRect(fractions: photos.layout.keys, in: box) {
                    PanelRecess(rect: slot, color: photos.layout.panelColor)
                }
                Image(uiImage: photos.face)
                    .resizable()
                    .frame(width: box.width, height: box.height)
                    .shadow(color: .black.opacity(0.7), radius: 18, y: 12)
                    .offset(x: box.minX, y: box.minY)
                    .allowsHitTesting(false)
                if let r = photos.keyRects(in: box)?.first, let img = photos.key(0) {
                    PhotoKeyButton(image: img, rect: r, latched: !tv.powered, label: "Power", action: closePower)
                } else if let slot = CGRect(fractions: photos.layout.keys, in: box) {
                    Button(action: closePower) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(LinearGradient(colors: [Color(white: 0.35), Color(white: 0.18)], startPoint: .top, endPoint: .bottom))
                    }
                    .buttonStyle(KeyPress())
                    .frame(width: slot.width, height: slot.height)
                    .offset(x: slot.minX, y: slot.minY)
                    .accessibilityLabel("Power")
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
    }
}

/// The photographed video deck: its display window lit, its own transport keys.
private struct PhotoDeck: View {
    let photos: MachinePhotos
    let tv: TVPlayer
    let mode: String
    let latched: (DeckKey.Kind) -> Bool
    let act: (DeckKey.Kind) -> Void

    var body: some View {
        GeometryReader { geo in
            let box = photos.box(in: geo.size)
            let kinds = DeckKey.Kind.allCases
            ZStack(alignment: .topLeading) {
                if let r = CGRect(fractions: photos.layout.screen, in: box) {
                    // the fluorescent display behind its smoked window
                    let glow = Color(red: 0.45, green: 1, blue: 0.9)
                    let time = tv.position.counterText
                    // As tall as the window allows, and never wider than it.
                    let across = CGFloat(PixelFont.layout([mode], alignRight: false).cols + 1) * 0.82
                        + CGFloat(PixelFont.layout([time], alignRight: false).cols + 1) + 3.5
                    let dot = min(r.height * 0.085, r.width * 0.9 / max(across, 1))
                    HStack(spacing: dot * 3.5) {
                        PixelText(mode, dot: dot * 0.82, color: glow, shadow: false)
                        PixelText(time, dot: dot, color: glow, shadow: false)
                    }
                    .shadow(color: Color(red: 0.3, green: 1, blue: 0.85).opacity(0.8), radius: 3)
                    .frame(width: r.width, height: r.height)
                    .background(Color(red: 0.03, green: 0.06, blue: 0.06))
                    .offset(x: r.minX, y: r.minY)
                    .allowsHitTesting(false)
                }
                if let slot = CGRect(fractions: photos.layout.keys, in: box) {
                    PanelRecess(rect: slot, color: photos.layout.panelColor)
                }
                Image(uiImage: photos.face)
                    .resizable()
                    .frame(width: box.width, height: box.height)
                    .shadow(color: .black.opacity(0.6), radius: 10, y: 6)
                    .offset(x: box.minX, y: box.minY)
                    .allowsHitTesting(false)
                if let rects = photos.keyRects(in: box), rects.count == kinds.count {
                    let touch = MachinePhotos.touchRects(rects)
                    ForEach(Array(kinds.enumerated()), id: \.offset) { i, k in
                        if let img = photos.key(i) {
                            PhotoKeyButton(image: img, rect: rects[i], touch: touch[i], latched: latched(k), label: DeckKey.spokenName(k)) { act(k) }
                        }
                    }
                } else if let slot = CGRect(fractions: photos.layout.keys, in: box) {
                    HStack(spacing: slot.width * 0.02) {
                        ForEach(kinds, id: \.self) { k in
                            DeckKey(kind: k, latched: latched(k)) { act(k) }
                        }
                    }
                    .frame(width: slot.width, height: slot.height)
                    .offset(x: slot.minX, y: slot.minY)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
    }
}
