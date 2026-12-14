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

    var capacity: Double { Double(max(minutes, 1)) * 60 }
    var used: Double {
        let t = clips.reduce(0) { $0 + ($1.duration.isFinite ? max($1.duration, 0) : 0) }
        return min(t, capacity)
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
