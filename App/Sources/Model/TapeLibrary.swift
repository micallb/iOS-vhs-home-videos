import AVFoundation
import Foundation
import Observation

/// Everything you've shot, and the tapes you've made from it. Every clip lives once in
/// the Clips folder; the camera roll and any number of tapes can hold it. A file goes
/// only when nothing holds it any more.
@Observable
final class TapeLibrary {
    /// Every take, oldest first, whatever machine shot it.
    private(set) var clips: [Clip] = []
    /// Tapes made up from clips, newest first.
    private(set) var tapes: [Tape] = []

    /// The last write of the library didn't go through (usually a full phone).
    private(set) var saveFailed = false
    /// Videos found without an entry when the app opened, and put back in the camera.
    private(set) var recovered = 0
    /// Files left behind that don't open as video. They're kept, never deleted.
    private(set) var unreadable = 0
    /// An index file was damaged: it was set aside, and what could be read was kept.
    private(set) var indexWasDamaged = false

    /// Somewhere else to keep everything, for tests.
    static var rootOverride: URL?

    static var root: URL {
        if let rootOverride { return rootOverride }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return docs
    }
    private static var indexURL: URL { root.appendingPathComponent("library.json") }
    private static var clipsURL: URL { root.appendingPathComponent("clips.json") }
    private static var legacyTapes: URL { root.appendingPathComponent("Tapes", isDirectory: true) }

    /// Where every clip's movie file is kept.
    static var clipFolder: URL {
        let dir = root.appendingPathComponent("Clips", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    init() {
        let tapesFile: Stored<Tape> = Self.read(Self.indexURL)
        let clipsFile: Stored<Clip> = Self.read(Self.clipsURL)
        tapes = tapesFile.items
        clips = clipsFile.items
        indexWasDamaged = tapesFile.damaged || clipsFile.damaged
        if clipsFile.damaged {
            // Whatever the tapes still hold goes back in the camera; the rest is found by
            // its files. Never the old migration: that's for libraries without a roll.
            for c in tapes.flatMap(\.clips) where !clips.contains(where: { $0.id == c.sourceID }) {
                var whole = c
                whole.id = c.sourceID
                whole.source = nil
                whole.trimStart = nil
                whole.trimEnd = nil
                clips.append(whole)
            }
            clips.sort { $0.recordedAt < $1.recordedAt }
        }
        if clipsFile.missing {
            migrate()
        } else {
            dropBakedCopies()
        }
        if indexWasDamaged {
            saveClips()
            save()
        }
        strays = findStrays()
    }

    // MARK: Reading, whatever state the files are in

    private struct Stored<T> {
        var items: [T] = []
        var missing = false
        var damaged = false
    }

    /// One entry that may not decode: the others still do.
    private struct Maybe<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    /// Reads an index file entry by entry. If any of it can't be read, the file is first
    /// set aside beside it, so nothing written later can lose what was in it.
    private static func read<T: Decodable>(_ url: URL) -> Stored<T> {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return Stored(missing: true) }
        let data = try? Data(contentsOf: url)
        let list = data.flatMap { try? JSONDecoder().decode([Maybe<T>].self, from: $0) }
        let items = (list ?? []).compactMap(\.value)
        guard let list, items.count == list.count else {
            let name = url.deletingPathExtension().lastPathComponent
            let aside = url.deletingLastPathComponent()
                .appendingPathComponent("\(name)-damaged-\(Int(Date().timeIntervalSince1970)).json")
            if (try? fm.copyItem(at: url, to: aside)) == nil { try? fm.moveItem(at: url, to: aside) }
            return Stored(items: items, damaged: true)
        }
        return Stored(items: items)
    }

    // MARK: Takes that never made it into the index

    /// Video files nothing holds, as they were when the app opened.
    @ObservationIgnored private var strays: [URL] = []

    private func findStrays() -> [URL] {
        let held = heldFiles()
        let all = (try? FileManager.default.contentsOfDirectory(at: Self.clipFolder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.pathExtension == "mov" && !held.contains($0.lastPathComponent) }
    }

    /// Puts back takes that were cut off (the app quit, the phone died): any video in the
    /// folder with no entry gets one. What doesn't open is counted and left alone.
    @MainActor func recoverStrays() async {
        let found = strays
        strays = []
        for url in found {
            let seconds = await Self.playableLength(of: url)
            guard !heldFiles().contains(url.lastPathComponent) else { continue }
            guard let seconds else {
                unreadable += 1
                continue
            }
            var c = TakeNote.load(for: url)?.clip ?? Clip(file: url.lastPathComponent, duration: seconds, recordedAt: Self.date(of: url))
            c.file = url.lastPathComponent
            c.original = url.lastPathComponent
            c.duration = seconds
            c.format = c.format ?? .minidv
            clips.append(c)
            clips.sort { $0.recordedAt < $1.recordedAt }
            if saveClips() { TakeNote.remove(for: url) }
            recovered += 1
        }
    }

    private static func date(of url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? Date()
    }

    /// How long a video file runs, or nil if it doesn't open and play.
    static func playableLength(of url: URL) async -> Double? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let asset = AVURLAsset(url: url)
        guard let tracks = try? await asset.loadTracks(withMediaType: .video), !tracks.isEmpty,
              let d = try? await asset.load(.duration) else { return nil }
        let s = CMTimeGetSeconds(d)
        return s.isFinite && s > 0.05 ? s : nil
    }

    /// For a while each take also wrote a copy with its look baked in. Only the original is
    /// kept now: the look goes on as it plays.
    private func dropBakedCopies() {
        let fm = FileManager.default
        var baked: [String] = []
        func fix(_ c: inout Clip) {
            guard let o = c.original, c.file != o,
                  fm.fileExists(atPath: Self.clipFolder.appendingPathComponent(o).path) else { return }
            baked.append(c.file)
            c.file = o
        }
        for i in clips.indices { fix(&clips[i]) }
        for t in tapes.indices {
            for i in tapes[t].clips.indices { fix(&tapes[t].clips[i]) }
        }
        guard !baked.isEmpty else { return }
        for f in Set(baked) { try? fm.removeItem(at: Self.clipFolder.appendingPathComponent(f)) }
        saveClips()
        save()
    }

    /// Before the camera roll, every take went onto the tape in the camcorder. Those takes
    /// move into the roll; tapes you made stay on the shelf, the pocket camera's memory goes.
    private func migrate() {
        let fm = FileManager.default
        var roll: [Clip] = []
        for tape in tapes {
            for var c in tape.clips {
                let old = Self.legacyTapes.appendingPathComponent(tape.id.uuidString).appendingPathComponent(c.file)
                let new = Self.clipFolder.appendingPathComponent(c.file)
                if fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) {
                    try? fm.moveItem(at: old, to: new)
                }
                c.format = c.format ?? tape.format
                if !roll.contains(where: { $0.id == c.id }) { roll.append(c) }
            }
        }
        clips = roll.sorted { $0.recordedAt < $1.recordedAt }
        tapes.removeAll { $0.format == .pocket || $0.clips.isEmpty }
        saveClips()
        save()
    }

    func tape(_ id: UUID) -> Tape? { tapes.first { $0.id == id } }

    /// The clip's file: the original (or, for takes from before originals, the tape).
    func url(of clip: Clip) -> URL {
        Self.clipFolder.appendingPathComponent(clip.file)
    }

    /// The camera's own full-quality file, if this clip kept one.
    func originalURL(of clip: Clip) -> URL? {
        guard let o = clip.original else { return nil }
        let url = Self.clipFolder.appendingPathComponent(o)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Kept for playback and export, which work on a tape.
    func url(of clip: Clip, on tape: Tape) -> URL {
        let shared = url(of: clip)
        if FileManager.default.fileExists(atPath: shared.path) { return shared }
        return Self.legacyTapes.appendingPathComponent(tape.id.uuidString).appendingPathComponent(clip.file)
    }

    /// The clips shot in one format, oldest first.
    func roll(_ format: TapeFormat) -> [Clip] {
        clips.filter { ($0.format ?? .vhsc) == format }
    }

    /// The roll for one format, as a tape the TV can play.
    func rollTape(_ format: TapeFormat) -> Tape {
        let c = roll(format)
        let seconds = c.reduce(0.0) { $0 + ($1.duration.isFinite ? max($1.duration, 0) : 0) }
        let minutes = max(Int((seconds / 60).rounded(.up)), format.tapeLengths.last ?? 60)
        return Tape(format: format, minutes: minutes, clips: c)
    }

    /// A take has been written: into the roll it goes. False if the index couldn't be
    /// saved; the take is then found again by its file next time.
    @discardableResult
    func add(_ clip: Clip) -> Bool {
        clips.append(clip)
        return saveClips()
    }

    /// The tapes that hold any of these videos, whole or in part.
    func tapes(holding ids: Set<UUID>) -> [Tape] {
        tapes.filter { $0.clips.contains { ids.contains($0.sourceID) } }
    }

    /// Adds videos to the end of a tape, in the order they were shot, skipping any
    /// already on it.
    func append(_ ids: Set<UUID>, to tapeID: UUID) {
        guard var t = tape(tapeID) else { return }
        let on = Set(t.clips.map(\.sourceID))
        let more = clips.filter { ids.contains($0.id) && !on.contains($0.id) }
        guard !more.isEmpty else { return }
        if t.clips.isEmpty, let f = more.first?.format { t.format = f }
        t.clips.append(contentsOf: more)
        t.minutes = t.fittedMinutes
        update(t)
    }

    /// The tape being put together that was last worked on.
    var lastDraft: Tape? {
        let last = UserDefaults.standard.string(forKey: "lastDraft").flatMap(UUID.init(uuidString:))
        return tapes.first { $0.isDraft && $0.id == last } ?? tapes.first(where: \.isDraft)
    }

    private func workedOn(_ t: Tape) {
        if t.isDraft { UserDefaults.standard.set(t.id.uuidString, forKey: "lastDraft") }
    }

    // MARK: Moments

    /// Marks a moment in a video (or takes the mark off, if there's one right there), on
    /// it and on every tape it's on.
    func toggleMoment(_ sourceID: UUID, at seconds: Double) {
        guard seconds.isFinite, seconds >= 0 else { return }
        guard let c = clips.first(where: { $0.id == sourceID })
            ?? tapes.lazy.flatMap(\.clips).first(where: { $0.sourceID == sourceID }) else { return }
        var m = c.allMoments
        if let i = m.firstIndex(where: { abs($0 - seconds) < 0.75 }) { m.remove(at: i) } else { m.append(seconds) }
        m.sort()
        edit(sourceID) { $0.moments = m.isEmpty ? nil : m }
    }

    // MARK: Where a tape was left

    /// Seconds into the tape where it was last stopped, as a real one would stay wound.
    func position(of id: UUID) -> Double {
        let p = UserDefaults.standard.double(forKey: "wound.\(id.uuidString)")
        guard let t = tape(id), p.isFinite, p > 0, p < t.running - 1 else { return 0 }
        return p
    }

    func leave(_ id: UUID, at seconds: Double) {
        guard let t = tape(id) else { return }
        let done = !seconds.isFinite || seconds < 1 || seconds > t.running - 1
        if done { UserDefaults.standard.removeObject(forKey: "wound.\(id.uuidString)") }
        else { UserDefaults.standard.set(seconds, forKey: "wound.\(id.uuidString)") }
    }

    /// Takes clips out of the camera roll. Their files stay while a tape still has them.
    func deleteClips(_ ids: Set<UUID>) {
        let gone = clips.filter { ids.contains($0.id) }
        clips.removeAll { ids.contains($0.id) }
        saveClips()
        removeUnheld(gone)
    }

    /// A new tape to put together, with these clips on it in the order they were shot.
    /// It's saved as it goes and sits with the work in progress until it's finished.
    func newDraft(with ids: Set<UUID>, format fallback: TapeFormat) -> Tape {
        let chosen = clips.filter { ids.contains($0.id) }
        let f = chosen.first?.format ?? fallback
        var t = Tape(format: f, minutes: f.tapeLengths.first ?? 60, label: Self.label(for: chosen), clips: chosen,
                     shell: Int.random(in: 0..<(f == .pocket ? 1 : 4)), draft: true)
        t.minutes = t.fittedMinutes
        tapes.insert(t, at: 0)
        save()
        workedOn(t)
        return t
    }

    /// Takes a finished tape to the shelf. Longer than its format's longest cassette, it
    /// goes onto as many as it takes, in order, each the shortest length that holds its part.
    @discardableResult
    func finish(_ id: UUID) -> [Tape] {
        guard let i = tapes.firstIndex(where: { $0.id == id }) else { return [] }
        var t = tapes[i]
        t.draft = nil
        let longest = Double(t.format.tapeLengths.last ?? 60) * 60
        var parts: [[Clip]] = []
        var current: [Clip] = []
        var used = 0.0
        for c in t.clips {
            if !current.isEmpty, used + c.length > longest {
                parts.append(current)
                current = []
                used = 0
            }
            current.append(c)
            used += c.length
        }
        if !current.isEmpty { parts.append(current) }
        guard parts.count > 1 else {
            t.minutes = t.fittedMinutes
            tapes[i] = t
            save()
            return [t]
        }
        var made: [Tape] = []
        for (n, part) in parts.enumerated() {
            var piece = t
            if n > 0 {
                piece.id = UUID()
                piece.shell = Int.random(in: 0..<(t.format == .pocket ? 1 : 4))
            }
            piece.clips = part
            piece.label = t.label.isEmpty ? "" : "\(t.label) (\(n + 1))"
            piece.minutes = piece.fittedMinutes
            made.append(piece)
        }
        tapes.replaceSubrange(i...i, with: made)
        save()
        return made
    }

    /// What you'd write on the label: when it was shot.
    private static func label(for clips: [Clip]) -> String {
        guard let first = clips.first?.recordedAt, let last = clips.last?.recordedAt else { return "" }
        let f = DateFormatter()
        let cal = Calendar.current
        if cal.isDate(first, inSameDayAs: last) {
            f.dateFormat = "MMM d yyyy"
            return f.string(from: first)
        }
        if cal.isDate(first, equalTo: last, toGranularity: .month) {
            f.dateFormat = "MMM d"
            let a = f.string(from: first)
            f.dateFormat = "d yyyy"
            return a + "\u{2013}" + f.string(from: last)
        }
        f.dateFormat = "MMM yyyy"
        let a = f.string(from: first), b = f.string(from: last)
        return a == b ? a : a + "\u{2013}" + b
    }

    func update(_ t: Tape) {
        guard let i = tapes.firstIndex(where: { $0.id == t.id }) else { return }
        tapes[i] = t
        save()
        workedOn(t)
    }

    /// The tape comes off the shelf. Clips still in the roll stay.
    func delete(_ id: UUID) {
        guard let t = tape(id) else { return }
        tapes.removeAll { $0.id == id }
        UserDefaults.standard.removeObject(forKey: "wound.\(id.uuidString)")
        save()
        removeUnheld(t.clips)
        try? FileManager.default.removeItem(at: Self.legacyTapes.appendingPathComponent(id.uuidString))
    }

    /// Every file the roll or a tape needs.
    private func heldFiles() -> Set<String> {
        var held = Set<String>()
        for c in clips { held.insert(c.file); if let o = c.original { held.insert(o) } }
        for t in tapes {
            for c in t.clips { held.insert(c.file); if let o = c.original { held.insert(o) } }
        }
        return held
    }

    /// Deletes the files of these clips that neither the roll nor any tape holds.
    private func removeUnheld(_ candidates: [Clip]) {
        // If the index that lets go of them couldn't be written, the files stay.
        guard !saveFailed else { return }
        let held = heldFiles()
        let fm = FileManager.default
        for c in candidates {
            if !held.contains(c.file) {
                try? fm.removeItem(at: Self.clipFolder.appendingPathComponent(c.file))
            }
            if let o = c.original, !held.contains(o) {
                let url = Self.clipFolder.appendingPathComponent(o)
                try? fm.removeItem(at: url)
                try? fm.removeItem(at: TakeLog.url(for: url))
            }
        }
    }

    // MARK: Looks

    /// Gives these clips a new look, straight away: nothing is made, the look goes on as
    /// they play. Takes from before originals keep the look they were shot with.
    func changeLook(_ ids: [UUID], to look: ClipLook) {
        let look = ClipLook(format: look.format, tweaks: look.tweaks.safe)
        for id in ids {
            guard let c = clips.first(where: { $0.id == id })
                ?? tapes.lazy.flatMap(\.clips).first(where: { $0.sourceID == id }), c.original != nil else { continue }
            edit(id) { $0.look = look }
        }
    }

    /// Changes a video everywhere it is: the roll, and every tape scene made from it.
    private func edit(_ sourceID: UUID, _ change: (inout Clip) -> Void) {
        for i in clips.indices where clips[i].id == sourceID { change(&clips[i]) }
        for t in tapes.indices {
            for i in tapes[t].clips.indices where tapes[t].clips[i].sourceID == sourceID { change(&tapes[t].clips[i]) }
        }
        saveClips()
        save()
    }

    @discardableResult
    func save() -> Bool { write(tapes, to: Self.indexURL) }

    @discardableResult
    private func saveClips() -> Bool { write(clips, to: Self.clipsURL) }

    private func write<T: Encodable>(_ value: T, to url: URL) -> Bool {
        do {
            try JSONEncoder().encode(value).write(to: url, options: .atomic)
            if saveFailed { saveFailed = false }
            return true
        } catch {
            saveFailed = true
            return false
        }
    }

    /// What all the videos take up, in bytes.
    static func usedSpace() -> Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: clipFolder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
    }

    /// Room left on the phone for more video, in bytes (nil if it can't be told).
    static var freeSpace: Int64? {
        let values = try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }
}

/// Written beside a take when it starts, so one that's cut off can still be put back as
/// it was: when, on what, and with which look. Removed once the take is in the index.
struct TakeNote: Codable {
    var clip: Clip

    static func url(for original: URL) -> URL {
        original.deletingPathExtension().appendingPathExtension("take")
    }

    static func load(for original: URL) -> TakeNote? {
        guard let data = try? Data(contentsOf: url(for: original)) else { return nil }
        return try? JSONDecoder().decode(TakeNote.self, from: data)
    }

    func write(for original: URL) {
        try? JSONEncoder().encode(self).write(to: Self.url(for: original), options: .atomic)
    }

    static func remove(for original: URL) {
        try? FileManager.default.removeItem(at: url(for: original))
    }
}
