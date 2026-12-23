import SwiftUI
import UIKit

/// What's being saved out: a whole tape, or some videos.
struct ExportRequest: Identifiable {
    let id = UUID()
    let title: String
    let tape: Tape
    /// One movie of everything in order; otherwise each video is its own file.
    let joined: Bool

    static func tape(_ t: Tape) -> ExportRequest {
        ExportRequest(title: t.label.isEmpty ? "Untitled tape" : t.label, tape: t, joined: true)
    }

    static func scenes(_ clips: [Clip], on tape: Tape? = nil) -> ExportRequest {
        let f = clips.first?.format ?? .vhsc
        let title = clips.count == 1
            ? (clips.first?.recordedAt.formatted(date: .abbreviated, time: .shortened) ?? "Video") : "\(clips.count) videos"
        var t = tape ?? Tape(format: f, minutes: 60)
        t.clips = clips
        return ExportRequest(title: title, tape: t, joined: false)
    }
}

/// Makes the files and saves or shares them, with how far it's got.
@MainActor @Observable
final class ExportJob {
    enum What { case look, originals }
    enum Where { case photos, share }
    enum State: Equatable { case ready, working, saved, stopped, failed(String) }

    private(set) var state: State = .ready
    private(set) var progress = 0.0
    /// Files waiting for the share sheet.
    var sharing: ShareFiles?
    private(set) var last: (What, Where)?
    @ObservationIgnored private var stop = StopFlag()
    @ObservationIgnored private var leftovers: [URL] = []

    func run(_ what: What, _ to: Where, _ r: ExportRequest, library: TapeLibrary) {
        guard state != .working else { return }
        state = .working
        progress = 0
        last = (what, to)
        let stop = StopFlag()
        self.stop = stop
        UIApplication.shared.isIdleTimerDisabled = true
        Task {
            defer { UIApplication.shared.isIdleTimerDisabled = false }
            do {
                let files = try await make(what, r, library: library, stop: stop)
                guard !stop.isSet else { throw MovieMaker.Failure.cancelled }
                switch to {
                case .photos:
                    try await PhotosExport.save(files)
                    clean()
                    state = .saved
                case .share:
                    sharing = ShareFiles(urls: named(files, r))
                    state = .ready
                }
            } catch {
                clean()
                state = stop.isSet ? .stopped : .failed(Self.words(for: error))
            }
        }
    }

    func cancel() { stop.set() }

    /// Throws away the copies made (never an original).
    func clean() {
        leftovers.forEach { try? FileManager.default.removeItem(at: $0) }
        leftovers = []
    }

    private func make(_ what: What, _ r: ExportRequest, library: TapeLibrary, stop: StopFlag) async throws -> [MovieMaker.Made] {
        let report: (Double) -> Void = { p in Task { @MainActor [weak self] in self?.progress = p } }
        if what == .look, r.joined {
            let m = try await MovieMaker.movie(of: r.tape, library: library, stop: stop, progress: report)
            if m.temporary { leftovers.append(m.url) }
            return [m]
        }
        var out: [MovieMaker.Made] = []
        if what == .originals {
            // A split video is still one original.
            var seen = Set<UUID>()
            for c in r.tape.clips where library.originalURL(of: c) != nil && seen.insert(c.sourceID).inserted {
                out.append(try MovieMaker.original(of: c, library: library))
            }
        } else {
            let n = Double(max(r.tape.clips.count, 1))
            for (i, c) in r.tape.clips.enumerated() {
                let m = try await MovieMaker.scene(c, on: r.tape, library: library, stop: stop) { report((Double(i) + $0) / n) }
                if m.temporary { leftovers.append(m.url) }
                out.append(m)
            }
        }
        guard !out.isEmpty else { throw MovieMaker.Failure.missing }
        return out
    }

    /// The same files under names worth sending. A link to the file where possible, so an
    /// original goes out byte for byte.
    private func named(_ files: [MovieMaker.Made], _ r: ExportRequest) -> [URL] {
        let fm = FileManager.default
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH.mm"
        let label = r.tape.label.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>\n")).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        return files.enumerated().map { i, file in
            var name = f.string(from: file.date)
            if r.joined, files.count == 1, !label.isEmpty { name = label }
            if files.count > 1 { name += " (\(i + 1))" }
            let dir = fm.temporaryDirectory.appendingPathComponent("made-" + UUID().uuidString, isDirectory: true)
            let to = dir.appendingPathComponent(name + ".mov")
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            leftovers.append(dir)
            if (try? fm.linkItem(at: file.url, to: to)) != nil || (try? fm.copyItem(at: file.url, to: to)) != nil { return to }
            return file.url
        }
    }

    private static func words(for error: Error) -> String {
        switch error as? MovieMaker.Failure {
        case .missing: return "Some of the video files aren't on this iPhone any more."
        case .noRoom: return "There isn't enough space on this iPhone to make the movie. Free some up and try again."
        case .denied: return "Homegrain isn't allowed to add to your photo library. You can allow it in Settings › Privacy › Photos."
        default: return "The movie couldn't be finished. Keep Homegrain open while it's being made, then try again."
        }
    }
}

struct ShareFiles: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// The system's share sheet.
struct ShareSheet: UIViewControllerRepresentable {
    let urls: [URL]
    let done: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let v = UIActivityViewController(activityItems: urls, applicationActivities: nil)
        v.completionWithItemsHandler = { _, _, _, _ in done() }
        return v
    }

    func updateUIViewController(_ v: UIActivityViewController, context: Context) {}
}

/// Two ways out: a movie with the look on it, or the camera's originals.
struct ExportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(TapeLibrary.self) private var library
    @Environment(AppSettings.self) private var settings
    let request: ExportRequest
    @State private var job = ExportJob()

    private var tape: Tape { request.tape }
    private var originals: Int {
        Set(tape.clips.filter { library.originalURL(of: $0) != nil }.map(\.sourceID)).count
    }

    var body: some View {
        NavigationStack {
            List {
                switch job.state {
                case .working: working
                case .failed(let why): trouble(why)
                default: choices
                }
            }
            .navigationTitle(request.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.disabled(job.state == .working)
                }
            }
        }
        .interactiveDismissDisabled(job.state == .working)
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
        .sheet(item: Binding(get: { job.sharing }, set: { if $0 == nil { job.sharing = nil; job.clean() } })) { s in
            ShareSheet(urls: s.urls) { job.sharing = nil }
        }
        .onChange(of: job.state) { _, s in
            guard settings.haptics else { return }
            if s == .saved { UINotificationFeedbackGenerator().notificationOccurred(.success) }
            if case .failed = s { UINotificationFeedbackGenerator().notificationOccurred(.error) }
        }
        .onDisappear {
            job.cancel()
            if job.state != .working { job.clean() }
        }
    }

    @ViewBuilder private var choices: some View {
        if job.state == .saved {
            Label("Saved to Photos", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        }
        Section {
            buttons(.look)
        } header: {
            Text(request.joined ? "One movie, with its look" : tape.clips.count == 1 ? "The video, with its look" : "Each video, with its look")
        } footer: {
            Text(lookDetail)
        }
        if originals > 0 {
            Section {
                buttons(.originals)
            } header: {
                Text(originals == 1 ? "The original" : "\(originals) original videos")
            } footer: {
                Text("What the camera recorded, whole and untouched, at full quality.")
            }
        }
    }

    private var lookDetail: String {
        var parts = [tape.running.counterText]
        if request.joined { parts.append(tape.clips.count == 1 ? "1 scene" : "\(tape.clips.count) scenes in order") }
        let stamped = tape.clips.contains { $0.currentLook.format != nil && $0.currentLook.tweaks.stamp }
        parts.append(stamped ? "date in the corner" : "no date in the corner")
        return parts.joined(separator: " \u{00B7} ") + ". Plays anywhere."
    }

    @ViewBuilder private func buttons(_ what: ExportJob.What) -> some View {
        Button { job.run(what, .photos, request, library: library) } label: {
            Label("Save to Photos", systemImage: "square.and.arrow.down")
        }
        Button { job.run(what, .share, request, library: library) } label: {
            Label("Share\u{2026}", systemImage: "square.and.arrow.up")
        }
    }

    @ViewBuilder private var working: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(job.last?.0 == .originals ? "Getting the originals\u{2026}" : "Making the movie\u{2026}")
                ProgressView(value: max(0, min(job.progress, 1)))
                    .tint(Palette.amber)
                    .accessibilityValue("\(Int(job.progress * 100)) percent")
            }
            .padding(.vertical, 6)
            Button("Cancel", role: .cancel) { job.cancel() }
        } footer: {
            Text("Keep Homegrain open until it's done.")
        }
    }

    @ViewBuilder private func trouble(_ why: String) -> some View {
        Section {
            Label(why, systemImage: "exclamationmark.triangle.fill")
            if let last = job.last {
                Button("Try Again") { job.run(last.0, last.1, request, library: library) }
            }
        }
        choices
    }
}
