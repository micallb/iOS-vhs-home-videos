import SwiftUI
import UIKit

/// Tapes being put together, everything you've shot, and under it your finished tapes on
/// wooden shelves, spines out. Choose clips and MAKE TAPE starts a tape with them in the
/// tape editor; NEW TAPE starts an empty one. Tap a spine to take the tape down.
struct ShelfView: View {
    @Environment(TapeLibrary.self) var library
    @Environment(Camcorder.self) var cam
    @Environment(AppSettings.self) var settings
    @State private var selected: UUID?
    @State private var chosen: Set<UUID> = []
    @State private var playing: PlayRequest?
    @State private var confirmDelete: Set<UUID>?
    @State private var saving = false
    @State private var problem: String?
    @State private var editing: LookRequest?
    @State private var askSave = false
    @State private var building: EditTape?
    @State private var dropDraft: UUID?

    private var rows: [TapeFormat] {
        TapeFormat.allCases.filter { f in library.tapes.contains { $0.format == f && !$0.isDraft } }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ShelfBack()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    InProgress(open: { building = EditTape(id: $0) }, start: newTape,
                               delete: { dropDraft = $0 })
                    ClipRoll(selection: $chosen, play: { c in play([c]) }, save: { c, original in save([c], original: original) },
                             delete: { c in confirmDelete = [c.id] },
                             changeLook: { c in editing = LookRequest(clips: [c]) })
                        .padding(.bottom, 18)
                    if rows.isEmpty {
                        WoodPlank().frame(height: 16).padding(.top, 60)
                    }
                    ForEach(rows) { f in
                        ShelfRow(format: f, selected: selected, pick: pick)
                    }
                }
                .padding(.vertical, 12)
                .padding(.bottom, chosen.isEmpty ? 0 : 90)
            }
            .fullScreenCover(item: $building) { r in
                TapeEditor(tapeID: r.id)
            }
            if !chosen.isEmpty {
                actions
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if let id = selected, let tape = library.tape(id) {
                Color.black.opacity(0.55)
                    .ignoresSafeArea()
                    .onTapGesture { close() }
                    .transition(.opacity)
                TapeDetail(tape: tape, close: close,
                           play: { clip in playing = PlayRequest(tape: tape, clip: clip) },
                           edit: {
                               selected = nil
                               building = EditTape(id: tape.id)
                           },
                           canPlay: !cam.recording && !cam.finishing)
                .padding(18)
                .frame(maxHeight: .infinity)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .id(id)
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: selected)
        .animation(.spring(response: 0.3, dampingFraction: 0.9), value: chosen.isEmpty)
        .onChange(of: library.clips) { _, clips in
            // Clips deleted elsewhere (the trash key) drop out of the choice.
            let ids = Set(clips.map(\.id))
            if !chosen.isSubset(of: ids) { chosen.formIntersection(ids) }
        }
        .fullScreenCover(item: $playing) { r in
            TVView(tape: r.tape, startClip: r.clip)
        }
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let ids = confirmDelete {
                    library.deleteClips(ids)
                    chosen.subtract(ids)
                }
                confirmDelete = nil
            }
            Button("Cancel", role: .cancel) { confirmDelete = nil }
        } message: {
            Text("Tapes you've made keep their copy.")
        }
        .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .sheet(item: $editing) { r in
            LookEditor(clips: r.clips)
        }
        .confirmationDialog("Save to Photos", isPresented: $askSave, titleVisibility: .hidden) {
            let picked = library.clips.filter { chosen.contains($0.id) }
            Button("Save with the look") { save(picked, original: false) }
            if picked.contains(where: { $0.original != nil }) {
                Button("Save the originals") { save(picked.filter { $0.original != nil }, original: true) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Throw this tape away?", isPresented: Binding(get: { dropDraft != nil }, set: { if !$0 { dropDraft = nil } }),
                            titleVisibility: .visible) {
            Button("Throw Away", role: .destructive) {
                if let id = dropDraft { library.delete(id) }
                dropDraft = nil
            }
            Button("Keep", role: .cancel) { dropDraft = nil }
        } message: {
            Text("The videos stay in your camera.")
        }
    }

    private var deleteTitle: String {
        let n = confirmDelete?.count ?? 0
        return n == 1 ? "Delete this video?" : "Delete \(n) videos?"
    }

    /// What can be done with the chosen clips.
    private var actions: some View {
        HStack(spacing: 12) {
            RubberButton(legend: "MAKE TAPE", lit: nil) {
                click()
                let t = library.newDraft(with: chosen, format: cam.format)
                chosen = []
                building = EditTape(id: t.id)
            }
            RubberButton(legend: "PLAY", lit: nil) {
                click()
                play(library.clips.filter { chosen.contains($0.id) })
            }
            .disabled(cam.recording || cam.finishing)
            RubberButton(legend: "LOOK", lit: nil) {
                click()
                let picked = library.clips.filter { chosen.contains($0.id) && $0.original != nil }
                if picked.isEmpty {
                    problem = "These were shot before Homegrain kept originals, so their look can't be changed."
                } else {
                    editing = LookRequest(clips: picked)
                }
            }
            RubberButton(legend: "SAVE", lit: saving) {
                click()
                askSave = true
            }
            .disabled(saving)
            RubberButton(legend: "DELETE", lit: nil) {
                click()
                confirmDelete = chosen
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.black.opacity(0.8))
                .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
        )
        .padding(.bottom, 16)
    }

    /// Clips straight onto the TV, in the order they were shot.
    private func play(_ clips: [Clip]) {
        guard !clips.isEmpty, !cam.recording, !cam.finishing else { return }
        let f = clips.first?.format ?? cam.format
        let seconds = clips.reduce(0.0) { $0 + $1.length }
        let minutes = max(Int((seconds / 60).rounded(.up)), f.tapeLengths.last ?? 60)
        playing = PlayRequest(tape: Tape(format: f, minutes: minutes, clips: clips), clip: nil)
    }

    /// Each clip into the photo library, one after another: as it looks, or the original.
    private func save(_ clips: [Clip], original: Bool = false) {
        guard !saving, !clips.isEmpty else { return }
        saving = true
        let roll = Tape(format: cam.format, minutes: 60, clips: clips)
        Task {
            var outcome = PhotosExport.Outcome.saved
            for c in clips {
                let o = await PhotosExport.save(tape: roll, clip: c.id, library: library, original: original)
                if o != .saved { outcome = o; break }
            }
            saving = false
            switch outcome {
            case .saved:
                if settings.haptics { UINotificationFeedbackGenerator().notificationOccurred(.success) }
            case .denied:
                problem = "Homegrain isn't allowed to add to your photo library. You can allow it in Settings › Privacy › Photos."
            case .failed:
                problem = "That couldn't be saved to Photos. Try again."
            }
        }
    }

    /// An empty tape, straight into the editor to choose what goes on it.
    private func newTape() {
        click()
        let t = library.newDraft(with: [], format: cam.format)
        building = EditTape(id: t.id)
    }

    private func pick(_ t: Tape) {
        if settings.haptics { UISelectionFeedbackGenerator().selectionChanged() }
        selected = t.id
    }

    private func close() { selected = nil }

    private func click() {
        if settings.haptics { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.8) }
    }
}

/// A tape open in the tape editor.
struct EditTape: Identifiable {
    let id: UUID
}

/// Tapes still being put together, each with its first scene showing and its label written
/// under it. NEW TAPE starts another.
private struct InProgress: View {
    @Environment(TapeLibrary.self) var library
    let open: (UUID) -> Void
    let start: () -> Void
    let delete: (UUID) -> Void

    var body: some View {
        let drafts = library.tapes.filter(\.isDraft)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(drafts.isEmpty ? "TAPES" : "IN PROGRESS")
                    .font(.system(size: 13, weight: .heavy).width(.condensed))
                    .foregroundStyle(.white.opacity(0.8))
                Spacer()
                Button(action: start) {
                    Label("NEW TAPE", systemImage: "plus")
                        .font(.system(size: 11, weight: .heavy).width(.condensed))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color(red: 0.86, green: 0.1, blue: 0.08)))
                }
                .accessibilityLabel("New tape")
            }
            .padding(.horizontal, 16)
            if !drafts.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(drafts) { t in
                            DraftCard(tape: t)
                                .onTapGesture { open(t.id) }
                                .contextMenu {
                                    Button { open(t.id) } label: { Label("Open", systemImage: "film.stack") }
                                    Button(role: .destructive) { delete(t.id) } label: { Label("Throw Away", systemImage: "trash") }
                                }
                                .accessibilityElement()
                                .accessibilityLabel((t.label.isEmpty ? "Untitled tape" : t.label) + ", \(t.clips.count) scenes, in progress")
                                .accessibilityAddTraits(.isButton)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
        .padding(.top, 14)
    }
}

/// A tape in progress: the first scene, and a paper strip with its label and running time.
private struct DraftCard: View {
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

/// Clips whose look is being chosen.
struct LookRequest: Identifiable {
    let id = UUID()
    let clips: [Clip]
}

/// A tape to put on, optionally cued to one scene.
struct PlayRequest: Identifiable {
    let id = UUID()
    let tape: Tape
    let clip: UUID?
}

/// One plank of tapes, newest nearest.
private struct ShelfRow: View {
    @Environment(TapeLibrary.self) var library
    let format: TapeFormat
    let selected: UUID?
    let pick: (Tape) -> Void

    var body: some View {
        let tapes = library.tapes.filter { $0.format == format && !$0.isDraft }
        let h = CassetteSpine.size(format).height
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(tapes) { t in
                        CassetteSpine(tape: t)
                            .offset(y: selected == t.id ? -14 : 0)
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
    let play: (UUID?) -> Void
    var edit: () -> Void = {}
    var canPlay = false
    @State private var label = ""
    @State private var confirmErase = false
    @State private var saving = false
    @State private var saved = false
    @State private var problem: String?
    @State private var scene: Clip?

    var body: some View {
        VStack(spacing: 16) {
            CassetteFace(tape: tape, label: $label)
                .frame(maxWidth: tape.format == .minidv || tape.format == .pocket ? 260 : 380)
            IndexCard(tape: tape) { clip in scene = clip }
                .frame(maxWidth: 380, maxHeight: 200)
            HStack(spacing: 14) {
                if !tape.clips.isEmpty, canPlay {
                    RubberButton(legend: "PLAY", lit: nil) {
                        click()
                        play(nil)
                    }
                }
                RubberButton(legend: "EDIT", lit: nil) {
                    click()
                    edit()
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
            Text("Videos still in your camera stay there.")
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
                            Handwriting(text: clip.length.counterText, size: 14)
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
