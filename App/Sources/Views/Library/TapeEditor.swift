import SwiftUI
import UIKit

/// A tape being put together: it plays at the top the whole time, every clip with its look
/// and sound, and its scenes are listed underneath to reorder (hold and drag), take off
/// (swipe), trim and add to. Every change is saved as it's made, so it can be left and
/// picked up again; Put on Shelf finishes it.
struct TapeEditor: View {
    @Environment(\.dismiss) var dismiss
    @Environment(TapeLibrary.self) var library
    @Environment(Camcorder.self) var cam
    @Environment(AppSettings.self) var settings
    let tapeID: UUID
    @State private var player = LookPlayer()
    @State private var label = ""
    @State private var adding = false
    @State private var trimming: UUID?
    @State private var askSplit = false
    @State private var started = false
    /// The tape as it was before each change, for UNDO.
    @State private var before: [Tape] = []

    private var tape: Tape? { library.tape(tapeID) }

    var body: some View {
        NavigationStack {
            PlayerOver(player: player) {
                if let tape { list(tape) } else { Spacer() }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(tape?.isDraft == false ? "Edit Tape" : "New Tape")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { close() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }
                        .disabled(before.isEmpty)
                        .accessibilityLabel("Undo")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tape?.isDraft == false ? "Done" : "Put on Shelf") { finish() }
                        .fontWeight(.semibold)
                        .disabled(tape?.clips.isEmpty ?? true)
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $adding) {
            AddScenes(taken: Set(tape?.clips.map(\.sourceID) ?? [])) { ids in add(ids) }
        }
        .confirmationDialog(splitTitle, isPresented: $askSplit, titleVisibility: .visible) {
            Button("Put on \(tape?.cassettesNeeded ?? 2) Tapes") { putOnShelf() }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("It's longer than the longest \(tape?.format.legend ?? "") cassette, so it goes onto more than one, in order.")
        }
        .task {
            guard !started, let tape else { return }
            started = true
            label = tape.label
            // The camera rests while the tape plays, as it does for the TV.
            cam.beginRest()
            player.loops = false
            if tape.clips.isEmpty {
                adding = true
            } else {
                await player.load(tape, library: library, autoplay: false)
            }
        }
        .onDisappear {
            player.stop()
            if started { cam.endRest() }
            started = false
        }
    }

    @ViewBuilder private func list(_ tape: Tape) -> some View {
        let current = player.segments.last(where: { $0.start <= player.position + 0.001 })?.clip.id
        List {
            Section {
                TextField("Label", text: $label)
                    .font(.title3.weight(.semibold))
                    .submitLabel(.done)
                    .onChange(of: label) { _, v in
                        change { $0.label = String(v.prefix(60)) }
                    }
                Picker("Tape", selection: Binding(get: { tape.format }, set: { f in
                    change {
                        $0.format = f
                        $0.shell = Int.random(in: 0..<(f == .pocket ? 1 : 4))
                    }
                })) {
                    ForEach(TapeFormat.allCases) { f in Text(f.legend).tag(f) }
                }
                .pickerStyle(.segmented)
                LabeledContent(tape.running.counterText, value: fits(tape))
                    .font(.callout.monospacedDigit())
            }
            Section {
                ForEach(Array(tape.clips.enumerated()), id: \.element.id) { i, clip in
                    SceneRow(number: i + 1, clip: clip, playing: clip.id == current,
                             trimming: trimming == clip.id,
                             jump: { jump(to: clip.id) },
                             toggleTrim: {
                                 withAnimation(.easeInOut(duration: 0.2)) { trimming = trimming == clip.id ? nil : clip.id }
                             },
                             trimmed: { from, to in trim(clip.id, from: from, to: to) },
                             splitAt: splitPoint(clip),
                             split: { split(clip) })
                        .accessibilityAction(named: "Move earlier") { shift(clip.id, by: -1) }
                        .accessibilityAction(named: "Move later") { shift(clip.id, by: 1) }
                        .contextMenu {
                            Button { shift(clip.id, to: 0) } label: { Label("Move to the Start", systemImage: "arrow.up.to.line") }
                            Button { shift(clip.id, by: -1) } label: { Label("Move Earlier", systemImage: "arrow.up") }
                            Button { shift(clip.id, by: 1) } label: { Label("Move Later", systemImage: "arrow.down") }
                            Button { shift(clip.id, to: .max) } label: { Label("Move to the End", systemImage: "arrow.down.to.line") }
                            Button(role: .destructive) {
                                change(reload: true) { $0.clips.removeAll { $0.id == clip.id } }
                            } label: { Label("Remove from This Tape", systemImage: "minus.circle") }
                        }
                }
                .onMove { from, to in
                    change(reload: true) { $0.clips.move(fromOffsets: from, toOffset: to) }
                }
                .onDelete { rows in
                    change(reload: true) { $0.clips.remove(atOffsets: rows) }
                }
                Button {
                    adding = true
                } label: {
                    Label("Add Videos", systemImage: "plus.circle.fill")
                }
            } header: {
                Text("Scenes")
            } footer: {
                Text("Hold and drag a scene to move it, swipe to take it off this tape. The videos themselves are never cut. Saved as you go.")
            }
        }
    }

    /// The cassette it goes on.
    private func fits(_ tape: Tape) -> String {
        let longest = tape.format.tapeLengths.last ?? 60
        let kind = tape.format == .pocket ? "memory card" : "\(tape.format.legend) tape"
        if tape.cassettesNeeded > 1 { return "\(tape.cassettesNeeded) × \(longest)-min \(kind)s" }
        return "fits a \(tape.fittedMinutes)-min \(kind)"
    }

    private var splitTitle: String {
        guard let tape else { return "" }
        return "This runs \(tape.running.counterText)"
    }

    /// Saves a change straight away; `reload` puts the new running order on the player.
    private func change(reload: Bool = false, _ edit: (inout Tape) -> Void) {
        guard var t = library.tape(tapeID) else { return }
        let old = t
        edit(&t)
        t.minutes = t.fittedMinutes
        guard t != old else { return }
        if t.clips != old.clips {
            before.append(old)
            if before.count > 40 { before.removeFirst() }
        }
        library.update(t)
        if reload { reloadPlayer(at: player.position) }
    }

    /// Puts the scenes back as they were before the last change (the label stays as written).
    private func undo() {
        guard let old = before.popLast(), var t = library.tape(tapeID) else { return }
        t.clips = old.clips.map { was in
            // A look or a mark changed since stays changed.
            guard let now = library.clips.first(where: { $0.id == was.sourceID }) else { return was }
            var c = was
            c.look = now.look
            c.moments = now.moments
            return c
        }
        t.minutes = t.fittedMinutes
        library.update(t)
        reloadPlayer(at: min(player.position, t.running))
    }

    private func shift(_ id: UUID, by n: Int) {
        guard let i = tape?.clips.firstIndex(where: { $0.id == id }) else { return }
        shift(id, to: i + n)
    }

    private func shift(_ id: UUID, to index: Int) {
        change(reload: true) { $0.move(id, to: index) }
    }

    /// Where the picture is in this scene's video, if a cut there leaves two real halves.
    private func splitPoint(_ clip: Clip) -> Double? {
        guard player.segment?.clip.id == clip.id, let s = player.videoSeconds,
              s - clip.inPoint >= Tape.shortest, clip.outPoint - s >= Tape.shortest else { return nil }
        return s
    }

    private func split(_ clip: Clip) {
        guard let s = splitPoint(clip) else { return }
        if settings.haptics { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
        trimming = nil
        change(reload: true) { _ = $0.split(clip.id, at: s) }
    }

    private func reloadPlayer(at t: Double, play: Bool? = nil) {
        guard let tape = library.tape(tapeID) else { return }
        let autoplay = play ?? player.playing
        Task { await player.load(tape, library: library, at: t, autoplay: autoplay) }
    }

    private func jump(to id: UUID) {
        if settings.haptics { UISelectionFeedbackGenerator().selectionChanged() }
        guard let seg = player.segments.first(where: { $0.clip.id == id }) else { return }
        player.seek(seg.start)
        player.play()
    }

    private func trim(_ id: UUID, from: Double, to: Double) {
        change {
            guard let i = $0.clips.firstIndex(where: { $0.id == id }) else { return }
            let whole = $0.clips[i].duration
            $0.clips[i].trimStart = from > 0.05 ? from : nil
            $0.clips[i].trimEnd = to < whole - 0.05 ? to : nil
        }
        // Watch the scene from its new start.
        guard let start = library.tape(tapeID)?.start(of: id) else { return }
        reloadPlayer(at: start, play: true)
    }

    private func add(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        let wasEmpty = tape?.clips.isEmpty ?? true
        let picked = library.clips.filter { ids.contains($0.id) }
        change(reload: true) { t in
            t.clips.append(contentsOf: picked.filter { c in !t.clips.contains { $0.sourceID == c.id } })
            if wasEmpty, let f = picked.first?.format { t.format = f }
        }
        if wasEmpty, label.isEmpty, let t = library.tape(tapeID) {
            // A starting label from when it was shot; write over it as you like.
            let f = DateFormatter()
            f.dateFormat = "MMM d yyyy"
            if let first = t.clips.first { label = f.string(from: first.recordedAt) }
        }
    }

    private func close() {
        // A tape with nothing left on it isn't kept (the videos stay in the camera).
        if let t = tape, t.clips.isEmpty { library.delete(t.id) }
        dismiss()
    }

    private func finish() {
        guard let t = tape, !t.clips.isEmpty else { return }
        if t.cassettesNeeded > 1 {
            askSplit = true
        } else {
            putOnShelf()
        }
    }

    private func putOnShelf() {
        if settings.haptics { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        library.finish(tapeID)
        dismiss()
    }
}

/// The player pinned over its settings, or, on a wide screen, beside them.
struct PlayerOver<Content: View>: View {
    let player: LookPlayer
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                LookPlayerView(player: player)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                    .frame(maxWidth: wide ? geo.size.width * 0.52 : 620, maxHeight: wide ? .infinity : geo.size.height * 0.5)
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// One scene in the running order: tap to watch it, the scissors to trim it.
private struct SceneRow: View {
    let number: Int
    let clip: Clip
    let playing: Bool
    let trimming: Bool
    let jump: () -> Void
    let toggleTrim: () -> Void
    let trimmed: (Double, Double) -> Void
    let splitAt: Double?
    let split: () -> Void
    @State private var from: Double = 0
    @State private var to: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button(action: jump) {
                    HStack(spacing: 12) {
                        ClipThumbnail(clip: clip)
                            .frame(width: 72, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .overlay(RoundedRectangle(cornerRadius: 4)
                                .strokeBorder(playing ? Palette.amber : .clear, lineWidth: 2))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(number). " + clip.recordedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            HStack(spacing: 4) {
                                Text(clip.length.counterText)
                                if !clip.visibleMoments.isEmpty {
                                    PenTick(color: Palette.amber).frame(width: 9, height: 10)
                                }
                                if clip.isTrimmed {
                                    Image(systemName: "scissors").imageScale(.small)
                                }
                                if let f = clip.currentLook.format, clip.original != nil {
                                    Text("· \(f.legend)")
                                } else if clip.original != nil {
                                    Text("· Original")
                                }
                            }
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Scene \(number), \(clip.length.counterText)")
                .accessibilityHint("Plays from this scene")
                Button(action: toggleTrim) {
                    Image(systemName: trimming ? "scissors.circle.fill" : "scissors")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(trimming ? "Done trimming" : "Trim")
            }
            if trimming {
                let whole = max(clip.duration.isFinite ? clip.duration : 0, 0.1)
                VStack(spacing: 6) {
                    trimSlider("Starts", value: $from, range: 0...whole) {
                        let a = min(from, max(0, to - 0.5))
                        from = a
                        trimmed(a, to)
                    }
                    trimSlider("Ends", value: $to, range: 0...whole) {
                        let b = max(to, min(whole, from + 0.5))
                        to = b
                        trimmed(from, b)
                    }
                    Button {
                        split()
                    } label: {
                        Label(splitAt.map { "Split at \(($0 - clip.inPoint).counterText)" } ?? "Split where it's paused", systemImage: "square.split.2x1")
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.bordered)
                    .disabled(splitAt == nil)
                    .accessibilityHint("Cuts the scene in two where the picture is now")
                }
                .onAppear {
                    from = clip.inPoint
                    to = clip.outPoint
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func trimSlider(_ name: String, value: Binding<Double>, range: ClosedRange<Double>,
                            released: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Text(name)
                .font(.caption)
                .frame(width: 44, alignment: .leading)
            Slider(value: value, in: range) { editing in
                if !editing { released() }
            }
            .accessibilityLabel("\(name) at")
            Text(value.wrappedValue.counterText)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}

/// Picks more videos to put on the tape. Ones already on it show, but can't be picked twice.
private struct AddScenes: View {
    @Environment(\.dismiss) var dismiss
    @Environment(TapeLibrary.self) var library
    let taken: Set<UUID>
    let add: (Set<UUID>) -> Void
    @State private var picked: Set<UUID> = []

    var body: some View {
        NavigationStack {
            ScrollView {
                if library.clips.isEmpty {
                    Text("Nothing filmed yet. Videos you shoot show up here.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.top, 80)
                        .padding(.horizontal, 30)
                } else {
                    ClipGrid(clips: library.clips, selection: $picked, choosing: true, taken: taken)
                        .padding(.bottom, 20)
                }
            }
                        .background(Palette.charcoal)
            .navigationTitle("Add Videos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(picked.isEmpty ? "Add" : "Add \(picked.count)") {
                        add(picked)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(picked.isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
