import SwiftUI
import UIKit

/// A tape to put on, optionally at one scene.
struct PlayRequest: Identifiable {
    let id = UUID()
    let tape: Tape
    var clip: UUID?
    /// Seconds into that scene (or into the tape, with no scene).
    var at: Double = 0
    /// On the television, or just the picture; nil: whichever was used last.
    var television: Bool?
}

/// Playing back: on the television, or just the picture. Either can turn into the other
/// without losing its place.
struct PlaybackView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(TapeLibrary.self) private var library
    let request: PlayRequest
    @State private var television: Bool?
    /// Where to carry on from after changing over.
    @State private var carry: Double?

    var body: some View {
        let tv = television ?? request.television ?? settings.television
        let start = carry ?? (request.clip == nil && request.at == 0 ? library.position(of: request.tape.id) : request.at)
        let clip = carry == nil ? request.clip : nil
        Group {
            if tv {
                TVView(tape: request.tape, startClip: clip, startAt: start) { change(to: false, at: $0) }
            } else {
                Screening(tape: request.tape, startClip: clip, startAt: start) { change(to: true, at: $0) }
            }
        }
    }

    private func change(to tv: Bool, at t: Double) {
        carry = t
        television = tv
        // Only tapes set the habit; looking over a video never does.
        if request.television == nil {
            settings.television = tv
            settings.save()
        }
    }
}

/// Just the picture, as big as it goes, with everything for looking a video over: scene by
/// scene, again and again, with and without its look, and marks for the good bits.
struct Screening: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(TapeLibrary.self) private var library
    @Environment(Camcorder.self) private var cam
    @Environment(AppSettings.self) private var settings
    let tape: Tape
    var startClip: UUID?
    var startAt: Double = 0
    let television: (Double) -> Void
    @State private var player = LookPlayer()
    @State private var rested = false
    @State private var original = false
    @State private var export: ExportRequest?
    @State private var looking: LookRequest?
    @State private var asking = false
    @State private var building: EditTape?
    @State private var note: String?

    /// The scene playing, as it stands in the library now (its marks may have changed).
    private var clip: Clip? {
        guard let c = player.segment?.clip else { return nil }
        if let t = library.tape(tape.id), let now = t.clips.first(where: { $0.id == c.id }) { return now }
        if let now = library.clips.first(where: { $0.id == c.sourceID }) {
            var c = c
            c.moments = now.moments
            c.look = now.look
            return c
        }
        return c
    }

    private var single: Bool { tape.clips.count == 1 && library.tape(tape.id) == nil }

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            ZStack {
                Palette.deep.ignoresSafeArea()
                if landscape {
                    HStack(spacing: 12) {
                        picture
                        ScrollView(showsIndicators: false) {
                            VStack(spacing: 10) { heading; controls }
                                .frame(minHeight: geo.size.height - 16)
                        }
                        .frame(width: min(max(geo.size.width * 0.34, 240), 340))
                    }
                    .padding(8)
                } else {
                    VStack(spacing: 14) {
                        heading
                        Spacer(minLength: 0)
                        picture
                        Spacer(minLength: 0)
                        controls
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                }
            }
        }
        .statusBarHidden()
        .preferredColorScheme(.dark)
        .task {
            guard !rested else { return }
            rested = true
            cam.beginRest()
            player.loops = false
            await player.load(tape, library: library, at: 0, autoplay: false)
            let from = startClip.flatMap { id in player.segments.first { $0.clip.id == id }?.start } ?? 0
            if from + startAt > 0 { player.seek(from + startAt) }
            player.play()
        }
        .onDisappear {
            library.leave(tape.id, at: player.position)
            player.stop()
            if rested { cam.endRest() }
            rested = false
        }
        .onChange(of: original) { _, on in player.lookOverride = on ? ClipLook(format: nil) : nil }
        .sheet(item: $export) { ExportSheet(request: $0) }
        .sheet(item: $looking) { r in LookEditor(clips: r.clips) }
        .fullScreenCover(item: $building) { TapeEditor(tapeID: $0.id) }
        .onChange(of: looking == nil) { _, closed in
            // A new look: put the video back on with it.
            if closed { reload() }
        }
        .confirmationDialog("Add to a tape", isPresented: $asking, titleVisibility: .visible) {
            if let c = clip {
                ForEach(library.tapes.filter(\.isDraft).prefix(4)) { t in
                    Button(t.label.isEmpty ? "Untitled tape" : t.label) { add(c, to: t) }
                }
                Button("New Tape") {
                    player.pause()
                    building = EditTape(id: library.newDraft(with: [c.sourceID], format: c.format ?? .vhsc).id)
                }
            }
        }
    }

    private var heading: some View {
        HStack(spacing: 8) {
            Button { dismiss() } label: { Image(systemName: "xmark") }
                .accessibilityLabel("Close")
            VStack(spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(note ?? subtitle).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            Button {
                let t = player.position
                player.stop()
                television(t)
            } label: { Image(systemName: "tv") }
                .accessibilityLabel("Watch on the television")
        }
        .buttonStyle(PlateButton())
    }

    private var title: String {
        if library.tape(tape.id) != nil { return tape.label.isEmpty ? "Untitled tape" : tape.label }
        return clip?.recordedAt.formatted(date: .abbreviated, time: .shortened) ?? ""
    }

    private var subtitle: String {
        guard let clip else { return " " }
        let look = original ? "Original" : clip.currentLook.format?.legend ?? "Original"
        if tape.clips.count > 1 {
            return "\(player.index + 1) of \(max(player.segments.count, 1)) \u{00B7} "
                + clip.recordedAt.formatted(date: .abbreviated, time: .shortened) + " \u{00B7} " + look
        }
        return look
    }

    private var picture: some View {
        ZStack {
            Color.black
            ViewfinderScreen(renderer: player.renderer)
            if player.failed {
                Text("This video isn't on this iPhone any more.")
                    .font(.callout).foregroundStyle(.white.opacity(0.85)).padding()
            } else if !player.playing {
                Image(systemName: "play.fill")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .shadow(color: .black.opacity(0.6), radius: 6)
                    .allowsHitTesting(false)
            }
        }
        .aspectRatio(4 / 3, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .contentShape(Rectangle())
        .onTapGesture { player.toggle() }
        .accessibilityElement()
        .accessibilityLabel("Video")
        .accessibilityValue(player.playing ? "Playing" : "Paused")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { player.toggle() }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            VStack(spacing: 2) {
                MomentTrack(player: player, moments: marks) { t in
                    player.seek(t)
                    player.play()
                }
                Slider(value: Binding(get: { player.position }, set: { player.seek($0) }), in: 0...max(player.duration, 0.1))
                    .tint(Palette.amber)
                    .accessibilityLabel("Position")
                    .accessibilityValue(player.position.counterText)
                HStack {
                    Text(player.position.counterText)
                    Spacer()
                    Text(player.duration.counterText)
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
            HStack(spacing: 0) {
                transport("backward.end.fill", "Back to the start of the scene") { player.back() }
                transport("gobackward.5", "Back 5 seconds") { player.seek(player.position - 5) }
                transport(player.playing ? "pause.fill" : "play.fill", player.playing ? "Pause" : "Play", size: 28) { player.toggle() }
                transport("goforward.5", "On 5 seconds") { player.seek(player.position + 5) }
                transport("forward.end.fill", "Next scene") { player.skip() }
                    .disabled(player.index + 1 >= player.segments.count)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) { watching; Spacer(minLength: 0); keeping }
                VStack(spacing: 0) {
                    HStack(spacing: 6) { watching }
                    HStack(spacing: 6) { keeping }
                }
            }
            .buttonStyle(PlateButton())
        }
    }

    @ViewBuilder private var watching: some View {
        Button(marked ? "UNMARK" : "MARK") {
            guard let clip, let s = player.videoSeconds else { return }
            tick()
            library.toggleMoment(clip.sourceID, at: s)
        }
        .accessibilityLabel(marked ? "Take the mark off this moment" : "Mark this moment")
        Button {
            tick()
            player.again = player.again == nil ? stretch : nil
            if player.again != nil { player.play() }
        } label: {
            Label("AGAIN", systemImage: player.again == nil ? "repeat" : "checkmark").labelStyle(.titleAndIcon)
        }
        .accessibilityLabel("Play this bit again and again")
        .accessibilityAddTraits(player.again == nil ? [] : .isSelected)
        if clip?.original != nil, clip?.currentLook.format != nil {
            Button {
                tick()
                original.toggle()
            } label: {
                Label("ORIGINAL", systemImage: original ? "checkmark" : "camera.filters").labelStyle(.titleAndIcon)
            }
            .accessibilityLabel("Show the original, without its look")
            .accessibilityAddTraits(original ? .isSelected : [])
        }
    }

    @ViewBuilder private var keeping: some View {
        if single {
            Button("TAPE") { asking = true }.accessibilityLabel("Add to a tape")
            if clip?.original != nil {
                Button("LOOK") {
                    player.pause()
                    if let clip, let whole = library.clips.first(where: { $0.id == clip.sourceID }) { looking = LookRequest(clips: [whole]) }
                }
                .accessibilityLabel("Change the look")
            }
        }
        Button("SAVE") {
            player.pause()
            export = single ? clip.map { .scenes([$0]) } : library.tape(tape.id).map { .tape($0) } ?? .scenes(tape.clips)
        }
        .accessibilityLabel("Save or share")
    }

    private func transport(_ symbol: String, _ name: String, size: CGFloat = 19, _ go: @escaping () -> Void) -> some View {
        Button {
            tick()
            go()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(KeyPress())
        .foregroundStyle(Palette.white)
        .accessibilityLabel(name)
    }

    /// Marks as places on this tape's timeline.
    private var marks: [Double] {
        player.segments.flatMap { seg -> [Double] in
            let now = library.clips.first { $0.id == seg.clip.sourceID }
                ?? library.tape(tape.id)?.clips.first { $0.id == seg.clip.id } ?? seg.clip
            var c = seg.clip
            c.moments = now.moments
            return c.visibleMoments.map { seg.start + $0 - c.inPoint }
        }
    }

    private var marked: Bool {
        guard let clip, let s = player.videoSeconds else { return false }
        return clip.allMoments.contains { abs($0 - s) < 0.75 }
    }

    /// The last few seconds, for AGAIN.
    private var stretch: ClosedRange<Double> {
        let end = max(player.position, min(2, player.duration))
        return max(0, end - 5)...max(end, 0.5)
    }

    private func add(_ c: Clip, to t: Tape) {
        library.append([c.sourceID], to: t.id)
        note = "On \u{201C}\(t.label.isEmpty ? "Untitled tape" : t.label)\u{201D}"
        tick()
    }

    private func reload() {
        guard let c = player.segment?.clip, let now = library.clips.first(where: { $0.id == c.sourceID }), now.look != c.look else { return }
        var t = tape
        for i in t.clips.indices where t.clips[i].sourceID == now.id { t.clips[i].look = now.look }
        let at = player.position
        Task { await player.load(t, library: library, at: at) }
    }

    private func tick() {
        if settings.haptics { UISelectionFeedbackGenerator().selectionChanged() }
    }
}

/// Ballpoint ticks above the slider, one for each marked moment. Tap to go there.
private struct MomentTrack: View {
    let player: LookPlayer
    let moments: [Double]
    let go: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            // The slider's knob travels a little inside its ends.
            let inset: CGFloat = 14, w = max(geo.size.width - inset * 2, 1)
            ForEach(moments, id: \.self) { t in
                Button { go(t) } label: {
                    PenTick(color: Palette.white).frame(width: 11, height: 13)
                        .frame(width: 32, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .position(x: inset + w * CGFloat(t / max(player.duration, 0.1)), y: 13)
                .accessibilityLabel("Marked moment, \(t.counterText)")
            }
        }
        .frame(height: moments.isEmpty ? 0 : 26)
    }
}

/// A quick tick made with a pen.
struct PenTick: View {
    var color = Palette.ink

    var body: some View {
        GeometryReader { g in
            Path { p in
                let w = g.size.width, h = g.size.height
                p.move(to: CGPoint(x: w * 0.05, y: h * 0.55))
                p.addQuadCurve(to: CGPoint(x: w * 0.38, y: h * 0.95), control: CGPoint(x: w * 0.26, y: h * 0.62))
                p.addQuadCurve(to: CGPoint(x: w * 0.98, y: h * 0.04), control: CGPoint(x: w * 0.55, y: h * 0.4))
            }
            .stroke(color.opacity(0.9), style: StrokeStyle(lineWidth: max(1.4, g.size.width * 0.15), lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}
