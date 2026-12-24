import SwiftUI
import UIKit

/// The cutting bench: the picture, the tape laid out as a strip under a fixed playhead, and
/// the few things you do to a scene. Every change is saved as it's made, so it can be left
/// and picked up again; Put on Shelf finishes it.
struct TapeEditor: View {
    @Environment(\.dismiss) var dismiss
    @Environment(TapeLibrary.self) var library
    @Environment(Camcorder.self) var cam
    @Environment(AppSettings.self) var settings
    let tapeID: UUID
    /// A scene to open on the trimmer straight away.
    var trimFirst: UUID?
    @State private var player = LookPlayer()
    @State private var label = ""
    @State private var adding = false
    @State private var trimming: Clip?
    @State private var from = 0.0
    @State private var to = 0.0
    @State private var looking: LookRequest?
    @State private var askSplit = false
    @State private var started = false
    /// The finished tape on its way to the shelf.
    @State private var shelving: Tape?
    /// The tape as it was before each change, for UNDO.
    @State private var before: [Tape] = []

    private var tape: Tape? { library.tape(tapeID) }
    private var current: Clip? {
        guard let tape else { return nil }
        return tape.clips.first { $0.id == player.segment?.clip.id } ?? tape.clips.first
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            VStack(spacing: 0) {
                bar
                if let tape {
                    if tape.clips.isEmpty { empty } else if wide { sideways(tape, geo.size) } else { upright(tape, geo.size) }
                } else {
                    Spacer()
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background { CuttingMat().ignoresSafeArea() }
        .overlay { if let shelving { putAway(shelving) } }
        .ignoresSafeArea(.keyboard)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $adding) {
            AddScenes(taken: Set(tape?.clips.map(\.sourceID) ?? [])) { ids in add(ids) }
        }
        .sheet(item: $looking, onDismiss: { reloadPlayer(at: player.position) }) { LookEditor(clips: $0.clips) }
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
            } else if let trimFirst, let c = tape.clips.first(where: { $0.id == trimFirst }) {
                openTrim(c)
            } else {
                await player.load(tape, library: library, autoplay: false)
            }
        }
        .onChange(of: label) { _, v in change { $0.label = String(v.prefix(60)) } }
        .onDisappear {
            player.stop()
            if started { cam.endRest() }
            started = false
        }
    }

    // MARK: The bench

    private var bar: some View {
        HStack(spacing: 10) {
            Button { trimming == nil ? close() : cancelTrim() } label: { Image(systemName: "xmark") }
                .buttonStyle(PlateButton())
                .accessibilityLabel(trimming == nil ? "Close" : "Cancel trimming")
            // The label is the tape's own: a strip of paper you write on.
            TextField("", text: $label, prompt: Text("Label").foregroundStyle(Palette.pencil.opacity(0.7)))
                .font(.custom((tape?.hand ?? .house).font, size: 18, relativeTo: .headline))
                .foregroundStyle((tape?.hand ?? .house).ink)
                .tint(Palette.ink)
                .multilineTextAlignment(.center)
                .submitLabel(.done)
                .padding(.horizontal, 16)
                .frame(maxWidth: 340, minHeight: 36)
                .background(Paper())
                .clipShape(HandCut())
                .shadow(color: .black.opacity(0.5), radius: 3, y: 2)
                .overlay {
                    // Held down at both ends.
                    HStack {
                        MaskingTape().frame(width: 34, height: 15).rotationEffect(.degrees(-52)).offset(x: -10)
                        Spacer()
                        MaskingTape().frame(width: 34, height: 15).rotationEffect(.degrees(-48)).offset(x: 10)
                    }
                }
                .padding(.horizontal, 6)
                .accessibilityLabel("Tape label")
                .frame(maxWidth: .infinity)
            Button { trimming == nil ? finish() : keepTrim() } label: {
                Text(trimming != nil ? "KEEP" : tape?.isDraft == false ? "DONE" : "SHELVE")
                    .font(.system(.footnote, weight: .heavy).width(.condensed)).tracking(0.5)
            }
            .buttonStyle(MetalKey(height: 38))
            .frame(minHeight: 44)
            .disabled(tape?.clips.isEmpty ?? true)
            .accessibilityLabel(trimming != nil ? "Keep this trim" : tape?.isDraft == false ? "Done" : "Put on shelf")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func upright(_ tape: Tape, _ size: CGSize) -> some View {
        VStack(spacing: 0) {
            picture.frame(maxHeight: max(size.height * 0.42, 120))
            ScrollView {
                VStack(spacing: 14) {
                    transport
                    if let clip = trimming {
                        trimmer(clip).padding(.horizontal, 14)
                    } else {
                        strip(tape)
                        sceneLine(tape)
                        tools.padding(.horizontal, 10)
                        cassette(tape).padding(.horizontal, 16).padding(.top, 6)
                    }
                }
                .padding(.vertical, 10)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollClipDisabled()
        }
    }

    private func sideways(_ tape: Tape, _ size: CGSize) -> some View {
        // A phone on its side has room for the controls or the scene's date, not both.
        let low = size.height < 480
        return VStack(spacing: 6) {
            HStack(spacing: 16) {
                picture.frame(maxWidth: size.width * 0.58).layoutPriority(1)
                ScrollView {
                    VStack(spacing: low ? 2 : 10) {
                        transport
                        if trimming == nil {
                            if !low { sceneLine(tape) }
                            tools
                            cassette(tape).padding(.top, 2)
                        }
                    }
                    .frame(maxWidth: 420)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .padding(.horizontal, 16)
            .frame(maxHeight: .infinity)
            if let clip = trimming {
                trimmer(clip).padding(.horizontal, 30)
            } else {
                strip(tape)
            }
        }
        .padding(.bottom, 8)
    }

    private var picture: some View {
        LookPlayerView(player: player, transport: false, poster: trimming ?? current)
            .shadow(color: .black.opacity(0.6), radius: 16, y: 8)
            .padding(.horizontal, 12)
    }

    private var empty: some View {
        VStack(spacing: 16) {
            Text("A blank tape").font(.title2.weight(.semibold)).foregroundStyle(Palette.white)
            Button { adding = true } label: {
                Label("ADD VIDEOS", systemImage: "plus").font(.system(.subheadline, weight: .heavy).width(.condensed)).padding(.horizontal, 10)
            }
            .buttonStyle(MetalKey())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var transport: some View {
        HStack(spacing: 0) {
            Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(PlateButton())
                .disabled(before.isEmpty || trimming != nil)
                .opacity(before.isEmpty || trimming != nil ? 0.35 : 1)
                .accessibilityLabel("Undo")
                .frame(width: 70, alignment: .leading)
            Spacer(minLength: 0)
            Button { player.back() } label: { Image(systemName: "backward.end.fill").frame(width: 44, height: 44) }
                .accessibilityLabel("Start of the scene")
            Button { player.toggle() } label: {
                Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 26))
                    .frame(width: 60, height: 48).contentShape(Rectangle())
            }
            .accessibilityLabel(player.playing ? "Pause" : "Play")
            Button { player.skip() } label: { Image(systemName: "forward.end.fill").frame(width: 44, height: 44) }
                .accessibilityLabel("Next scene")
            Spacer(minLength: 0)
            Text(trimming == nil ? player.position.shortText : player.position.fineText)
                .font(.system(.callout, design: .monospaced, weight: .medium))
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: 70, alignment: .trailing)
                .accessibilityLabel("At \(player.position.counterText)")
        }
        .buttonStyle(.plain)
        .font(.system(size: 16))
        .foregroundStyle(Palette.white)
        .padding(.horizontal, 14)
    }

    private func strip(_ tape: Tape) -> some View {
        CuttingStrip(clips: tape.clips, player: player, current: current?.id,
                     jump: jump, move: { id, i in shift(id, to: i) }, remove: remove, add: { adding = true })
            .padding(.vertical, 7)
            .background {
                // The tray it lies in: a channel cut along a length of walnut.
                LinearGradient(colors: [.black.opacity(0.85), .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                    .overlay(alignment: .top) { LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom).frame(height: 9) }
            }
            .padding(.vertical, 9)
            .background(WoodPlank())
            .accessibilityElement(children: .contain)
    }

    /// Which scene the playhead is in.
    private func sceneLine(_ tape: Tape) -> some View {
        let i = tape.clips.firstIndex { $0.id == current?.id } ?? 0
        return VStack(spacing: 2) {
            Text("Scene \(i + 1) of \(tape.clips.count)").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.white)
            if let c = current {
                Text(c.recordedAt.formatted(date: .abbreviated, time: .shortened) + " \u{00B7} "
                     + (c.original == nil ? (c.format ?? .vhsc).legend : c.currentLook.format?.legend ?? "Original"))
                    .font(.footnote).foregroundStyle(.white.opacity(0.62))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var tools: some View {
        let clips = tape?.clips ?? []
        let i = clips.firstIndex { $0.id == current?.id }
        return HStack(spacing: 4) {
            tool("Trim", "scissors") { if let c = current { openTrim(c) } }
            tool("Split", "square.split.2x1", on: current.flatMap(splitPoint) != nil) { if let c = current { split(c) } }
            tool("Look", "camera.filters", on: current?.original != nil) {
                guard let c = current else { return }
                player.pause()
                looking = LookRequest(clips: [c])
            }
            tool("Earlier", "arrow.left", on: (i ?? 0) > 0) { if let c = current { shift(c.id, by: -1) } }
            tool("Later", "arrow.right", on: i.map { $0 < clips.count - 1 } ?? false) { if let c = current { shift(c.id, by: 1) } }
            tool("Take off", "minus.circle") { if let c = current { remove(c.id) } }
        }
    }

    private func tool(_ name: String, _ symbol: String, on: Bool = true, _ act: @escaping () -> Void) -> some View {
        Button {
            if settings.haptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            act()
        } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 19, weight: .medium)).frame(height: 24)
                Text(name).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(Palette.white.opacity(on ? 0.95 : 0.3))
            .frame(maxWidth: .infinity, minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(KeyPress())
        .disabled(!on)
    }

    /// The cassette it goes on, and what that holds.
    private func cassette(_ tape: Tape) -> some View {
        Menu {
            Picker("Tape", selection: Binding(get: { tape.format }, set: { f in
                change {
                    $0.format = f
                    $0.shell = Int.random(in: 0..<(f == .pocket ? 1 : 4))
                }
            })) {
                ForEach(TapeFormat.allCases) { f in Text(f == .pocket ? "Memory card" : "\(f.legend) tape").tag(f) }
            }
        } label: {
            HStack(spacing: 14) {
                Group {
                    if tape.format == .pocket { MemoryCard(tape: tape).frame(width: 34, height: 45) } else { CassetteFace(tape: tape).frame(width: 72) }
                }
                .frame(width: 72, height: 50)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tape.format == .pocket ? "Memory card" : "\(tape.format.legend) tape").font(.subheadline.weight(.semibold)).foregroundStyle(.black.opacity(0.85))
                    Text("\(tape.running.shortText), \(fits(tape))").font(.footnote).foregroundStyle(Palette.pencil)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Palette.pencil)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Paper())
            .clipShape(HandCut())
            .shadow(color: .black.opacity(0.45), radius: 5, y: 3)
        }
        .accessibilityLabel("Goes on a \(tape.format == .pocket ? "memory card" : tape.format.legend + " tape"), \(fits(tape))")
        .accessibilityHint("Choose another kind")
    }

    // MARK: Trimming

    private func trimmer(_ clip: Clip) -> some View {
        TrimStrip(clip: clip, from: $from, to: $to, position: player.position,
                  show: { t in
                      player.pause()
                      player.again = nil
                      player.seek(t)
                  },
                  released: { player.again = from...to })
    }

    /// Puts the scene's whole video on by itself, so what's outside the trim can be seen.
    private func openTrim(_ clip: Clip) {
        from = clip.inPoint
        to = clip.outPoint
        trimming = clip
        var whole = clip
        whole.trimStart = nil
        whole.trimEnd = nil
        let alone = Tape(format: clip.format ?? .vhsc, minutes: 60, clips: [whole])
        Task {
            await player.load(alone, library: library, at: clip.inPoint, autoplay: false)
            if trimming != nil { player.again = from...to }
        }
    }

    private func keepTrim() {
        guard let clip = trimming else { return }
        trimming = nil
        player.again = nil
        change {
            guard let i = $0.clips.firstIndex(where: { $0.id == clip.id }) else { return }
            $0.clips[i].trimStart = from > 0.05 ? from : nil
            $0.clips[i].trimEnd = to < clip.duration - 0.05 ? to : nil
        }
        reloadPlayer(at: library.tape(tapeID)?.start(of: clip.id) ?? 0, play: false)
    }

    private func cancelTrim() {
        guard let clip = trimming else { return }
        trimming = nil
        player.again = nil
        reloadPlayer(at: library.tape(tapeID)?.start(of: clip.id) ?? 0, play: false)
    }

    // MARK: Changes

    private func remove(_ id: UUID) {
        change(reload: true) { $0.clips.removeAll { $0.id == id } }
    }

    /// The tape, labelled, for a moment before it goes to the shelf.
    private func putAway(_ t: Tape) -> some View {
        ZStack {
            Color.black.opacity(0.72).ignoresSafeArea()
            Group {
                if t.format == .pocket { MemoryCard(tape: t).frame(width: 150, height: 200) } else { CassetteFace(tape: t).frame(maxWidth: 320) }
            }
            .shadow(color: .black.opacity(0.6), radius: 30, y: 24)
            .padding(30)
        }
        .transition(.scale(scale: 1.12).combined(with: .opacity))
        .accessibilityElement()
        .accessibilityLabel("\(t.title) is on the shelf")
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
        withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .easeOut(duration: 0.3)) { player.seek(seg.start) }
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
        player.pause()
        let made = library.finish(tapeID)
        guard let first = made.first, !UIAccessibility.isReduceMotionEnabled else { return dismiss() }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { shelving = first }
        Task {
            try? await Task.sleep(nanoseconds: 950_000_000)
            dismiss()
        }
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
