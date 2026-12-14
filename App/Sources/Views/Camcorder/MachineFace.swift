import SwiftUI
import UIKit

// A photographed camcorder (see ASSETS.md, "Camcorders"): `face_<id>` is the machine seen
// from the operator's side with its screen and key strip cut out, `keys_<id>` is a strip
// of its real keys. scripts/import_skin.py measures both and writes the JSON read here.

/// Where the holes are in a face photo, as fractions of its size.
struct FaceLayout: Decodable {
    let size: [Double]
    let screen: [Double]
    let keys: [Double]?
    /// The moulding's colour around the key panel (0–255 RGB).
    let panel: [Int]?

    var panelColor: Color {
        guard let p = panel, p.count == 3 else { return Color(white: 0.08) }
        // a shade deeper than the surface around it: the panel is recessed
        return Color(red: Double(p[0]) / 255 * 0.72, green: Double(p[1]) / 255 * 0.72, blue: Double(p[2]) / 255 * 0.72)
    }

    var aspect: CGFloat {
        guard size.count == 2, size[0] > 0, size[1] > 0 else { return 2.0 / 3 }
        return CGFloat(size[0] / size[1])
    }
}

/// Where each key sits in a key-strip photo, as fractions of its size.
struct KeyStripLayout: Decodable {
    let size: [Double]
    let keys: [[Double]]
}

extension CGRect {
    /// A rect from four fractions, placed in `box`; nil if the numbers are no good.
    init?(fractions f: [Double]?, in box: CGRect) {
        guard let f, f.count == 4, f.allSatisfy({ $0.isFinite }), f[2] > 0, f[3] > 0 else { return nil }
        self.init(x: box.minX + CGFloat(f[0]) * box.width, y: box.minY + CGFloat(f[1]) * box.height,
                  width: CGFloat(f[2]) * box.width, height: CGFloat(f[3]) * box.height)
    }
}

/// The photographs for one machine, if they were supplied.
struct MachinePhotos {
    let face: UIImage
    let layout: FaceLayout
    /// The key strip, only when it has exactly the machine's keys.
    let strip: UIImage?
    let stripLayout: KeyStripLayout?

    /// Which object these are (a machine id, "tv" or "deck").
    let id: String

    static func load(_ m: Machine) -> MachinePhotos? { load(id: m.id, keys: m.controls.count) }

    /// `face_<id>` and, if it has exactly `keys` keys, `keys_<id>`.
    static func load(id: String, keys: Int) -> MachinePhotos? {
        guard let face = Skin.image("face_\(id)"),
              let layout = Skin.decode(FaceLayout.self, "face_\(id)"),
              layout.screen.count == 4 else { return nil }
        var strip: UIImage?, stripLayout: KeyStripLayout?
        if let img = Skin.image("keys_\(id)"), let l = Skin.decode(KeyStripLayout.self, "keys_\(id)"),
           l.keys.count == keys, l.keys.allSatisfy({ $0.count == 4 }) {
            strip = img
            stripLayout = l
        }
        return MachinePhotos(face: face, layout: layout, strip: strip, stripLayout: stripLayout, id: id)
    }

    /// Where each key of the strip lands once the strip is fitted into the face's key panel.
    func keyRects(in box: CGRect) -> [CGRect]? {
        guard let slot = CGRect(fractions: layout.keys, in: box), let l = stripLayout,
              l.size.count == 2, l.size[0] > 0, l.size[1] > 0 else { return nil }
        let sa = CGFloat(l.size[0] / l.size[1])
        let sw = min(slot.width, slot.height * sa), sh = sw / max(sa, 0.01)
        let strip = CGRect(x: slot.midX - sw / 2, y: slot.midY - sh / 2, width: sw, height: sh)
        let rects = l.keys.compactMap { CGRect(fractions: $0, in: strip) }
        return rects.count == l.keys.count ? rects : nil
    }

    /// Where the face sits when fitted into `size`.
    func box(in size: CGSize) -> CGRect {
        let a = layout.aspect
        let w = min(size.width, size.height * a), h = w / max(a, 0.01)
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    /// Whether every key comes out big enough to press at this size. A photo whose keys are
    /// drawn too small to hit is left for the drawn machine instead.
    func keysUsable(in size: CGSize, controls: Int) -> Bool {
        let b = box(in: size)
        guard b.width.isFinite, b.width > 1, let slot = CGRect(fractions: layout.keys, in: b) else { return false }
        let minKey: CGFloat = 16
        if let l = stripLayout, l.size.count == 2, l.size[0] > 0, l.size[1] > 0 {
            let sa = CGFloat(l.size[0] / l.size[1])
            let sw = min(slot.width, slot.height * sa), sh = sw / max(sa, 0.01)
            let strip = CGRect(x: 0, y: 0, width: sw, height: sh)
            for f in l.keys {
                guard let r = CGRect(fractions: f, in: strip), min(r.width, r.height) >= minKey else { return false }
            }
            return true
        }
        let n = CGFloat(max(controls, 1))
        return slot.height >= minKey && slot.width / n >= minKey
    }

    private static let crops = NSCache<NSString, UIImage>()

    /// One key cut out of the strip photo.
    func key(_ i: Int) -> UIImage? {
        guard let strip, let l = stripLayout, i >= 0, i < l.keys.count, let cg = strip.cgImage else { return nil }
        let name = "\(id).\(i)" as NSString
        if let img = Self.crops.object(forKey: name) { return img }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        guard let r = CGRect(fractions: l.keys[i], in: CGRect(x: 0, y: 0, width: w, height: h))?.integral,
              let piece = cg.cropping(to: r.intersection(CGRect(x: 0, y: 0, width: w, height: h))) else { return nil }
        let img = UIImage(cgImage: piece, scale: strip.scale, orientation: .up)
        Self.crops.setObject(img, forKey: name)
        return img
    }
}

/// The photographed machine: the live picture behind its screen, its own keys working.
/// Tap the screen (or eyecup) to bring it up close: it fills the view, with the
/// START/STOP and zoom keys under your thumb.
struct MachineFace: View {
    @Environment(Camcorder.self) var cam
    @Environment(MotionLight.self) var light
    let photos: MachinePhotos
    /// The machine these photos are of. Held here, never read from the camcorder: while a
    /// switch animates, this view is still drawn once after the camcorder has moved on.
    let machine: Machine
    let showMenu: () -> Void
    let askDelete: () -> Void
    /// The camcorder raised to your eye: the eyepiece fills the view.
    @State private var eyeUp = false

    private var hasEyepiece: Bool { machine.screen != .lcd }

    /// Whether the photo's key strip is the one for this machine (it always should be).
    private var stripMatches: Bool { photos.stripLayout.map { $0.keys.count == machine.controls.count } ?? true }

    var body: some View {
        GeometryReader { geo in
            let rest = photos.box(in: geo.size)
            let box = eyeUp ? raised(rest, in: geo.size) : rest
            ZStack(alignment: .topLeading) {
                if let screen = CGRect(fractions: photos.layout.screen, in: box) {
                    screenView(screen)
                }
                if !eyeUp, let slot = CGRect(fractions: photos.layout.keys, in: box) {
                    // the recess the keys sit in, seen through the panel's opening
                    Rectangle()
                        .fill(photos.layout.panelColor)
                        .overlay(LinearGradient(colors: [.black.opacity(0.45), .clear, .white.opacity(0.06)],
                                                startPoint: .top, endPoint: .bottom))
                        .frame(width: slot.width + 8, height: slot.height + 8)
                        .offset(x: slot.minX - 4, y: slot.minY - 4)
                        .allowsHitTesting(false)
                }
                Image(uiImage: photos.face)
                    .resizable()
                    .frame(width: box.width, height: box.height)
                    .overlay(
                        // The studio light shifts as the phone tilts; only on the body, not through its holes.
                        Rectangle()
                            .fill(LinearGradient(colors: [.white.opacity(0.06), .clear, .black.opacity(0.12)],
                                                 startPoint: UnitPoint(x: 0.2 + light.tilt.x * 0.3, y: 0),
                                                 endPoint: UnitPoint(x: 0.8, y: 1 + light.tilt.y * 0.3)))
                            .blendMode(.overlay)
                            .mask(Image(uiImage: photos.face).resizable())
                    )
                    .shadow(color: .black.opacity(0.6), radius: 18, y: 10)
                    .offset(x: box.minX, y: box.minY)
                    .allowsHitTesting(false)
                if eyeUp {
                    thumbKeys(in: geo.size)
                } else if stripMatches, let slot = CGRect(fractions: photos.layout.keys, in: box) {
                    keys(in: slot)
                }
                if cam.cameraAccess != .denied,
                   let screen = CGRect(fractions: photos.layout.screen, in: box) {
                    // Put your eye to the eyecup, or take it away.
                    Color.clear
                        .contentShape(Rectangle())
                        .frame(width: screen.width, height: screen.height)
                        .offset(x: screen.minX, y: screen.minY)
                        .onTapGesture { raise(!eyeUp) }
                        .accessibilityElement()
                        .accessibilityLabel("Viewfinder")
                        .accessibilityHint(hasEyepiece
                            ? (eyeUp ? "Lowers the camcorder from your eye" : "Raises the camcorder to your eye")
                            : (eyeUp ? "Moves the screen back" : "Brings the screen up close"))
                        .accessibilityAddTraits(.isButton)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipped()
        }
    }

    private func raise(_ up: Bool) {
        if UIAccessibility.isReduceMotionEnabled {
            eyeUp = up
        } else {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { eyeUp = up }
        }
    }

    /// The face scaled up around its eyepiece, so the eyepiece nearly fills the view's width
    /// and sits a little above the middle, clear of the thumb keys.
    private func raised(_ box: CGRect, in size: CGSize) -> CGRect {
        guard let r = CGRect(fractions: photos.layout.screen, in: box), r.width > 1, r.height > 1 else { return box }
        let k = max(1, min(size.width * 0.94 / r.width, size.height * 0.62 / r.height))
        guard k.isFinite else { return box }
        let target = CGPoint(x: size.width / 2, y: size.height * 0.42)
        return CGRect(x: target.x - (r.midX - box.minX) * k, y: target.y - (r.midY - box.minY) * k,
                      width: box.width * k, height: box.height * k)
    }

    /// With the camcorder at your eye, your thumb is on its START/STOP and zoom keys.
    @ViewBuilder private func thumbKeys(in size: CGSize) -> some View {
        let controls = machine.controls
        let wanted: [Control] = [.zoomOut, .zoomIn, .record]
        let h: CGFloat = 46
        HStack(spacing: 14) {
            ForEach(wanted, id: \.self) { c in
                if let i = controls.firstIndex(of: c) {
                    ControlKey(control: c, showMenu: showMenu, askDelete: askDelete) { down in
                        if stripMatches, let img = photos.key(i), img.size.height > 0 {
                            let w = h * img.size.width / img.size.height
                            Image(uiImage: img)
                                .resizable()
                                .frame(width: c == .record ? w * 1.25 : w, height: c == .record ? h * 1.25 : h)
                                .brightness(down ? -0.08 : 0)
                                .offset(y: down ? 1.5 : 0)
                                .shadow(color: .black.opacity(down ? 0.2 : 0.6), radius: down ? 1 : 4, y: down ? 0.5 : 3)
                        } else {
                            DrawnKey(control: c, down: down, light: machine.isLight)
                                .frame(width: c == .record ? 92 : 54, height: c == .record ? 56 : h)
                        }
                    }
                }
            }
        }
        .padding(.bottom, 18)
        .frame(width: size.width, height: size.height, alignment: .bottom)
        .transition(.opacity)
    }

    /// The live picture fills the hole (4:3, cropped to it), with the camcorder's display over it.
    private func screenView(_ r: CGRect) -> some View {
        let fillW = max(r.width, r.height * 4 / 3), fillH = fillW * 3 / 4
        return ZStack {
            ViewfinderScreen(renderer: cam.renderer)
                .frame(width: fillW, height: fillH)
            ViewfinderOSD(width: min(r.width, fillW))
                .frame(width: r.width, height: r.height)
        }
        .frame(width: r.width, height: r.height)
        .clipped()
        .offset(x: r.minX, y: r.minY)
    }

    @ViewBuilder private func keys(in slot: CGRect) -> some View {
        let controls = machine.controls
        if let l = photos.stripLayout, l.size.count == 2, l.size[0] > 0, l.size[1] > 0 {
            // The strip photo, fitted into the slot; each key is cut out and pressable.
            let sa = CGFloat(l.size[0] / l.size[1])
            let sw = min(slot.width, slot.height * sa), sh = sw / max(sa, 0.01)
            let strip = CGRect(x: slot.midX - sw / 2, y: slot.midY - sh / 2, width: sw, height: sh)
            ForEach(Array(controls.enumerated()), id: \.offset) { i, c in
                if i < l.keys.count, let r = CGRect(fractions: l.keys[i], in: strip), let img = photos.key(i) {
                    // Small keys still get a finger-sized place to press.
                    let tw = max(r.width, 30), th = max(r.height, 36)
                    ControlKey(control: c, showMenu: showMenu, askDelete: askDelete) { down in
                        Image(uiImage: img)
                            .resizable()
                            .frame(width: r.width, height: r.height)
                            .brightness(down ? -0.08 : 0)
                            .scaleEffect(down ? 0.97 : 1)
                            .offset(y: down ? 1.5 : 0)
                            .shadow(color: .black.opacity(down ? 0.2 : 0.5), radius: down ? 1 : 2.5, y: down ? 0.5 : 2)
                            .frame(width: tw, height: th)
                    }
                    .frame(width: tw, height: th)
                    .offset(x: r.midX - tw / 2, y: r.midY - th / 2)
                }
            }
        } else {
            // No strip photo yet: drawn keys sit in the slot.
            let n = CGFloat(max(controls.count, 1))
            let gap = slot.width * 0.02
            let kw = max((slot.width - gap * (n - 1)) / n, 1)
            ForEach(Array(controls.enumerated()), id: \.offset) { i, c in
                ControlKey(control: c, showMenu: showMenu, askDelete: askDelete) { down in
                    DrawnKey(control: c, down: down, light: machine.isLight)
                }
                .frame(width: kw, height: slot.height)
                .offset(x: slot.minX + CGFloat(i) * (kw + gap), y: slot.minY)
            }
        }
    }
}

/// A key drawn to stand in for a photographed one.
struct DrawnKey: View {
    let control: Control
    let down: Bool
    let light: Bool

    var body: some View {
        let red = control == .record
        let cap: [Color] = red ? [Color(red: 0.85, green: 0.12, blue: 0.10), Color(red: 0.45, green: 0.04, blue: 0.03)]
                               : light ? [Color(white: 0.92), Color(white: 0.72)] : [Color(white: 0.30), Color(white: 0.13)]
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(LinearGradient(colors: cap, startPoint: .top, endPoint: .bottom))
                .grain(0.15)
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.3), .black.opacity(0.5)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(control == .record ? "\u{25CF}" : control.legend)
                .font(.system(size: 9, weight: .heavy).width(.condensed))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(red ? .white.opacity(0.85) : light ? .black.opacity(0.6) : .white.opacity(0.75))
                .padding(.horizontal, 2)
        }
        .brightness(down ? -0.07 : 0)
        .offset(y: down ? 1.5 : 0)
        .shadow(color: .black.opacity(down ? 0.3 : 0.6), radius: down ? 1 : 2, y: down ? 0.5 : 2)
    }
}

/// One of the machine's controls: press it and the camcorder does what the real one did.
/// The zoom keys act while held; every other key acts when it is let go.
struct ControlKey<Content: View>: View {
    @Environment(Camcorder.self) var cam
    @Environment(AppSettings.self) var settings
    let control: Control
    let showMenu: () -> Void
    let askDelete: () -> Void
    @ViewBuilder let content: (Bool) -> Content
    @State private var down = false

    var body: some View {
        content(down)
            .animation(.easeOut(duration: 0.08), value: down)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !down else { return }
                        down = true
                        press()
                    }
                    .onEnded { g in
                        down = false
                        release(inside: abs(g.translation.width) < 60 && abs(g.translation.height) < 60)
                    }
            )
            .accessibilityElement()
            .accessibilityLabel(control.spoken)
            .accessibilityValue(state)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                press()
                if control == .zoomIn || control == .zoomOut {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { release(inside: true) }
                } else {
                    release(inside: true)
                }
            }
    }

    private var state: String {
        switch control {
        case .record: return cam.recording ? "Recording" : ""
        case .date: return cam.dateStamp ? "On" : "Off"
        case .night: return cam.night ? "On" : "Off"
        case .fade: return cam.fader == .armed ? "Armed" : ""
        case .selfie: return cam.position == .front ? "Facing you" : ""
        default: return ""
        }
    }

    private func haptic(_ s: UIImpactFeedbackGenerator.FeedbackStyle, _ k: CGFloat = 1) {
        if settings.haptics { UIImpactFeedbackGenerator(style: s).impactOccurred(intensity: k) }
    }

    private func press() {
        switch control {
        case .zoomIn:
            haptic(.soft, 0.6)
            cam.startZoom(1)
        case .zoomOut:
            haptic(.soft, 0.6)
            cam.startZoom(-1)
        case .record: haptic(.heavy)
        default: haptic(.rigid, 0.8)
        }
    }

    private func release(inside: Bool) {
        switch control {
        case .zoomIn, .zoomOut:
            cam.stopZoom()
            return
        default: break
        }
        guard inside else { return }
        switch control {
        case .record: cam.pressStartStop()
        case .date: cam.dateStamp.toggle()
        case .selfie: cam.flipCamera()
        case .eject: withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { cam.ejectOrLoad() }
        case .play: cam.pressPlay()
        case .menu: showMenu()
        case .night: cam.toggleNight()
        case .fade: cam.toggleFader()
        case .trash:
            if cam.lastScene != nil { askDelete() } else { cam.flash("NO VIDEOS") }
        case .zoomIn, .zoomOut: break
        }
    }
}

/// A key cut from a photographed key strip, placed where it sits on its photographed face.
/// It presses, and stays down while `latched`; small keys still get a finger-sized target.
struct PhotoKeyButton: View {
    let image: UIImage
    let rect: CGRect
    var latched = false
    let label: String
    let action: () -> Void

    var body: some View {
        let tw = max(rect.width, 30), th = max(rect.height, 36)
        Button(action: action) {
            Image(uiImage: image)
                .resizable()
                .frame(width: max(rect.width, 1), height: max(rect.height, 1))
                .brightness(latched ? -0.07 : 0)
                .offset(y: latched ? 1.5 : 0)
                .shadow(color: .black.opacity(latched ? 0.2 : 0.5), radius: latched ? 1 : 2.5, y: latched ? 0.5 : 2)
                .frame(width: tw, height: th)
                .contentShape(Rectangle())
                .animation(.easeOut(duration: 0.1), value: latched)
        }
        .buttonStyle(KeyPress())
        .frame(width: tw, height: th)
        .offset(x: rect.midX - tw / 2, y: rect.midY - th / 2)
        .accessibilityLabel(label)
        .accessibilityAddTraits(latched ? .isSelected : [])
    }
}

/// The recess behind a photographed key panel, in the moulding's own colour.
struct PanelRecess: View {
    let rect: CGRect
    let color: Color

    var body: some View {
        Rectangle()
            .fill(color)
            .overlay(LinearGradient(colors: [.black.opacity(0.45), .clear, .white.opacity(0.06)],
                                    startPoint: .top, endPoint: .bottom))
            .frame(width: rect.width + 8, height: rect.height + 8)
            .offset(x: rect.minX - 4, y: rect.minY - 4)
            .allowsHitTesting(false)
    }
}
