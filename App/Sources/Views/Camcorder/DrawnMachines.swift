import SwiftUI
import UIKit

// The drawn machines, used until a machine's photographs exist. Each kind of camcorder is
// built differently: an eyepiece you look into, a flip-out LCD on its hinge, a slab with
// a big screen, or a pocket camera with its button cross.

/// Whatever this machine shows the picture on.
struct MachineScreen: View {
    @Environment(Camcorder.self) var cam

    var body: some View {
        let m = cam.machine
        switch m.screen {
        case .evfMono, .evfColor:
            EyepieceView()
        case .lcd:
            if m.format == .pocket || m.id == "bigview92" {
                LCDPanel()
            } else {
                FlipLCD()
            }
        }
    }
}

/// An eyepiece viewfinder: a ribbed rubber eyecup, and the little tube's picture inside it.
struct EyepieceView: View {
    @Environment(Camcorder.self) var cam
    @Environment(MotionLight.self) var light

    var body: some View {
        GeometryReader { geo in
            let d = max(min(geo.size.width, geo.size.height * 1.12), 1)
            let pw = d * 0.70, ph = pw * 3 / 4
            ZStack {
                // the rubber cup
                Ellipse()
                    .fill(RadialGradient(colors: [Color(white: 0.02), Color(white: 0.10), Color(white: 0.19), Color(white: 0.07)],
                                         center: .center, startRadius: d * 0.25, endRadius: d * 0.5))
                    .overlay(
                        Ellipse()
                            .strokeBorder(Color.black.opacity(0.55),
                                          style: StrokeStyle(lineWidth: d * 0.035, dash: [1.5, 4.5]))
                            .padding(d * 0.035)
                    )
                    .overlay(Ellipse().strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .black.opacity(0.6)],
                                                                   startPoint: .top, endPoint: .bottom), lineWidth: 1.5))
                    .grain(0.2)
                    .clipShape(Ellipse())
                    .frame(width: d, height: d * 0.86)
                    .shadow(color: .black.opacity(0.7), radius: 12, y: 8)
                // the throat of the eyepiece
                Ellipse()
                    .fill(Color.black)
                    .frame(width: pw * 1.18, height: ph * 1.30)
                // the picture, seen through the lens: bright in the middle, falling off at the rim
                ZStack {
                    ViewfinderScreen(renderer: cam.renderer)
                    ViewfinderOSD(width: pw)
                    RadialGradient(colors: [.clear, .clear, .black.opacity(0.75)],
                                   center: .center, startRadius: 0, endRadius: pw * 0.62)
                        .allowsHitTesting(false)
                    // the eye lens catches the light
                    Ellipse()
                        .fill(LinearGradient(colors: [.white.opacity(0.12), .clear], startPoint: .top, endPoint: .center))
                        .frame(width: pw * 0.8, height: ph * 0.5)
                        .offset(x: -pw * 0.08 + light.tilt.x * 10, y: -ph * 0.22 + light.tilt.y * 8)
                        .allowsHitTesting(false)
                }
                .frame(width: pw, height: ph)
                .clipShape(RoundedRectangle(cornerRadius: pw * 0.09, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    // the REC lamp inside the finder
                    TallyLamp(on: cam.recording).padding(pw * 0.05)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityLabel("Viewfinder")
    }
}

/// A flip-out LCD: the panel swung open on its hinge, in the body's own colour.
struct FlipLCD: View {
    @Environment(Camcorder.self) var cam

    var body: some View {
        let m = cam.machine
        HStack(spacing: 0) {
            // the hinge barrel
            VStack(spacing: 10) {
                ForEach(0..<2, id: \.self) { _ in
                    Capsule()
                        .fill(LinearGradient(colors: [Color(white: 0.55), Color(white: 0.18), Color(white: 0.40)],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: 10, height: 42)
                        .shadow(color: .black.opacity(0.6), radius: 2, x: 1)
                }
            }
            .frame(width: 12)
            // the panel
            LCDPanel()
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(LinearGradient(colors: [m.bodyTop.opacity(0.95), m.bodyBottom], startPoint: .top, endPoint: .bottom))
                        .grain(0.12)
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(LinearGradient(colors: [.white.opacity(0.3), .black.opacity(0.6)],
                                                         startPoint: .top, endPoint: .bottom), lineWidth: 1.2))
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .shadow(color: .black.opacity(0.6), radius: 10, x: 4, y: 8)
                )
        }
    }
}

/// The pocket camera's button cross: + over ▶ ● trash over −, and a small key beneath.
struct PocketControls: View {
    @Environment(Camcorder.self) var cam
    let showMenu: () -> Void
    let askDelete: () -> Void

    var body: some View {
        let light = cam.machine.isLight
        let ring: Color = light ? Color(white: 0.82) : Color(white: 0.14)
        VStack(spacing: 10) {
            ZStack {
                // the moulded pad the keys sit in
                RoundedRectangle(cornerRadius: 46, style: .continuous)
                    .fill(ring)
                    .overlay(RoundedRectangle(cornerRadius: 46, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.black.opacity(0.35), .white.opacity(0.25)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1.5))
                    .frame(width: 200, height: 190)
                VStack(spacing: 6) {
                    key(.zoomIn, size: 48)
                    HStack(spacing: 10) {
                        key(.play, size: 48)
                        key(.record, size: 74)
                        key(.trash, size: 48)
                    }
                    key(.zoomOut, size: 48)
                }
            }
            key(.menu, size: 26)
        }
    }

    private func key(_ c: Control, size: CGFloat) -> some View {
        ControlKey(control: c, showMenu: showMenu, askDelete: askDelete) { down in
            PocketKey(control: c, down: down, light: cam.machine.isLight)
        }
        .frame(width: size, height: size)
    }
}

/// One round pocket-camera key with its printed symbol.
struct PocketKey: View {
    @Environment(Camcorder.self) var cam
    let control: Control
    let down: Bool
    let light: Bool

    var body: some View {
        let red = control == .record
        let ink: Color = light ? Color(white: 0.25) : Color(white: 0.85)
        ZStack {
            Circle()
                .fill(red ? AnyShapeStyle(RadialGradient(colors: [Color(red: 1, green: 0.32, blue: 0.28), Color(red: 0.70, green: 0.04, blue: 0.04)],
                                                         center: UnitPoint(x: 0.4, y: 0.3), startRadius: 0, endRadius: 40))
                          : AnyShapeStyle(LinearGradient(colors: light ? [Color(white: 0.98), Color(white: 0.86)] : [Color(white: 0.22), Color(white: 0.08)],
                                                         startPoint: .top, endPoint: .bottom)))
                .overlay(Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .black.opacity(0.35)],
                                                              startPoint: .top, endPoint: .bottom), lineWidth: 1))
            symbol(ink: ink)
        }
        .brightness(down ? -0.08 : 0)
        .scaleEffect(down ? 0.95 : 1)
        .shadow(color: .black.opacity(down ? 0.2 : 0.45), radius: down ? 1 : 3, y: down ? 0.5 : 2)
    }

    @ViewBuilder private func symbol(ink: Color) -> some View {
        switch control {
        case .record:
            if cam.recording {
                RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.9)).frame(width: 18, height: 18)
            }
        case .zoomIn: Image(systemName: "plus").font(.system(size: 18, weight: .bold)).foregroundStyle(ink)
        case .zoomOut: Image(systemName: "minus").font(.system(size: 18, weight: .bold)).foregroundStyle(ink)
        case .play: Image(systemName: "play.fill").font(.system(size: 16)).foregroundStyle(ink)
        case .trash: Image(systemName: "trash").font(.system(size: 16, weight: .medium)).foregroundStyle(ink)
        case .menu: Circle().fill(ink.opacity(0.5)).frame(width: 5, height: 5)
        default: EmptyView()
        }
    }
}

/// A coloured pinstripe moulded across the body, as many camcorders of the era had.
struct BodyStripe: View {
    let colors: [Color]

    var body: some View {
        VStack(spacing: 3) {
            ForEach(Array(colors.enumerated()), id: \.offset) { _, c in
                Rectangle().fill(c).frame(height: 3)
            }
        }
        .opacity(0.85)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The model name moulded into the body: which machine this is, and its year.
struct Nameplate: View {
    @Environment(Camcorder.self) var cam
    /// On the body itself (printed in the body's ink) or on the table above a photo.
    var onBody = true

    var body: some View {
        let m = cam.machine
        let ink: Color = onBody && m.isLight ? .black.opacity(0.55) : .white.opacity(onBody ? 0.6 : 0.75)
        VStack(spacing: 3) {
            Text("HOMEGRAIN  " + m.name.uppercased())
                .font(.system(size: 13, weight: .heavy, design: .default).width(.expanded))
                .tracking(2.5)
            Text(m.format.legend + "  \u{00B7}  " + String(m.year))
                .font(.system(size: 9, weight: .bold).width(.expanded))
                .tracking(2)
                .opacity(0.7)
        }
        .foregroundStyle(ink)
        .shadow(color: onBody && m.isLight ? .white.opacity(0.6) : .black.opacity(0.7), radius: 0, y: onBody ? 1 : 1.5)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .animation(.easeInOut(duration: 0.25), value: m.id)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(m.name), \(m.year)")
    }
}

/// The camcorder at your eye: the picture fills the phone, START/STOP and the zoom under
/// your thumb, the machine's other keys beside them. Tap the picture to see the camcorder.
struct FullFinder: View {
    @Environment(Camcorder.self) var cam
    @Environment(TapeLibrary.self) var library
    let close: () -> Void
    let showMenu: () -> Void
    @State private var confirmDelete = false

    /// The keys that stay on the body: shooting needs none of them.
    private static let main: Set<Control> = [.record, .zoomIn, .zoomOut, .menu, .eject]

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            let extras = cam.machine.controls.filter { !Self.main.contains($0) }
            let span: CGFloat = 104 + (extras.isEmpty ? 0 : 52)
            let availW = max(geo.size.width - (landscape ? span : 0) - 12, 1)
            let availH = max(geo.size.height - (landscape ? 0 : span) - 12, 1)
            let w = min(availW, availH * 4 / 3), h = w * 3 / 4
            let eyepiece = cam.machine.screen != .lcd
            ZStack {
                Color.black
                picture(w: w, h: h, eyepiece: eyepiece)
                    .frame(width: landscape ? geo.size.width - span : geo.size.width,
                           height: landscape ? geo.size.height : geo.size.height - span)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if landscape {
                    HStack(spacing: 0) {
                        if !extras.isEmpty {
                            VStack(spacing: 10) { extraKeys(extras) }.frame(width: 52)
                        }
                        VStack(spacing: 14) {
                            menuKey
                            Spacer(minLength: 0)
                            zoomKey(.zoomIn)
                            recordKey
                            zoomKey(.zoomOut)
                            Spacer(minLength: 0)
                            RollThumb()
                        }
                        .padding(.vertical, 14)
                        .frame(width: 104)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                } else {
                    VStack(spacing: 10) {
                        if !extras.isEmpty {
                            HStack(spacing: 10) { extraKeys(extras) }.frame(height: 40)
                        }
                        HStack(spacing: 0) {
                            RollThumb()
                            Spacer(minLength: 8)
                            zoomKey(.zoomOut)
                            recordKey.padding(.horizontal, 14)
                            zoomKey(.zoomIn)
                            Spacer(minLength: 8)
                            menuKey
                        }
                        .padding(.horizontal, 18)
                        .frame(height: 92)
                    }
                    .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        .deleteSceneDialog(isPresented: $confirmDelete)
    }

    private func picture(w: CGFloat, h: CGFloat, eyepiece: Bool) -> some View {
        ZStack {
            ViewfinderScreen(renderer: cam.renderer)
            ViewfinderOSD(width: w)
            if eyepiece {
                // looking through the eyepiece's optics: the picture falls off at the rim
                RadialGradient(colors: [.clear, .clear, .black.opacity(0.7)],
                               center: .center, startRadius: 0, endRadius: w * 0.66)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: eyepiece ? w * 0.08 : 6, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Viewfinder")
        .accessibilityHint("Shows the camcorder")
        .accessibilityAction(named: "Show the camcorder", close)
    }

    private var recordKey: some View {
        ControlKey(control: .record, showMenu: showMenu, askDelete: { confirmDelete = true }) { down in
            ZStack {
                Circle().fill(Color(white: 0.16))
                Circle().strokeBorder(.white.opacity(0.85), lineWidth: 3)
                RoundedRectangle(cornerRadius: cam.recording ? 6 : 28, style: .continuous)
                    .fill(Color(red: 0.86, green: 0.1, blue: 0.08))
                    .frame(width: cam.recording ? 28 : 56, height: cam.recording ? 28 : 56)
                    .scaleEffect(down ? 0.92 : 1)
            }
            .animation(.easeOut(duration: 0.18), value: cam.recording)
        }
        .frame(width: 72, height: 72)
    }

    private func zoomKey(_ c: Control) -> some View {
        ControlKey(control: c, showMenu: showMenu, askDelete: { confirmDelete = true }) { down in
            DrawnKey(control: c, down: down, light: false)
        }
        .frame(width: 52, height: 40)
    }

    private var menuKey: some View {
        ControlKey(control: .menu, showMenu: showMenu, askDelete: { confirmDelete = true }) { down in
            DrawnKey(control: .menu, down: down, light: false)
        }
        .frame(width: 56, height: 40)
    }

    private func extraKeys(_ list: [Control]) -> some View {
        ForEach(list, id: \.self) { c in
            ControlKey(control: c, showMenu: showMenu, askDelete: { confirmDelete = true }) { down in
                DrawnKey(control: c, down: down, light: false)
                    .overlay(alignment: .topTrailing) {
                        if let on = cam.lit(c) {
                            Circle()
                                .fill(on ? Color(red: 1, green: 0.3, blue: 0.2) : Color(white: 0.25))
                                .frame(width: 5, height: 5)
                                .padding(4)
                        }
                    }
            }
            .frame(width: 52, height: 40)
        }
    }
}

/// The newest video, small, in the corner: tap it for everything you've shot, and your tapes.
struct RollThumb: View {
    @Environment(Camcorder.self) var cam
    @Environment(TapeLibrary.self) var library

    var body: some View {
        let last = library.clips.last
        Button { cam.openShelf() } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(white: 0.12))
                if let last {
                    ClipThumbnail(url: library.url(of: last))
                        .id(last.id)
                }
            }
            .frame(width: 58, height: 58)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.5), lineWidth: 1.5))
        }
        .buttonStyle(KeyPress())
        .disabled(cam.recording || cam.finishing)
        .accessibilityLabel("Videos and tapes")
    }
}
