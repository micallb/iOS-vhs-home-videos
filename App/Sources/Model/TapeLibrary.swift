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

    static var root: URL {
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
        if let data = try? Data(contentsOf: Self.indexURL),
           let list = try? JSONDecoder().decode([Tape].self, from: data) {
            tapes = list
        }
        if let data = try? Data(contentsOf: Self.clipsURL),
           let list = try? JSONDecoder().decode([Clip].self, from: data) {
            clips = list
            dropBakedCopies()
        } else {
            migrate()
        }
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

    /// A take has been written: into the roll it goes.
    func add(_ clip: Clip) {
        clips.append(clip)
        saveClips()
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
    }

    /// The tape comes off the shelf. Clips still in the roll stay.
    func delete(_ id: UUID) {
        guard let t = tape(id) else { return }
        tapes.removeAll { $0.id == id }
        save()
        removeUnheld(t.clips)
        try? FileManager.default.removeItem(at: Self.legacyTapes.appendingPathComponent(id.uuidString))
    }

    /// Deletes the files of these clips that neither the roll nor any tape holds.
    private func removeUnheld(_ candidates: [Clip]) {
        var held = Set<String>()
        for c in clips { held.insert(c.file); if let o = c.original { held.insert(o) } }
        for t in tapes {
            for c in t.clips { held.insert(c.file); if let o = c.original { held.insert(o) } }
        }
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
            guard let c = clips.first(where: { $0.id == id }), c.original != nil else { continue }
            setLook(id, look)
        }
    }

    /// Puts a clip's new look on it everywhere it is, the roll and every tape.
    private func setLook(_ id: UUID, _ look: ClipLook) {
        for i in clips.indices where clips[i].id == id { clips[i].look = look }
        for t in tapes.indices {
            for i in tapes[t].clips.indices where tapes[t].clips[i].id == id { tapes[t].clips[i].look = look }
        }
        saveClips()
        save()
    }

    func save() {
        guard let data = try? JSONEncoder().encode(tapes) else { return }
        try? data.write(to: Self.indexURL, options: .atomic)
    }

    private func saveClips() {
        guard let data = try? JSONEncoder().encode(clips) else { return }
        try? data.write(to: Self.clipsURL, options: .atomic)
    }

    /// Room left on the phone for more video, in bytes (nil if it can't be told).
    static var freeSpace: Int64? {
        let values = try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }
}

