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
        } else {
            migrate()
        }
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

    func url(of clip: Clip) -> URL {
        Self.clipFolder.appendingPathComponent(clip.file)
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

    /// Dubs the chosen clips onto tapes, in the order they were shot: each format onto its
    /// own cassettes, as many as it takes, each the shortest usual length it fits on.
    @discardableResult
    func makeTapes(from ids: Set<UUID>) -> [Tape] {
        let chosen = clips.filter { ids.contains($0.id) }
        var made: [Tape] = []
        for format in TapeFormat.allCases {
            let group = chosen.filter { ($0.format ?? .vhsc) == format }
            guard !group.isEmpty else { continue }
            let longest = Double(format.tapeLengths.last ?? 60) * 60
            var current: [Clip] = []
            var used = 0.0
            func finish() {
                guard !current.isEmpty else { return }
                made.append(Self.cassette(format, current, seconds: used))
                current = []
                used = 0
            }
            for c in group {
                let d = c.duration.isFinite ? max(c.duration, 0) : 0
                if !current.isEmpty, used + d > longest { finish() }
                current.append(c)
                used += d
            }
            finish()
        }
        guard !made.isEmpty else { return [] }
        tapes.insert(contentsOf: made.reversed(), at: 0)
        save()
        return made
    }

    private static func cassette(_ format: TapeFormat, _ clips: [Clip], seconds: Double) -> Tape {
        let needed = Int((seconds / 60).rounded(.up))
        let minutes = format.tapeLengths.first { $0 >= needed } ?? max(needed, format.tapeLengths.last ?? 60)
        let shells = format == .pocket ? 1 : 4
        return Tape(format: format, minutes: max(minutes, 1), label: label(for: clips), clips: clips,
                    shell: Int.random(in: 0..<shells))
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
        var held = Set(clips.map(\.file))
        for t in tapes { held.formUnion(t.clips.map(\.file)) }
        for c in candidates where !held.contains(c.file) {
            try? FileManager.default.removeItem(at: url(of: c))
        }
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
