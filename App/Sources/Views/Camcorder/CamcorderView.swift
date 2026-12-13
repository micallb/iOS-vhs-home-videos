import SwiftUI
import UIKit
import AVFoundation

/// The camcorder: its LCD with the live picture, and the controls on its side.
struct CamcorderView: View {
    @Environment(Camcorder.self) var cam
    @Environment(AppSettings.self) var settings
    let showMenu: () -> Void

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let landscape = size.width > size.height * 1.15
            let pad: CGFloat = 14
            Group {
                if landscape {
                    let panelW = min(size.width * 0.70, (size.height - pad * 2) * 4 / 3 + 24)
                    HStack(spacing: pad) {
                        LCDPanel().frame(width: max(panelW, 1))
                        ControlPanel(vertical: true, showMenu: showMenu)
                    }
                } else {
                    VStack(spacing: pad) {
                        LCDPanel()
                        ControlPanel(vertical: false, showMenu: showMenu)
                    }
                }
            }
            .padding(pad)
            .background(BodyShell())
            .frame(width: size.width, height: size.height)
        }
    }
}

/// Moulded charcoal plastic with a soft sheen that follows the tilt.
struct BodyShell: View {
    @Environment(MotionLight.self) var light

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        shape
            .fill(LinearGradient(colors: [Color(white: 0.22), Color(white: 0.13), Color(white: 0.09)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay {
                if let skin = Skin.image("body_charcoal") {
                    Image(uiImage: skin).resizable().scaledToFill().clipShape(shape)
                }
            }
            .grain(0.14)
            .overlay(
                shape.fill(RadialGradient(colors: [.white.opacity(0.10), .clear],
                                          center: UnitPoint(x: 0.3 + light.tilt.x * 0.3, y: 0.05 + light.tilt.y * 0.2),
                                          startRadius: 0, endRadius: 420))
            )
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .black.opacity(0.6)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1.5))
            .clipShape(shape)
            .shadow(color: .black.opacity(0.65), radius: 20, y: 12)
    }
}

/// The LCD: a recessed glossy bezel, the live picture, and the on-screen display.
struct LCDPanel: View {
    @Environment(Camcorder.self) var cam
    @Environment(MotionLight.self) var light

    var body: some View {
        GeometryReader { geo in
            let bezel: CGFloat = 12
            let availW = max(geo.size.width - bezel * 2, 1), availH = max(geo.size.height - bezel * 2, 1)
            let w = min(availW, availH * 4 / 3), h = w * 3 / 4
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(white: 0.04))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.black, .white.opacity(0.14)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1.2))
                    .frame(width: w + bezel * 2, height: h + bezel * 2)
                ZStack {
                    ViewfinderScreen(renderer: cam.renderer)
                    ViewfinderOSD(width: w)
                    // The glass over the panel catches the light.
                    LinearGradient(colors: [.white.opacity(0.07), .clear, .clear, .white.opacity(0.025)],
                                   startPoint: UnitPoint(x: 0.05 + light.tilt.x * 0.25, y: 0),
                                   endPoint: UnitPoint(x: 0.95, y: 1 + light.tilt.y * 0.25))
                        .allowsHitTesting(false)
                }
                .frame(width: w, height: h)
                .clipShape(RoundedRectangle(cornerRadius: 3))
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// The side of the camcorder: the format selector and the keys.
struct ControlPanel: View {
    @Environment(Camcorder.self) var cam
    @Environment(AppSettings.self) var settings
    let vertical: Bool
    let showMenu: () -> Void

    var body: some View {
        let keys = Group {
            RubberKey(legend: "DATE", lit: cam.dateStamp) {
                click()
                cam.dateStamp.toggle()
            }
            RubberKey(legend: "SELF", lit: cam.position == .front) {
                click()
                cam.flipCamera()
            }
            RubberKey(legend: "MENU", lit: nil) {
                click()
                showMenu()
            }
        }
        if vertical {
            VStack(spacing: 18) {
                FormatSelector(vertical: true)
                Spacer(minLength: 0)
                keys
            }
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 18) {
                FormatSelector(vertical: false)
                HStack(spacing: 14) { keys }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
        }
    }

    private func click() {
        if settings.haptics { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.8) }
    }
}

/// A sliding switch with a detent for each format, legends printed beside it.
struct FormatSelector: View {
    @Environment(Camcorder.self) var cam
    @Environment(AppSettings.self) var settings
    let vertical: Bool

    var body: some View {
        let all = TapeFormat.allCases
        let index = all.firstIndex(of: cam.format) ?? 0
        GeometryReader { geo in
            let length = vertical ? geo.size.height : geo.size.width
            let step = all.count > 1 ? max(length - 44, 1) / CGFloat(all.count - 1) : 0
            ZStack(alignment: vertical ? .top : .leading) {
                // the slot
                Capsule()
                    .fill(Color.black.opacity(0.75))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 1))
                    .frame(width: vertical ? 10 : nil, height: vertical ? nil : 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                // the knob
                Knob()
                    .frame(width: vertical ? 34 : 44, height: vertical ? 44 : 30)
                    .offset(x: vertical ? 0 : step * CGFloat(index), y: vertical ? step * CGFloat(index) : 0)
                    .frame(maxWidth: vertical ? .infinity : nil, maxHeight: vertical ? nil : .infinity)
                    .animation(.spring(response: 0.22, dampingFraction: 0.8), value: index)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let pos = vertical ? g.location.y : g.location.x
                        select(Int(((pos - 22) / max(step, 1)).rounded()))
                    }
            )
        }
        .frame(width: vertical ? 44 : nil, height: vertical ? 220 : 34)
        .overlay(alignment: vertical ? .trailing : .top) {
            legends(all)
        }
        .padding(vertical ? .trailing : .top, vertical ? 60 : 22)
        .accessibilityElement()
        .accessibilityLabel("Format")
        .accessibilityValue(cam.format.legend)
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: select(index + 1)
            case .decrement: select(index - 1)
            @unknown default: break
            }
        }
    }

    @ViewBuilder private func legends(_ all: [TapeFormat]) -> some View {
        GeometryReader { geo in
            let length = vertical ? geo.size.height : geo.size.width
            let step = all.count > 1 ? max(length - 44, 1) / CGFloat(all.count - 1) : 0
            ForEach(Array(all.enumerated()), id: \.offset) { i, f in
                Text(f.legend)
                    .font(.system(size: 10, weight: .bold, design: .default).width(.condensed))
                    .foregroundStyle(.white.opacity(f == cam.format ? 0.92 : 0.55))
                    .fixedSize()
                    .position(x: vertical ? geo.size.width + 32 : 22 + step * CGFloat(i),
                              y: vertical ? 22 + step * CGFloat(i) : -14)
                    .onTapGesture { select(i) }
            }
        }
    }

    private func select(_ i: Int) {
        let all = TapeFormat.allCases
        let k = max(0, min(all.count - 1, i))
        guard all[k] != cam.format else { return }
        cam.format = all[k]
        if settings.haptics { UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 0.9) }
    }
}

/// The selector's knurled slider cap.
private struct Knob: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(LinearGradient(colors: [Color(white: 0.62), Color(white: 0.30)], startPoint: .top, endPoint: .bottom))
            .overlay(
                HStack(spacing: 3) {
                    ForEach(0..<5, id: \.self) { _ in
                        Rectangle().fill(Color.black.opacity(0.35)).frame(width: 1.5)
                    }
                }
                .padding(.vertical, 6)
            )
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.6), radius: 3, y: 2)
    }
}

/// A soft rubber key with its legend printed beside it; `lit` adds a tiny status LED.
struct RubberKey: View {
    let legend: String
    let lit: Bool?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                HStack(spacing: 5) {
                    if let lit {
                        Circle()
                            .fill(lit ? Color(red: 0.4, green: 1, blue: 0.45) : Color(white: 0.18))
                            .frame(width: 5, height: 5)
                            .shadow(color: lit ? .green.opacity(0.9) : .clear, radius: 3)
                    }
                    Text(legend)
                        .font(.system(size: 10, weight: .bold).width(.condensed))
                        .foregroundStyle(.white.opacity(0.7))
                }
                KeyCap()
            }
        }
        .buttonStyle(KeyPress())
        .accessibilityLabel(legend.capitalized)
        .accessibilityValue(lit == true ? "On" : "")
    }
}

private struct KeyCap: View {
    var body: some View {
        Capsule()
            .fill(LinearGradient(colors: [Color(white: 0.30), Color(white: 0.14)], startPoint: .top, endPoint: .bottom))
            .grain(0.18)
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.25), .black.opacity(0.5)],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .clipShape(Capsule())
            .frame(width: 54, height: 24)
            .shadow(color: .black.opacity(0.7), radius: 2, y: 2)
    }
}

private struct KeyPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .brightness(configuration.isPressed ? -0.06 : 0)
            .offset(y: configuration.isPressed ? 1.5 : 0)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}
