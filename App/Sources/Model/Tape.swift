import Foundation

/// One REC-to-STBY stretch on a tape: a movie file in the tape's folder.
struct Clip: Codable, Identifiable, Hashable {
    var id = UUID()
    /// File name inside the tape's folder.
    var file: String
    var duration: Double
    var recordedAt: Date
}

/// A cassette (or, for the pocket camera, its built-in memory).
struct Tape: Codable, Identifiable, Hashable {
    var id = UUID()
    var format: TapeFormat
    /// 30, 60 or 90 minutes.
    var minutes: Int
    var label: String = ""
    var clips: [Clip] = []
    var created = Date()
    /// Which shell colour this cassette came in.
    var shell: Int = 0

    static let lengths = [30, 60, 90]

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
