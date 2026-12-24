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
    @State private var searching = false
    @FocusState private var typing: Bool
    @State private var selected: UUID?
    @State private var playing: PlayRequest?
    @State private var building: EditTape?
    @State private var dropping: UUID?

    private var words: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var finished: [Tape] { library.tapes.filter { !$0.isDraft } }

    var body: some View {
        let found = order.arrange(finished, matching: search)
        ZStack {
            ScrollView {
                VStack(spacing: 0) {
                    tools
                    inProgress
                    if finished.isEmpty {
                        empty
                    } else if found.isEmpty {
                        Text("No tape matches \u{201C}\(search)\u{201D}")
                            .font(.callout).foregroundStyle(.white.opacity(0.75)).padding(.top, 40)
                    } else if asList || !words.isEmpty {
                        LazyVStack(spacing: 8) { ForEach(found) { row($0) } }.padding(.horizontal, 16).padding(.top, 6)
                    } else {
                        VStack(spacing: 0) {
                            CaseTop()
                            ForEach(TapeFormat.allCases) { f in
                                let these = found.filter { $0.format == f }
                                if !these.isEmpty { ShelfRow(tapes: these, format: f, selected: selected, pick: { pick($0.id) }) }
                            }
                        }
                        .padding(.horizontal, 11)
                        .padding(.top, 8)
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .blur(radius: selected == nil ? 0 : 10)
            .accessibilityHidden(selected != nil)
            if let id = selected, let tape = library.tape(id) {
                Color.black.opacity(0.55).ignoresSafeArea().onTapGesture { selected = nil }
                    .accessibilityLabel("Put the tape back").accessibilityAddTraits(.isButton)
                TapeDetail(tape: tape, close: { selected = nil },
                           play: { clip, at in playing = PlayRequest(tape: tape, clip: clip, at: at) },
                           edit: {
                               selected = nil
                               building = EditTape(id: tape.id)
                           },
                           canPlay: !cam.recording && !cam.finishing)
                    .transition(.scale(scale: 0.86).combined(with: .offset(y: 40)).combined(with: .opacity))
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

    /// Work in progress, under the finished tapes' tools and above the shelves.
    @ViewBuilder private var inProgress: some View {
        let drafts = library.tapes.filter(\.isDraft)
        if !drafts.isEmpty, words.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Handwriting(text: "In progress", size: 15, scales: true, lines: 1)
                    .padding(.horizontal, 14).padding(.vertical, 2)
                    .background(MaskingTape())
                    .rotationEffect(.degrees(-1.2))
                    .padding(.horizontal, 18)
                    .accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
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
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
                }
            }
            .padding(.top, 4)
        }
    }

    private var tools: some View {
        HStack(spacing: 4) {
            if searching {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.6)).accessibilityHidden(true)
                    TextField("Label or date", text: $search)
                        .foregroundStyle(.white)
                        .focused($typing)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Search tapes")
                    Button {
                        search = ""
                        typing = false
                        searching = false
                    } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.6)).frame(width: 36, height: 40) }
                        .accessibilityLabel("Close search")
                }
                .font(.callout)
                .padding(.leading, 12)
                .frame(minHeight: 40)
                .background(Capsule().fill(.black.opacity(0.4)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            } else {
                if !finished.isEmpty {
                    Button {
                        searching = true
                        typing = true
                    } label: { Image(systemName: "magnifyingglass") }
                        .accessibilityLabel("Search tapes")
                    Menu {
                        Picker("Order", selection: $order) { ForEach(TapeOrder.allCases) { Text($0.name).tag($0) } }
                        Picker("Show as", selection: $asList) {
                            Label("Shelf", systemImage: "books.vertical").tag(false)
                            Label("List", systemImage: "list.bullet").tag(true)
                        }
                    } label: { Image(systemName: "line.3.horizontal.decrease") }
                        .accessibilityLabel("Order and layout. \(order.name), \(asList ? "list" : "shelf")")
                }
                Spacer()
                Button {
                    click()
                    building = EditTape(id: library.newDraft(with: [], format: cam.format).id)
                } label: { Label("NEW TAPE", systemImage: "plus") }
            }
        }
        .buttonStyle(PlateButton())
        .padding(.horizontal, 16)
        .padding(.vertical, 2)
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Text("No finished tapes yet").font(.title3.weight(.semibold)).foregroundStyle(Palette.white)
            Text(library.clips.isEmpty ? "Film something first, then put it together here."
                 : "Put your videos together on a tape: one afternoon, or years of them.")
                .font(.callout).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
                .padding(.horizontal, 30)
            // The case is up, and waiting.
            VStack(spacing: 0) {
                CaseTop()
                ShelfRow(tapes: [], format: .vhsc, selected: nil, pick: { _ in })
                ShelfRow(tapes: [], format: .hi8, selected: nil, pick: { _ in })
            }
            .padding(.horizontal, 11)
            .padding(.top, 34)
            .accessibilityHidden(true)
        }
        .padding(.top, 34)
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
    @Environment(MotionLight.self) private var light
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
                        VStack(spacing: 14) { face; keys }
                        card
                    }
                    .frame(maxWidth: 820)
                } else {
                    VStack(spacing: 20) {
                        face
                        card.frame(maxHeight: min(geo.size.height * 0.5, 460))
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
            .overlay(Glint(at: light.tilt.x))
            .frame(maxWidth: tape.format == .minidv || tape.format == .pocket ? 270 : 390)
            .rotation3DEffect(.degrees(light.tilt.x * 7), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            .rotation3DEffect(.degrees(-light.tilt.y * 5), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
            .shadow(color: .black.opacity(0.5), radius: 26, y: 20)
    }

    private var card: some View {
        IndexCard(tape: tape, left: library.position(of: tape.id),
                  play: { c, at in if canPlay { play(c.id, at) } },
                  save: { c in export = .scenes([c], on: tape) })
            .frame(maxWidth: 420)
    }

    private func playLegend(_ left: Double, time: Bool) -> some View {
        HStack(spacing: 9) {
            Image(systemName: "play.fill").font(.system(size: 15, weight: .black))
            Text(left > 0 ? "RESUME" : "PLAY").font(.system(.subheadline, weight: .heavy).width(.condensed)).tracking(0.6)
            if left > 0, time {
                Text(left.shortText).font(.system(.caption, design: .monospaced, weight: .medium)).opacity(0.65)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    private var keys: some View {
        let left = library.position(of: tape.id)
        return HStack(spacing: 10) {
            if !tape.clips.isEmpty {
                Button { click(); play(nil, 0) } label: {
                    ViewThatFits(in: .horizontal) {
                        playLegend(left, time: true)
                        playLegend(left, time: false)
                        Image(systemName: "play.fill")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(MetalKey())
                .disabled(!canPlay)
                .accessibilityLabel(left > 0 ? "Resume at \(left.counterText)" : "Play")
            }
            Button { click(); edit() } label: { Image(systemName: "timeline.selection") }
                .buttonStyle(MetalKey(dark: true)).accessibilityLabel("Edit")
            if !tape.clips.isEmpty {
                Button { click(); export = .tape(tape) } label: { Image(systemName: "square.and.arrow.up") }
                    .buttonStyle(MetalKey(dark: true)).accessibilityLabel("Save or share")
            }
            Button { click(); confirmErase = true } label: { Image(systemName: "trash") }
                .buttonStyle(MetalKey(dark: true)).accessibilityLabel("Erase")
        }
        .frame(maxWidth: 420)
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

    /// The card is as tall as what's written on it, up to what there's room for.
    @State private var written: CGFloat = 120

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d  h:mm a"
        return f
    }()

    var body: some View {
        let here = left > 0 ? tape.scene(at: left)?.index : nil
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Handwriting(text: tape.shotText.isEmpty ? tape.scenesText : tape.shotText, size: 15, color: Palette.pencil, scales: true, lines: 1, face: tape.hand.font)
                Spacer()
                Handwriting(text: tape.running.shortText, size: 15, color: Palette.pencil, scales: true, lines: 1, face: tape.hand.font)
            }
            .padding(.horizontal, 14)
            .padding(.top, 13)
            .padding(.bottom, 6)
            HandRule()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if tape.clips.isEmpty {
                        Handwriting(text: "blank", size: 15, color: Palette.pencil, scales: true).padding(14)
                    }
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(tape.clips.enumerated()), id: \.element.id) { i, clip in
                            line(i, clip, here: here == i)
                            if i < tape.clips.count - 1 {
                                Rectangle().fill(Color(red: 0.4, green: 0.5, blue: 0.7).opacity(0.28)).frame(height: 0.6)
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
                .background(GeometryReader { g in
                    Color.clear.onAppear { written = g.size.height }.onChange(of: g.size.height) { _, h in written = h }
                })
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: written)
        }
        .background(Paper())
        .clipShape(HandCut())
        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
        .shadow(color: .black.opacity(0.45), radius: 18, y: 12)
        .overlay(alignment: .top) {
            MaskingTape().frame(width: 74, height: 20).rotationEffect(.degrees(1.6)).offset(y: -9)
        }
    }

    private func line(_ i: Int, _ clip: Clip, here: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { play(clip, 0) } label: {
                HStack(spacing: 10) {
                    // A print stuck on beside the line.
                    ClipThumbnail(clip: clip)
                        .frame(width: 60, height: 45)
                        .clipped()
                        .padding(2.5)
                        .background(Color(white: 0.98))
                        .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
                        .rotationEffect(.degrees([-0.9, 0.6, -0.3, 1.0][i % 4]))
                    VStack(alignment: .leading, spacing: 0) {
                        Handwriting(text: Self.day.string(from: clip.recordedAt), size: 16, color: tape.hand.ink, scales: true, lines: 1, face: tape.hand.font)
                        if here { Handwriting(text: "\u{2192} you were here", size: 12, color: Palette.pencil, scales: true, lines: 1, face: tape.hand.font) }
                    }
                    Spacer(minLength: 4)
                    Handwriting(text: clip.length.shortText, size: 14, color: Palette.pencil, scales: true, lines: 1, face: tape.hand.font)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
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
                                    Handwriting(text: into.shortText, size: 13, color: tape.hand.ink, scales: true, face: tape.hand.font)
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
                    .padding(.leading, 92)
                }
            }
        }
    }
}

/// A big transport key: brushed aluminium with dark printing, or the same in black.
struct MetalKey: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var dark = false
    var height: CGFloat = 52

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(dark ? Palette.white : Color(white: 0.10))
            .padding(.horizontal, 12)
            .frame(minWidth: height, minHeight: height)
            .background {
                shape.fill(dark ? Color(white: 0.15) : Color(white: 0.82))
                    .overlay {
                        if let skin = Skin.image("deck_face") {
                            Image(uiImage: skin).resizable().scaledToFill()
                                .opacity(dark ? 0.16 : 0.9)
                        }
                    }
                    .overlay(LinearGradient(colors: dark ? [.white.opacity(0.10), .clear, .black.opacity(0.35)]
                                            : [.white.opacity(0.55), .white.opacity(0.1), .black.opacity(0.12)], startPoint: .top, endPoint: .bottom))
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(dark ? 0.28 : 0.9), .black.opacity(0.45)],
                                                               startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    .shadow(color: .black.opacity(configuration.isPressed ? 0.3 : 0.6), radius: configuration.isPressed ? 1 : 5, y: configuration.isPressed ? 1 : 4)
            }
            .brightness(configuration.isPressed ? -0.07 : 0)
            .offset(y: configuration.isPressed ? 2 : 0)
            .opacity(enabled ? 1 : 0.4)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}
