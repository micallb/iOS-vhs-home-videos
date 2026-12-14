import AVFoundation
import Foundation

/// A whole tape as one timeline: its clips back to back.
enum TapeComposer {
    /// Where one clip sits on the timeline.
    struct Segment {
        let start: Double
        let duration: Double
        let clip: Clip
    }

    struct Built {
        let composition: AVMutableComposition
        let duration: Double
        let segments: [Segment]
        /// The sound track, for the live mic.
        let audio: AVMutableCompositionTrack?
    }

    static func build(_ tape: Tape, library: TapeLibrary, only clipID: UUID? = nil) async -> Built? {
        let comp = AVMutableComposition()
        guard let video = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
        let audio = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        var cursor = CMTime.zero
        var segments: [Segment] = []
        for clip in tape.clips where clipID == nil || clip.id == clipID {
            let url = library.url(of: clip, on: tape)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let asset = AVURLAsset(url: url)
            guard let duration = try? await asset.load(.duration), duration.isNumeric,
                  CMTimeGetSeconds(duration) > 0.05 else { continue }
            guard let v = (try? await asset.loadTracks(withMediaType: .video))?.first else { continue }
            // The scene as trimmed on the tape, inside what the file really holds.
            let whole = CMTimeGetSeconds(duration)
            let from = min(clip.inPoint, max(whole - 0.05, 0))
            let to = clip.isTrimmed ? min(clip.outPoint, whole) : whole
            guard to - from > 0.05 else { continue }
            let range = clip.isTrimmed
                ? CMTimeRange(start: CMTime(seconds: from, preferredTimescale: 600),
                              end: CMTime(seconds: to, preferredTimescale: 600))
                : CMTimeRange(start: .zero, duration: duration)
            do {
                try video.insertTimeRange(range, of: v, at: cursor)
            } catch {
                continue
            }
            if let audio, let a = (try? await asset.loadTracks(withMediaType: .audio))?.first {
                try? audio.insertTimeRange(range, of: a, at: cursor)
            }
            let start = CMTimeGetSeconds(cursor), length = CMTimeGetSeconds(range.duration)
            if start.isFinite, length.isFinite { segments.append(Segment(start: start, duration: length, clip: clip)) }
            cursor = CMTimeAdd(cursor, range.duration)
        }
        let total = CMTimeGetSeconds(cursor)
        guard total.isFinite, total > 0 else { return nil }
        var kept = audio
        if let audio, audio.segments.isEmpty {
            comp.removeTrack(audio)
            kept = nil
        }
        return Built(composition: comp, duration: total, segments: segments, audio: kept)
    }
}
