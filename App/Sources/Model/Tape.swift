import Foundation

/// One REC-to-STBY stretch: a movie file in the Clips folder.
struct Clip: Codable, Identifiable, Hashable {
    var id = UUID()
    /// File name inside the Clips folder.
    var file: String
    var duration: Double
    var recordedAt: Date
    /// The format it was shot in, and on which machine.
    var format: TapeFormat?
    var machine: String?
    /// The camera's own picture and sound, full quality, in the Clips folder (takes from
    /// before originals were kept have none).
    var original: String?
    /// The look `file` was made with. nil on older takes: the format's, as it was.
    var look: ClipLook?

    /// The look as it stands, whether stored or not.
    var currentLook: ClipLook { look ?? ClipLook(format: format ?? .vhsc) }
    /// Shown and played as the original: no look at all.
    var showsOriginal: Bool { original != nil && look != nil && look?.format == nil }

    /// Where the scene starts and ends on a tape, in seconds into the take (nil: the ends).
    var trimStart: Double?
    var trimEnd: Double?

    private var whole: Double { duration.isFinite ? max(duration, 0) : 0 }
    var inPoint: Double {
        guard let t = trimStart, t.isFinite else { return 0 }
        return max(0, min(t, whole))
    }
    var outPoint: Double {
        guard let t = trimEnd, t.isFinite else { return whole }
        return max(inPoint, min(t, whole))
    }
    /// How long it runs on the tape, trims and all.
    var length: Double { max(outPoint - inPoint, 0) }
    var isTrimmed: Bool { inPoint > 0.01 || outPoint < whole - 0.01 }

    /// Set on a scene cut out of a video on a tape: the video in the camera it came from.
    /// (A split scene needs its own id, but shares its video's file, look and moments.)
    var source: UUID?
    var sourceID: UUID { source ?? id }

    /// Moments marked while watching, in seconds into the video itself: trimming, splitting
    /// or moving a scene never shifts them.
    var moments: [Double]?
    /// Every mark, in order.
    var allMoments: [Double] { (moments ?? []).filter { $0.isFinite && $0 >= 0 && $0 <= whole }.sorted() }
    /// The marks inside what plays of this scene.
    var visibleMoments: [Double] { allMoments.filter { $0 >= inPoint - 0.001 && $0 <= outPoint + 0.001 } }
    /// Marks kept, but trimmed off this scene.
    var hiddenMoments: Int { allMoments.count - visibleMoments.count }
}

/// A cassette made up from clips (for the pocket camera, a memory card).
struct Tape: Codable, Identifiable, Hashable {
    var id = UUID()
    var format: TapeFormat
    /// The length printed on it: one of its format's usual lengths.
    var minutes: Int
    var label: String = ""
    var clips: [Clip] = []
    var created = Date()
    /// Which shell colour this cassette came in.
    var shell: Int = 0
    /// Still being put together: saved as it goes, not yet on the shelf.
    var draft: Bool?
    var isDraft: Bool { draft == true }

    var capacity: Double { Double(max(minutes, 1)) * 60 }
    /// Everything on it, trims and all.
    var running: Double { clips.reduce(0) { $0 + $1.length } }
    var used: Double { min(running, capacity) }
    /// The shortest of its format's usual lengths it fits on, in minutes (or the whole
    /// minutes it runs, when it's longer than the longest).
    var fittedMinutes: Int {
        let needed = Int((running / 60).rounded(.up))
        return format.tapeLengths.first { $0 >= needed } ?? max(needed, format.tapeLengths.last ?? 60)
    }
    /// How many of its format's longest cassettes it takes.
    var cassettesNeeded: Int {
        let longest = Double(format.tapeLengths.last ?? 60) * 60
        guard longest > 0, running.isFinite else { return 1 }
        return max(1, Int((running / longest).rounded(.up)))
    }
    /// Where a scene starts, in seconds into the tape.
    func start(of id: UUID) -> Double? {
        guard let i = clips.firstIndex(where: { $0.id == id }) else { return nil }
        return clips[..<i].reduce(0) { $0 + $1.length }
    }
    /// The scene playing at `t`, and how far into its video that is.
    func scene(at t: Double) -> (index: Int, seconds: Double)? {
        guard t.isFinite else { return nil }
        var start = 0.0
        for (i, c) in clips.enumerated() {
            if t < start + c.length || i == clips.count - 1 {
                return (i, min(c.inPoint + max(t - start, 0), c.outPoint))
            }
            start += c.length
        }
        return nil
    }

    /// The shortest a scene can be cut to, in seconds.
    static let shortest = 0.5

    /// Cuts a scene in two at `seconds` into its video. Nothing is removed: both halves
    /// play the same file. False when either half would be too short.
    mutating func split(_ id: UUID, at seconds: Double) -> Bool {
        guard seconds.isFinite, let i = clips.firstIndex(where: { $0.id == id }) else { return false }
        let c = clips[i]
        guard seconds - c.inPoint >= Self.shortest, c.outPoint - seconds >= Self.shortest else { return false }
        var second = c
        second.id = UUID()
        second.source = c.sourceID
        second.trimStart = seconds
        clips[i].trimEnd = seconds
        clips.insert(second, at: i + 1)
        return true
    }

    /// Moves a scene one place (or to either end), for when dragging isn't an option.
    mutating func move(_ id: UUID, to index: Int) {
        guard let i = clips.firstIndex(where: { $0.id == id }) else { return }
        let c = clips.remove(at: i)
        clips.insert(c, at: max(0, min(index, clips.count)))
    }

    /// When its scenes were shot, first to last.
    var shot: ClosedRange<Date>? {
        guard let a = clips.map(\.recordedAt).min(), let b = clips.map(\.recordedAt).max() else { return nil }
        return a...b
    }

    var remaining: Double { max(capacity - used, 0) }
    var isFull: Bool { remaining < 1 }
}

extension Double {
    /// Tape counter style: 0:12:34.
    var counterText: String {
        let s = isFinite ? max(Int(self), 0) : 0
        return String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
    }
}
