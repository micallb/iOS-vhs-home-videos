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

/// The drawn machine's screen brought up close: the picture as big as the view allows,
/// with W, T and START/STOP under your thumb. Tap the picture to put it back.
struct FullFinder: View {
    @Environment(Camcorder.self) var cam
    let close: () -> Void
    let showMenu: () -> Void
    let askDelete: () -> Void

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            let keysSpan: CGFloat = 96
            let availW = max(geo.size.width - (landscape ? keysSpan : 0) - 16, 1)
            let availH = max(geo.size.height - (landscape ? 0 : keysSpan) - 16, 1)
            let w = min(availW, availH * 4 / 3), h = w * 3 / 4
            let eyepiece = cam.machine.screen != .lcd
            let keys = Group {
                ControlKey(control: .zoomOut, showMenu: showMenu, askDelete: askDelete) { down in
                    DrawnKey(control: .zoomOut, down: down, light: cam.machine.isLight)
                }
                .frame(width: 56, height: 44)
                ControlKey(control: .zoomIn, showMenu: showMenu, askDelete: askDelete) { down in
                    DrawnKey(control: .zoomIn, down: down, light: cam.machine.isLight)
                }
                .frame(width: 56, height: 44)
                ControlKey(control: .record, showMenu: showMenu, askDelete: askDelete) { down in
                    DrawnKey(control: .record, down: down, light: cam.machine.isLight)
                }
                .frame(width: 78, height: 58)
            }
            ZStack {
                Color.black.opacity(0.94)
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
                .accessibilityHint("Puts the camcorder back")
                .accessibilityAction(named: "Put back", close)
                .frame(width: landscape ? geo.size.width - keysSpan : geo.size.width,
                       height: landscape ? geo.size.height : geo.size.height - keysSpan)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                Group {
                    if landscape {
                        VStack(spacing: 16) { keys }
                            .frame(width: keysSpan)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    } else {
                        HStack(spacing: 16) { keys }
                            .frame(height: keysSpan)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
            }
        }
    }
}
