import SwiftUI
import UIKit

/// Your tapes on wooden shelves, spines out, one shelf per format, with packs of
/// blanks at the end. Tap a spine to take the tape down.
struct ShelfView: View {
    @Environment(TapeLibrary.self) var library
    @Environment(Camcorder.self) var cam
    @Environment(AppSettings.self) var settings
    /// Called after a tape has gone into the camcorder (the cover screen closes the shelf).
    var onInserted: () -> Void = {}
    @State private var selected: UUID?
    @State private var playing: PlayRequest?

    private var rows: [TapeFormat] {
        var r: [TapeFormat] = [.vhsc, .hi8, .minidv]
        if library.tapes.contains(where: { $0.format == .pocket }) { r.append(.pocket) }
        return r
    }

    var body: some View {
        ZStack {
            ShelfBack()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(rows) { f in
                        ShelfRow(format: f, selected: selected, pick: pick, unwrap: unwrap)
                    }
                }
                .padding(.vertical, 12)
            }
            if let id = selected, let tape = library.tape(id) {
                Color.black.opacity(0.55)
                    .ignoresSafeArea()
                    .onTapGesture { close() }
                    .transition(.opacity)
                TapeDetail(tape: tape, close: close, inserted: {
                    close()
                    onInserted()
                }, play: { clip in playing = PlayRequest(tape: tape, clip: clip) }, canPlay: !cam.recording && !cam.finishing)
                .padding(18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .id(id)
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: selected)
        .fullScreenCover(item: $playing) { r in
            TVView(tape: r.tape, startClip: r.clip)
        }
    }

    private func pick(_ t: Tape) {
        if settings.haptics { UISelectionFeedbackGenerator().selectionChanged() }
        selected = t.id
    }

    private func close() { selected = nil }

    /// Takes a new blank out of its pack. Straight into the camcorder if it's empty
    /// and takes this format; otherwise onto the shelf, in your hand.
    private func unwrap(_ f: TapeFormat, _ minutes: Int) {
        if settings.haptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        let t = library.newTape(format: f, minutes: minutes)
        if library.loadedID == nil, !cam.recording, f == cam.format {
            cam.insert(t)
            onInserted()
        } else {
            selected = t.id
        }
    }
}

/// A tape to put on, optionally cued to one scene.
struct PlayRequest: Identifiable {
    let id = UUID()
    let tape: Tape
    let clip: UUID?
}

/// One plank: blank packs first, then the tapes, newest nearest.
private struct ShelfRow: View {
    @Environment(TapeLibrary.self) var library
    let format: TapeFormat
    let selected: UUID?
    let pick: (Tape) -> Void
    let unwrap: (TapeFormat, Int) -> Void

    var body: some View {
        let tapes = library.tapes.filter { $0.format == format }
        let h = CassetteSpine.size(format).height
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 3) {
                    if format != .pocket {
                        ForEach(Tape.lengths, id: \.self) { m in
                            BlankPack(format: format, minutes: m)
                                .onTapGesture { unwrap(format, m) }
                        }
                        .padding(.trailing, 8)
                    }
                    ForEach(tapes) { t in
                        CassetteSpine(tape: t)
                            .offset(y: selected == t.id ? -14 : 0)
                            .opacity(library.loadedID == t.id ? 0.25 : 1)
                            .onTapGesture { pick(t) }
                            .accessibilityElement()
                            .accessibilityLabel(t.label.isEmpty ? "Unlabelled \(t.format.legend) tape" : t.label)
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
        Group {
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

/// The tape taken down from the shelf: its face with the label you can write on, the
/// index card of what's on it, and what you can do with it.
struct TapeDetail: View {
    @Environment(TapeLibrary.self) var library
    @Environment(Camcorder.self) var cam
    @Environment(AppSettings.self) var settings
    let tape: Tape
    let close: () -> Void
    let inserted: () -> Void
    let play: (UUID?) -> Void
    var canPlay = false
    @State private var label = ""
    @State private var confirmErase = false
    @State private var saving = false
    @State private var saved = false
    @State private var problem: String?
    @State private var scene: Clip?

    var body: some View {
        let inCamcorder = library.loadedID == tape.id
        VStack(spacing: 16) {
            CassetteFace(tape: tape, label: $label)
                .frame(maxWidth: tape.format == .minidv || tape.format == .pocket ? 260 : 380)
            IndexCard(tape: tape) { clip in scene = clip }
                .frame(maxWidth: 380, maxHeight: 200)
            HStack(spacing: 14) {
                RubberButton(legend: inCamcorder ? "EJECT" : "INSERT", lit: inCamcorder) {
                    click()
                    if inCamcorder {
                        cam.ejectOrLoad()
                    } else {
                        cam.insert(tape)
                        inserted()
                    }
                }
                .disabled(cam.recording || cam.finishing)
                if !tape.clips.isEmpty, canPlay {
                    RubberButton(legend: "PLAY", lit: nil) {
                        click()
                        play(nil)
                    }
                }
                if !tape.clips.isEmpty {
                    RubberButton(legend: "SAVE", lit: saving || saved) {
                        click()
                        save(nil)
                    }
                    .disabled(saving)
                }
                RubberButton(legend: "ERASE", lit: nil) {
                    click()
                    confirmErase = true
                }
                .disabled(inCamcorder && (cam.recording || cam.finishing))
            }
        }
        .onAppear { label = tape.label }
        .onChange(of: label) { _, v in
            guard var t = library.tape(tape.id) else { return }
            t.label = String(v.prefix(60))
            library.update(t)
        }
        .confirmationDialog(sceneTitle, isPresented: Binding(get: { scene != nil }, set: { if !$0 { scene = nil } }),
                            titleVisibility: .visible, presenting: scene) { clip in
            if canPlay {
                Button("Play from this scene") { play(clip.id) }
            }
            Button("Save this scene to Photos") { save(clip.id) }
        }
        .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .confirmationDialog("Erase this tape?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Erase tape", role: .destructive) {
                library.delete(tape.id)
                close()
            }
        } message: {
            Text("Everything recorded on it is gone for good.")
        }
    }

    private var sceneTitle: String {
        guard let scene, let i = tape.clips.firstIndex(where: { $0.id == scene.id }) else { return "Scene" }
        return "Scene \(i + 1)"
    }

    private func save(_ clip: UUID?) {
        guard !saving else { return }
        saving = true
        saved = false
        let t = tape
        Task {
            let outcome = await PhotosExport.save(tape: t, clip: clip, library: library)
            saving = false
            switch outcome {
            case .saved:
                saved = true
                if settings.haptics { UINotificationFeedbackGenerator().notificationOccurred(.success) }
            case .denied:
                problem = "Homegrain isn't allowed to add to your photo library. You can allow it in Settings › Privacy › Photos."
            case .failed:
                problem = "That couldn't be saved to Photos. Try again."
            }
        }
    }

    private func click() {
        if settings.haptics { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.8) }
    }
}

/// The case's index card: when each scene was shot and how long it runs, written in by hand.
struct IndexCard: View {
    let tape: Tape
    var pick: (Clip) -> Void = { _ in }

    var body: some View {
        let f = DateFormatter()
        f.dateFormat = "MMM d  h:mm a"
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 3).fill(Color(red: 0.97, green: 0.96, blue: 0.93))
                .grain(0.08, blend: .multiply)
            Rectangle().fill(Color(red: 0.62, green: 0.1, blue: 0.1).opacity(0.7)).frame(height: 2)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    if tape.clips.isEmpty {
                        Handwriting(text: "blank", size: 15, color: Color(white: 0.35))
                    }
                    ForEach(Array(tape.clips.enumerated()), id: \.element.id) { i, clip in
                        HStack {
                            Handwriting(text: "\(i + 1).  \(f.string(from: clip.recordedAt))", size: 14)
                            Spacer()
                            Handwriting(text: clip.duration.counterText, size: 14)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { pick(clip) }
                        .accessibilityAddTraits(.isButton)
                        Rectangle().fill(Color(red: 0.4, green: 0.5, blue: 0.7).opacity(0.22)).frame(height: 0.6)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
    }
}
