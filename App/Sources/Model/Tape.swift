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
