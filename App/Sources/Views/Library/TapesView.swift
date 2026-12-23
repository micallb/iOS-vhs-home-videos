import SwiftUI
import UIKit

/// How the tapes are ordered.
enum TapeOrder: String, CaseIterable, Identifiable {
    case made, shot, title, length
    var id: String { rawValue }
    var name: String {
        switch self {
        case .made: "Newest tape first"
        case .shot: "When it was shot"
        case .title: "Label"
        case .length: "Longest first"
        }
    }

    /// The tapes whose label or dates have every word of `text`, in this order.
    func arrange(_ tapes: [Tape], matching text: String = "") -> [Tape] {
        let words = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split(whereSeparator: \.isWhitespace)
        let found = words.isEmpty ? tapes : tapes.filter { t in
            let about = ([t.label, t.format.legend] + t.clips.map { $0.recordedAt.formatted(.dateTime.weekday(.wide).month(.wide).day().year()) })
                .joined(separator: " ").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            return words.allSatisfy { about.contains($0) }
        }
        switch self {
        case .made: return found.sorted { $0.created > $1.created }
        case .shot: return found.sorted { ($0.shot?.upperBound ?? $0.created) > ($1.shot?.upperBound ?? $1.created) }
        case .title:
            // Unlabelled tapes last.
            return found.sorted {
                $0.label.isEmpty != $1.label.isEmpty ? !$0.label.isEmpty
                    : $0.label.localizedStandardCompare($1.label) == .orderedAscending
            }
        case .length: return found.sorted { $0.running > $1.running }
        }
    }
}

extension Tape {
    var title: String { label.isEmpty ? "Untitled" : label }

    /// "Jul 4 1996", or "Jul 4 – Aug 2 1996".
    var shotText: String {
        guard let shot else { return "" }
        let a = shot.lowerBound, b = shot.upperBound
        if Calendar.current.isDate(a, inSameDayAs: b) { return a.formatted(date: .abbreviated, time: .omitted) }
        return a.formatted(date: .abbreviated, time: .omitted) + " \u{2013} " + b.formatted(date: .abbreviated, time: .omitted)
    }

    var scenesText: String { clips.count == 1 ? "1 scene" : "\(clips.count) scenes" }

    var spoken: String {
        [label.isEmpty ? "Unlabelled \(format.legend) tape" : label, shotText, scenesText, running.counterText]
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// Tapes being put together, then the finished ones: spines out on wooden shelves, or as a
/// plain list.
struct TapesView: View {
    @Environment(TapeLibrary.self) private var library
    @Environment(Camcorder.self) private var cam
    @Environment(AppSettings.self) private var settings
    @AppStorage("tapeOrder") private var order: TapeOrder = .made
    @AppStorage("tapesAsList") private var asList = false
    @State private var search = ""
    @State private var selected: UUID?
    @State private var playing: PlayRequest?
    @State private var building: EditTape?
    @State private var dropping: UUID?

    private var finished: [Tape] { library.tapes.filter { !$0.isDraft } }

    var body: some View {
        let found = order.arrange(finished, matching: search)
        ZStack {
            ScrollView {
                VStack(spacing: 0) {
                    inProgress
                    if !finished.isEmpty { tools }
                    if finished.isEmpty {
                        empty
                    } else if found.isEmpty {
                        Text("No tape matches \u{201C}\(search)\u{201D}")
                            .font(.callout).foregroundStyle(.white.opacity(0.75)).padding(.top, 40)
                    } else if asList || !search.isEmpty {
                        LazyVStack(spacing: 8) { ForEach(found) { row($0) } }.padding(.horizontal, 16).padding(.top, 6)
                    } else {
                        ForEach(TapeFormat.allCases) { f in
                            let these = found.filter { $0.format == f }
                            if !these.isEmpty { ShelfRow(tapes: these, format: f, selected: selected, pick: { pick($0.id) }) }
                        }
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .accessibilityHidden(selected != nil)
            if let id = selected, let tape = library.tape(id) {
                Color.black.opacity(0.62).ignoresSafeArea().onTapGesture { selected = nil }
                    .accessibilityLabel("Put the tape back").accessibilityAddTraits(.isButton)
                TapeDetail(tape: tape, close: { selected = nil },
                           play: { clip, at in playing = PlayRequest(tape: tape, clip: clip, at: at) },
                           edit: {
                               selected = nil
                               building = EditTape(id: tape.id)
                           },
                           canPlay: !cam.recording && !cam.finishing)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .id(id)
            }
        }
        .animation(UIAccessibility.isReduceMotionEnabled ? nil : .spring(response: 0.32, dampingFraction: 0.85), value: selected)
        .fullScreenCover(item: $playing) { PlaybackView(request: $0) }
        .fullScreenCover(item: $building) { TapeEditor(tapeID: $0.id) }
        .confirmationDialog("Throw this tape away?", isPresented: Binding(get: { dropping != nil }, set: { if !$0 { dropping = nil } }),
                            titleVisibility: .visible) {
            Button("Throw Away", role: .destructive) {
                if let id = dropping { library.delete(id) }
                dropping = nil
            }
            Button("Keep", role: .cancel) { dropping = nil }
        } message: {
            Text(library.goesWith(dropping))
        }
    }

    private var inProgress: some View {
        let drafts = library.tapes.filter(\.isDraft)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(drafts.isEmpty ? "" : "In progress").font(.headline).foregroundStyle(Palette.white)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    click()
                    building = EditTape(id: library.newDraft(with: [], format: cam.format).id)
                } label: { Label("NEW TAPE", systemImage: "plus") }
                    .buttonStyle(PlateButton())
            }
            .padding(.horizontal, 16)
            if !drafts.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(drafts) { t in
                            Button { building = EditTape(id: t.id) } label: { DraftCard(tape: t) }
                                .buttonStyle(KeyPress())
                                .contextMenu {
                                    Button { building = EditTape(id: t.id) } label: { Label("Open", systemImage: "film.stack") }
                                    Button(role: .destructive) { dropping = t.id } label: { Label("Throw Away", systemImage: "trash") }
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(t.spoken + ", in progress")
                                .accessibilityAddTraits(.isButton)
                                .accessibilityAction(named: "Throw away") { dropping = t.id }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
                }
            }
        }
    }

    private var tools: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.6)).accessibilityHidden(true)
                TextField("Label or date", text: $search)
                    .foregroundStyle(.white)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Search tapes")
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.6)) }
                        .accessibilityLabel("Clear")
                }
            }
            .font(.callout)
            .padding(.horizontal, 10)
            .frame(minHeight: 36)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.black.opacity(0.35)))
            Menu {
                Picker("Order", selection: $order) { ForEach(TapeOrder.allCases) { Text($0.name).tag($0) } }
            } label: { Image(systemName: "arrow.up.arrow.down") }
                .accessibilityLabel("Order: \(order.name)")
            Button { asList.toggle() } label: { Image(systemName: asList ? "books.vertical.fill" : "list.bullet") }
                .accessibilityLabel(asList ? "Show the shelf" : "Show a list")
        }
        .buttonStyle(PlateButton())
        .padding(.horizontal, 16)
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Text("No finished tapes yet").font(.title3.weight(.semibold)).foregroundStyle(Palette.white)
            Text(library.clips.isEmpty ? "Film something first, then put it together here."
                 : "Put your videos together on a tape: one afternoon, or years of them.")
                .font(.callout).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
            WoodPlank().frame(height: 16).padding(.top, 50).accessibilityHidden(true)
        }
        .padding(.top, 50)
        .frame(maxWidth: .infinity)
    }

    /// The same tape as a line: its face, its label, and what's on it.
    private func row(_ t: Tape) -> some View {
        Button { pick(t.id) } label: {
            HStack(spacing: 14) {
                CassetteFace(tape: t).frame(width: 76, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.title).font(.headline).foregroundStyle(.black.opacity(0.85)).lineLimit(2)
                    Text([t.shotText, t.scenesText, t.running.counterText].filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                        .font(.caption.monospacedDigit()).foregroundStyle(Palette.pencil)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(Paper())
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .shadow(color: .black.opacity(0.4), radius: 3, y: 2)
        }
        .buttonStyle(KeyPress())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t.spoken)
        .accessibilityAddTraits(.isButton)
    }

    private func pick(_ id: UUID) {
        if settings.haptics { UISelectionFeedbackGenerator().selectionChanged() }
        selected = id
    }

    private func click() {
        if settings.haptics { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.8) }
    }
}

extension TapeLibrary {
    /// What throwing a tape away really loses.
    func goesWith(_ id: UUID?) -> String {
        guard let id, let t = tape(id) else { return "" }
        let kept = Set(clips.map(\.id))
        let others = Set(tapes.filter { $0.id != id }.flatMap { $0.clips.map(\.sourceID) })
        let lost = Set(t.clips.map(\.sourceID)).subtracting(kept).subtracting(others).count
        if lost == 0 { return "The videos on it stay in Recents or on your other tapes." }
        return lost == 1 ? "One video on it is nowhere else, and goes with it for good."
            : "\(lost) videos on it are nowhere else, and go with it for good."
    }
}

/// The tape taken down from the shelf: its face with the label you can write on, the
/// index card of what's on it, and what you can do with it.
struct TapeDetail: View {
    @Environment(TapeLibrary.self) private var library
    @Environment(AppSettings.self) private var settings
    let tape: Tape
    let close: () -> Void
    /// Plays from a scene, some seconds into it (nil: from where the tape was left).
    let play: (UUID?, Double) -> Void
    var edit: () -> Void = {}
    var canPlay = false
    @State private var label = ""
    @State private var confirmErase = false
    @State private var export: ExportRequest?

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height * 1.1
            Group {
                if wide {
                    HStack(spacing: 18) {
                        VStack(spacing: 10) { face; keys }
                        card.frame(maxHeight: .infinity)
                    }
                    .frame(maxWidth: 820)
                } else {
                    VStack(spacing: 16) {
                        face
                        card.frame(maxHeight: min(geo.size.height * 0.45, 380))
                        keys
                    }
                }
            }
            .padding(wide ? 12 : 18)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .onAppear { label = tape.label }
        .onChange(of: label) { _, v in
            guard var t = library.tape(tape.id), t.label != String(v.prefix(60)) else { return }
            t.label = String(v.prefix(60))
            library.update(t)
        }
        .sheet(item: $export) { ExportSheet(request: $0) }
        .confirmationDialog("Erase this tape?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Erase Tape", role: .destructive) {
                library.delete(tape.id)
                close()
            }
        } message: {
            Text(library.goesWith(tape.id))
        }
    }

    private var face: some View {
        CassetteFace(tape: tape, label: $label)
            .frame(maxWidth: tape.format == .minidv || tape.format == .pocket ? 260 : 380)
    }

    private var card: some View {
        IndexCard(tape: tape, left: library.position(of: tape.id),
                  play: { c, at in if canPlay { play(c.id, at) } },
                  save: { c in export = .scenes([c], on: tape) })
            .frame(maxWidth: 420)
    }

    private var keys: some View {
        HStack(spacing: 14) {
            if !tape.clips.isEmpty {
                RubberButton(legend: "PLAY", lit: nil) { click(); play(nil, 0) }.disabled(!canPlay)
            }
            RubberButton(legend: "EDIT", lit: nil) { click(); edit() }
            if !tape.clips.isEmpty {
                RubberButton(legend: "SAVE", lit: nil) { click(); export = .tape(tape) }
            }
            RubberButton(legend: "ERASE", lit: nil) { click(); confirmErase = true }
        }
    }

    private func click() {
        if settings.haptics { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.8) }
    }
}

/// The case's index card, written in by hand: every scene with when it was shot and how
/// long it runs, a tick for each marked moment, and an arrow where the tape was left. Tap
/// a line to play from there.
struct IndexCard: View {
    let tape: Tape
    var left: Double = 0
    var play: (Clip, _ at: Double) -> Void = { _, _ in }
    var save: (Clip) -> Void = { _ in }

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d  h:mm a"
        return f
    }()

    var body: some View {
        let here = left > 0 ? tape.scene(at: left)?.index : nil
        VStack(spacing: 0) {
            HStack {
                Handwriting(text: tape.scenesText, size: 14, color: Palette.pencil, scales: true)
                Spacer()
                Handwriting(text: tape.running.counterText, size: 14, color: Palette.pencil, scales: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            Rectangle().fill(Color(red: 0.62, green: 0.1, blue: 0.1).opacity(0.7)).frame(height: 1.5)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if tape.clips.isEmpty {
                        Handwriting(text: "blank", size: 15, color: Palette.pencil, scales: true).padding(14)
                    }
                    ForEach(Array(tape.clips.enumerated()), id: \.element.id) { i, clip in
                        line(i, clip, here: here == i)
                        Rectangle().fill(Color(red: 0.4, green: 0.5, blue: 0.7).opacity(0.25)).frame(height: 0.6)
                    }
                }
            }
        }
        .background(Paper())
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .shadow(color: .black.opacity(0.45), radius: 5, y: 3)
    }

    private func line(_ i: Int, _ clip: Clip, here: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { play(clip, 0) } label: {
                HStack(spacing: 6) {
                    Text(here ? "\u{2192}" : " ").font(.system(size: 15, weight: .bold)).foregroundStyle(Palette.ink).frame(width: 16)
                    Handwriting(text: "\(i + 1).  \(Self.day.string(from: clip.recordedAt))", size: 15, scales: true)
                    Spacer(minLength: 4)
                    Handwriting(text: clip.length.counterText, size: 14, scales: true)
                }
                .padding(.trailing, 14)
                .padding(.leading, 4)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button { play(clip, 0) } label: { Label("Play from Here", systemImage: "play.fill") }
                Button { save(clip) } label: { Label("Save or Share This Scene", systemImage: "square.and.arrow.up") }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Scene \(i + 1), \(Self.day.string(from: clip.recordedAt)), \(clip.length.counterText)" + (here ? ", where the tape was left" : ""))
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Plays from here")
            .accessibilityAction(named: "Save or share this scene") { save(clip) }
            if !clip.visibleMoments.isEmpty || clip.hiddenMoments > 0 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(clip.visibleMoments, id: \.self) { m in
                            let into = m - clip.inPoint
                            Button { play(clip, max(into - 1, 0)) } label: {
                                HStack(spacing: 4) {
                                    PenTick().frame(width: 11, height: 12)
                                    Handwriting(text: into.counterText, size: 13, scales: true)
                                }
                                .frame(minHeight: 40)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Marked moment at \(into.counterText)")
                        }
                        if clip.hiddenMoments > 0 {
                            Handwriting(text: "(\(clip.hiddenMoments) cut off)", size: 12, color: Palette.pencil, scales: true)
                                .accessibilityLabel("\(clip.hiddenMoments) marked moments are outside the trimmed scene")
                        }
                    }
                    .padding(.leading, 40)
                }
            }
        }
    }
}
