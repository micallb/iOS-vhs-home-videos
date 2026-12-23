import SwiftUI
import UIKit

/// The two halves of what you've got: everything you've shot, and the tapes made from it.
enum LibrarySection: String, CaseIterable, Identifiable {
    case recents, tapes
    var id: String { rawValue }
    var name: String { self == .recents ? "Recents" : "Tapes" }
}

/// Everything you've shot and the tapes you've made, one tap from the camera and one back.
struct LibraryView: View {
    @Environment(Camcorder.self) private var cam
    @Environment(TapeLibrary.self) private var library
    /// Back to the camera; nil when the camera is already beside it (the opened Duo).
    var camera: (() -> Void)?

    var body: some View {
        @Bindable var c = cam
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if let camera {
                    Button(action: camera) { Label("CAMERA", systemImage: "chevron.left") }
                        .buttonStyle(PlateButton())
                        .accessibilityLabel("Back to the camera")
                }
                Picker("Show", selection: $c.section) {
                    ForEach(LibrarySection.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            .padding(.horizontal, 12)
            .padding(.top, camera == nil ? 10 : 16)
            .padding(.bottom, 6)
            LibraryNotice()
            switch cam.section {
            case .recents: RecentsView()
            case .tapes: TapesView()
            }
        }
        .background {
            if cam.section == .tapes { ShelfBack().ignoresSafeArea() } else { Palette.charcoal.ignoresSafeArea() }
        }
        .environment(\.colorScheme, .dark)
    }
}

/// Something about the library worth knowing: it couldn't be saved, or a cut-off take was
/// put back.
private struct LibraryNotice: View {
    @Environment(TapeLibrary.self) private var library
    @State private var dismissed = false

    private var text: String? {
        if library.saveFailed { return "The library couldn't be saved. This iPhone may be full: free up some space, then make any change to save again." }
        if dismissed { return nil }
        if library.indexWasDamaged { return "The library's list was damaged. Everything that could be read is here, and the old list was kept." }
        if library.recovered > 0 {
            return library.recovered == 1 ? "A video that was cut off has been put back in Recents."
                : "\(library.recovered) videos that were cut off have been put back in Recents."
        }
        return nil
    }

    var body: some View {
        if let text {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: library.saveFailed ? "exclamationmark.triangle.fill" : "info.circle.fill")
                    .foregroundStyle(library.saveFailed ? Palette.record : Palette.ink)
                Text(text).font(.footnote).foregroundStyle(.black.opacity(0.8)).frame(maxWidth: .infinity, alignment: .leading)
                if !library.saveFailed {
                    Button { dismissed = true } label: { Image(systemName: "xmark").foregroundStyle(Palette.pencil).frame(width: 30, height: 30) }
                        .accessibilityLabel("Dismiss")
                }
            }
            .padding(10)
            .background(Paper())
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
    }
}

/// Clips whose look is being chosen.
struct LookRequest: Identifiable {
    let id = UUID()
    let clips: [Clip]
}

/// A tape open in the tape editor.
struct EditTape: Identifiable {
    let id: UUID
}

/// Everything you've shot, day by day. Nothing here needs to be on a tape.
struct RecentsView: View {
    @Environment(TapeLibrary.self) private var library
    @Environment(Camcorder.self) private var cam
    @Environment(AppSettings.self) private var settings
    @State private var choosing = false
    @State private var chosen: Set<UUID> = []
    @State private var only: TapeFormat?
    @State private var playing: PlayRequest?
    @State private var looking: LookRequest?
    @State private var export: ExportRequest?
    @State private var building: EditTape?
    @State private var deleting: Set<UUID>?
    @State private var asking = false
    @State private var problem: String?

    private var formats: [TapeFormat] { TapeFormat.allCases.filter { f in library.clips.contains { ($0.format ?? .vhsc) == f } } }
    private var shown: [Clip] {
        guard let only, formats.contains(only) else { return library.clips }
        return library.roll(only)
    }
    private var picked: [Clip] { library.clips.filter { chosen.contains($0.id) } }

    var body: some View {
        ScrollView {
            if library.clips.isEmpty {
                empty
            } else {
                HStack(spacing: 6) {
                    if formats.count > 1 {
                        Menu {
                            Picker("Show", selection: $only) {
                                Text("Everything").tag(TapeFormat?.none)
                                ForEach(formats) { Text($0.legend).tag(TapeFormat?.some($0)) }
                            }
                        } label: {
                            Label(only?.legend ?? "EVERYTHING", systemImage: "line.3.horizontal.decrease")
                        }
                        .accessibilityLabel("Show \(only?.legend ?? "everything")")
                    }
                    Spacer()
                    Button(choosing ? "DONE" : "CHOOSE") {
                        choosing.toggle()
                        chosen = []
                    }
                }
                .buttonStyle(PlateButton())
                .padding(.horizontal, 16)
                ClipGrid(clips: shown, selection: $chosen, choosing: choosing, watch: watch) { c in AnyView(menu(c)) }
                    .padding(.bottom, choosing ? 110 : 24)
            }
        }
        .overlay(alignment: .bottom) {
            if choosing, !chosen.isEmpty { actions.transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .animation(UIAccessibility.isReduceMotionEnabled ? nil : .spring(response: 0.3, dampingFraction: 0.9), value: chosen.isEmpty)
        .onChange(of: library.clips) { _, clips in chosen.formIntersection(Set(clips.map(\.id))) }
        .fullScreenCover(item: $playing) { PlaybackView(request: $0) }
        .fullScreenCover(item: $building) { TapeEditor(tapeID: $0.id) }
        .sheet(item: $looking) { LookEditor(clips: $0.clips) }
        .sheet(item: $export) { ExportSheet(request: $0) }
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let ids = deleting { library.deleteClips(ids) }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: {
            Text(deleteDetail)
        }
        .confirmationDialog("Put on a tape", isPresented: $asking, titleVisibility: .visible) {
            Button("New Tape") { makeTape() }
            ForEach(library.tapes.filter(\.isDraft).prefix(4)) { t in
                Button("Add to \u{201C}\(t.label.isEmpty ? "Untitled tape" : t.label)\u{201D}") {
                    library.append(chosen, to: t.id)
                    finish(opening: t.id)
                }
            }
        }
        .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Text("Nothing filmed yet").font(.title3.weight(.semibold)).foregroundStyle(Palette.white)
            Text("Press START/STOP on the camera. Every video you shoot lands here.")
                .font(.callout).foregroundStyle(.white.opacity(0.65)).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 40)
        .padding(.top, 90)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func menu(_ c: Clip) -> some View {
        Button { watch(c) } label: { Label("Watch", systemImage: "play.fill") }
        Button { play([c]) } label: { Label("Watch on the Television", systemImage: "tv") }
        if let d = library.lastDraft, !d.clips.contains(where: { $0.sourceID == c.id }) {
            Button { library.append([c.id], to: d.id) } label: {
                Label("Add to \u{201C}\(d.label.isEmpty ? "Untitled tape" : d.label)\u{201D}", systemImage: "plus")
            }
        }
        Button { chosen = [c.id]; makeTape() } label: { Label("New Tape", systemImage: "recordingtape") }
        if c.original != nil {
            Button { looking = LookRequest(clips: [c]) } label: { Label("Change Look", systemImage: "camera.filters") }
        }
        Button { export = .scenes([c]) } label: { Label("Save or Share", systemImage: "square.and.arrow.up") }
        Button(role: .destructive) { deleting = [c.id] } label: { Label("Delete", systemImage: "trash") }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            RubberButton(legend: "TAPE", lit: nil) {
                click()
                if library.lastDraft == nil { makeTape() } else { asking = true }
            }
            RubberButton(legend: "PLAY", lit: nil) { click(); play(picked) }
                .disabled(cam.recording || cam.finishing)
            RubberButton(legend: "LOOK", lit: nil) {
                click()
                let can = picked.filter { $0.original != nil }
                if can.isEmpty {
                    problem = "These were shot before Homegrain kept originals, so their look can't be changed."
                } else {
                    looking = LookRequest(clips: can)
                }
            }
            RubberButton(legend: "SAVE", lit: nil) { click(); export = .scenes(picked) }
            RubberButton(legend: "DELETE", lit: nil) { click(); deleting = chosen }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(MouldedPlastic().clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
        .padding(.bottom, 14)
    }

    private func watch(_ c: Clip) {
        guard !cam.recording, !cam.finishing else { return }
        playing = PlayRequest(tape: Tape(format: c.format ?? .vhsc, minutes: 60, clips: [c]), television: false)
    }

    /// Straight onto the TV, in the order they were shot.
    private func play(_ clips: [Clip]) {
        guard !clips.isEmpty, !cam.recording, !cam.finishing else { return }
        playing = PlayRequest(tape: Tape(format: clips.first?.format ?? cam.format, minutes: 60, clips: clips), television: true)
    }

    private func makeTape() {
        let t = library.newDraft(with: chosen, format: cam.format)
        finish(opening: t.id)
    }

    private func finish(opening id: UUID) {
        chosen = []
        choosing = false
        building = EditTape(id: id)
    }

    private var deleteTitle: String {
        let n = deleting?.count ?? 0
        return n == 1 ? "Delete this video?" : "Delete \(n) videos?"
    }

    private var deleteDetail: String {
        let on = library.tapes(holding: deleting ?? [])
        guard !on.isEmpty else { return "The original goes too. This can't be undone." }
        let names = on.prefix(3).map { $0.label.isEmpty ? "an untitled tape" : "\u{201C}\($0.label)\u{201D}" }.joined(separator: ", ")
        let more = on.count > 3 ? " and \(on.count - 3) more" : ""
        return "Scenes on \(names)\(more) stay on the tape. Anything not on a tape is gone for good."
    }

    private func click() {
        if settings.haptics { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.8) }
    }
}
