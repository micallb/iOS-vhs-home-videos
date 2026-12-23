import SwiftUI
import UIKit

/// The camcorder at your eye: the picture fills the phone, START/STOP and the zoom under
/// your thumb, the machine's other keys beside them. Tap the picture to see the camcorder;
/// hold it to keep focus and exposure there; pinch it to zoom.
struct FullFinder: View {
    @Environment(Camcorder.self) var cam
    @Environment(TapeLibrary.self) var library
    let close: () -> Void
    let showMenu: () -> Void
    @State private var confirmDelete = false
    @State private var showBag = false
    @State private var watching: PlayRequest?
    @State private var building: EditTape?

    /// The keys that have their own place.
    private static let main: Set<Control> = [.record, .zoomIn, .zoomOut, .menu, .eject]

    /// The machine's own keys, and the two every phone needs.
    private var extras: [Control] {
        if cam.passing { return [.selfie] }
        var list = cam.machine.controls.filter { !Self.main.contains($0) }
        if !list.contains(.selfie) { list.append(.selfie) }
        if cam.hasLight { list.append(.light) }
        return list
    }

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            ZStack {
                Color.black.ignoresSafeArea()
                if landscape { wide(geo.size) } else { tall(geo.size) }
            }
        }
        .deleteSceneDialog(isPresented: $confirmDelete)
        .sheet(isPresented: $showBag) { CameraBag() }
        .fullScreenCover(item: $watching) { PlaybackView(request: $0) }
        .fullScreenCover(item: $building) { TapeEditor(tapeID: $0.id) }
    }

    private func tall(_ size: CGSize) -> some View {
        let span: CGFloat = 168
        let h = max(size.height - span - 48, 1), w = min(size.width - 12, h * 4 / 3)
        // The narrowest phones (320 points) need the row of keys closer together.
        let snug = size.width < 370
        let side: CGFloat = snug ? 46 : 54
        return VStack(spacing: 0) {
            HStack {
                if cam.passing { doneKey } else { bagKey }
                Spacer()
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            ZStack(alignment: .bottom) {
                picture(w: w, h: w * 3 / 4).frame(maxWidth: .infinity, maxHeight: .infinity)
                slip.padding(.horizontal, 12).padding(.bottom, 10)
            }
            VStack(spacing: 6) {
                HStack(spacing: 8) { extraKeys }.frame(height: 48)
                HStack(spacing: 0) {
                    if cam.passing { Color.clear.frame(width: 58, height: 58) } else { RollThumb() }
                    Spacer(minLength: 4)
                    key(.zoomOut, side)
                    recordKey.padding(.horizontal, snug ? 5 : 12)
                    key(.zoomIn, side)
                    Spacer(minLength: 4)
                    if cam.passing { Color.clear.frame(width: 58, height: 58) } else { key(.menu, snug ? 50 : 58) }
                }
                .padding(.horizontal, snug ? 8 : 16)
                .frame(height: 92)
            }
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity)
            .frame(height: span)
            .background(alignment: .top) { deck.ignoresSafeArea(edges: .bottom) }
        }
    }

    private func wide(_ size: CGSize) -> some View {
        let span: CGFloat = 168
        let w = max(min(size.width - span - 12, (size.height - 8) * 4 / 3), 1)
        return HStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                picture(w: w, h: w * 3 / 4).frame(maxWidth: .infinity, maxHeight: .infinity)
                slip.frame(maxWidth: 400).padding(.bottom, 12)
            }
            HStack(spacing: 4) {
                VStack(spacing: 6) {
                    if cam.passing { doneKey } else { bagKey }
                    extraKeys
                }
                .frame(width: 62)
                VStack(spacing: 8) {
                    if !cam.passing { menuKey }
                    Spacer(minLength: 0)
                    zoomKey(.zoomIn)
                    recordKey
                    zoomKey(.zoomOut)
                    Spacer(minLength: 0)
                    if !cam.passing { RollThumb() }
                }
                .padding(.vertical, 8)
                .frame(width: 88)
            }
            .frame(width: span)
            .frame(maxHeight: .infinity)
            .background { deck.ignoresSafeArea() }
        }
    }

    /// The moulding the keys are set in.
    private var deck: some View {
        MouldedPlastic()
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.12)).frame(height: 1) }
    }

    // MARK: The picture

    private func picture(w: CGFloat, h: CGFloat) -> some View {
        let eyepiece = cam.machine.screen != .lcd
        return ZStack {
            ViewfinderScreen(renderer: cam.renderer)
            PicturePad(tap: close,
                       hold: { p in
                           cam.toggleFocus(at: p)
                           UIImpactFeedbackGenerator(style: .light).impactOccurred()
                       },
                       zoom: { cam.zoom }, setZoom: cam.setZoom)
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
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Viewfinder")
        .accessibilityAction(named: "Show the camcorder", close)
        .accessibilityAction(named: cam.focusHeld ? "Automatic focus" : "Hold focus and exposure") {
            cam.toggleFocus(at: CGPoint(x: 0.5, y: 0.5))
        }
    }

    /// The take that just went in, on a slip of paper: look at it, put it on the tape, or
    /// just keep filming, and it goes.
    @ViewBuilder private var slip: some View {
        if let c = cam.justShot, !cam.recording, !cam.passing {
            JustShot(clip: c,
                     watch: {
                         cam.dismissJustShot()
                         watching = PlayRequest(tape: Tape(format: c.format ?? .vhsc, minutes: 60, clips: [c]), television: false)
                     },
                     newTape: {
                         cam.dismissJustShot()
                         building = EditTape(id: library.newDraft(with: [c.id], format: c.format ?? cam.format).id)
                     })
                .id(c.id)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    // MARK: Keys

    private func key(_ c: Control, _ w: CGFloat) -> some View {
        ControlKey(control: c, showMenu: showMenu, askDelete: { confirmDelete = true }) { down in
            DrawnKey(control: c, down: down, light: false)
                .overlay(alignment: .topTrailing) {
                    if let on = cam.lit(c) {
                        Circle()
                            .fill(on ? Palette.amber : Color(white: 0.25))
                            .frame(width: 6, height: 6)
                            .shadow(color: on ? Palette.amber : .clear, radius: 3)
                            .padding(5)
                    }
                }
        }
        .frame(width: w, height: 44)
    }

    @ViewBuilder private var extraKeys: some View {
        ForEach(extras, id: \.self) { key($0, 54) }
    }

    private var recordKey: some View {
        ControlKey(control: .record, showMenu: showMenu, askDelete: {}) { down in
            ZStack {
                Circle().fill(Color(white: 0.10)).shadow(color: .black.opacity(0.7), radius: 3, y: 2)
                Circle().strokeBorder(LinearGradient(colors: [.white, Color(white: 0.55)], startPoint: .top, endPoint: .bottom), lineWidth: 3)
                RoundedRectangle(cornerRadius: cam.recording ? 6 : 28, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.93, green: 0.24, blue: 0.20), Color(red: 0.72, green: 0.10, blue: 0.09)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: cam.recording ? 28 : 56, height: cam.recording ? 28 : 56)
                    .scaleEffect(down ? 0.92 : 1)
            }
            .opacity(cam.finishing ? 0.5 : 1)
            .animation(.easeOut(duration: 0.18), value: cam.recording)
        }
        .frame(width: 74, height: 74)
    }

    private func zoomKey(_ c: Control) -> some View { key(c, 54) }
    private var menuKey: some View { key(.menu, 58) }

    private var bagKey: some View {
        Button { showBag = true } label: {
            VStack(spacing: 1) {
                Text(cam.machine.name.uppercased())
                    .font(.system(size: 11, weight: .heavy).width(.condensed))
                Text("\(cam.format.legend) \u{25BE}")
                    .font(.system(size: 9, weight: .bold).width(.condensed))
                    .foregroundStyle(Palette.amber)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(Palette.white)
            .padding(.horizontal, 6)
            .frame(minWidth: 54, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(KeyPress())
        .disabled(cam.recording || cam.finishing)
        .opacity(cam.recording ? 0.45 : 1)
        .accessibilityLabel("Camera: \(cam.machine.name), \(cam.format.legend)")
        .accessibilityHint("Choose another camera")
    }

    private var doneKey: some View {
        Button("DONE") { cam.passing = false }
            .buttonStyle(PlateButton())
            .accessibilityLabel("Done passing the camera")
    }
}

/// Opens the camera bag from the name on a machine.
struct BagButton<Content: View>: View {
    @Environment(Camcorder.self) private var cam
    @ViewBuilder let content: Content
    @State private var open = false

    var body: some View {
        Button { open = true } label: { content.frame(minHeight: 44).contentShape(Rectangle()) }
            .buttonStyle(KeyPress())
            .disabled(cam.recording || cam.finishing)
            .accessibilityHint("Choose another camera")
            .sheet(isPresented: $open) { CameraBag() }
    }
}

/// The slip of paper after a take.
private struct JustShot: View {
    @Environment(Camcorder.self) private var cam
    @Environment(TapeLibrary.self) private var library
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    let clip: Clip
    let watch: () -> Void
    let newTape: () -> Void
    @State private var added: String?

    var body: some View {
        HStack(spacing: 10) {
            Button(action: watch) {
                HStack(spacing: 10) {
                    ClipThumbnail(clip: clip)
                        .frame(width: 60, height: 45)
                        .overlay(Image(systemName: "play.fill").foregroundStyle(.white).shadow(radius: 3))
                    VStack(alignment: .leading, spacing: 0) {
                        Handwriting(text: added ?? "Saved", size: 15)
                        Handwriting(text: clip.duration.counterText, size: 13, color: Palette.pencil)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Video saved, \(clip.duration.counterText). Watch it.")
            .accessibilityAddTraits(.isButton)
            Spacer(minLength: 0)
            if added == nil {
                Button {
                    if let d = library.lastDraft {
                        library.append([clip.id], to: d.id)
                        added = "On " + (d.label.isEmpty ? "the tape" : d.label)
                    } else {
                        newTape()
                    }
                } label: {
                    Text(library.lastDraft.map { $0.label.isEmpty ? "Add to tape" : "Add to \($0.label)" } ?? "New tape")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 130, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button { cam.dismissJustShot() } label: {
                Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(Palette.pencil)
                    .frame(width: 40, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.leading, 8)
        .padding(.vertical, 6)
        .background(Paper())
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .shadow(color: .black.opacity(0.6), radius: 8, y: 4)
        .task {
            // It leaves by itself, unless it's being read out.
            guard !voiceOver else { return }
            try? await Task.sleep(nanoseconds: 9_000_000_000)
            if !Task.isCancelled, cam.justShot?.id == clip.id { cam.dismissJustShot() }
        }
    }
}

/// Touches on the picture itself: a tap, a hold with where it was, and a pinch.
private struct PicturePad: UIViewRepresentable {
    let tap: () -> Void
    let hold: (CGPoint) -> Void
    let zoom: () -> Double
    let setZoom: (Double) -> Void

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .clear
        v.isAccessibilityElement = false
        let c = context.coordinator
        v.addGestureRecognizer(UITapGestureRecognizer(target: c, action: #selector(Coordinator.tapped)))
        let h = UILongPressGestureRecognizer(target: c, action: #selector(Coordinator.held(_:)))
        h.minimumPressDuration = 0.4
        v.addGestureRecognizer(h)
        v.addGestureRecognizer(UIPinchGestureRecognizer(target: c, action: #selector(Coordinator.pinched(_:))))
        return v
    }

    func updateUIView(_ v: UIView, context: Context) { context.coordinator.pad = self }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject {
        var pad: PicturePad
        private var from = 1.0
        init(_ pad: PicturePad) { self.pad = pad }

        @objc func tapped() { pad.tap() }

        @objc func held(_ g: UILongPressGestureRecognizer) {
            guard g.state == .began, let v = g.view, v.bounds.width > 1, v.bounds.height > 1 else { return }
            let p = g.location(in: v)
            pad.hold(CGPoint(x: p.x / v.bounds.width, y: p.y / v.bounds.height))
        }

        @objc func pinched(_ g: UIPinchGestureRecognizer) {
            if g.state == .began { from = pad.zoom() }
            if g.state == .changed { pad.setZoom(from * Double(g.scale)) }
        }
    }
}

/// The newest video, small, in the corner: tap it for everything you've shot, and your tapes.
struct RollThumb: View {
    @Environment(Camcorder.self) var cam
    @Environment(TapeLibrary.self) var library

    var body: some View {
        let last = library.clips.last
        Button { cam.openShelf(.recents) } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(white: 0.12))
                if let last {
                    ClipThumbnail(clip: last)
                        .id(last.id)
                } else {
                    Image(systemName: "film.stack").foregroundStyle(.white.opacity(0.5))
                }
            }
            .frame(width: 58, height: 58)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.5), lineWidth: 1.5))
        }
        .buttonStyle(KeyPress())
        .disabled(cam.recording || cam.finishing)
        .accessibilityLabel("Videos and tapes")
    }
}
