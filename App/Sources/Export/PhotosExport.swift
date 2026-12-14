import AVFoundation
import Photos

/// Saves a scene or a whole tape to the photo library. Only here does a look get baked into
/// a file: each clip is made from its original with its look and sound, then saved, and the
/// made copy thrown away. Or the original itself, untouched.
enum PhotosExport {
    enum Outcome { case saved, denied, failed }

    /// `original`: the camera's own full-quality file instead of the tape (one clip only).
    static func save(tape: Tape, clip clipID: UUID?, library: TapeLibrary, original: Bool = false) async -> Outcome {
        let current = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        let status: PHAuthorizationStatus
        if current == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        } else {
            status = current
        }
        guard status == .authorized || status == .limited else { return .denied }

        let file: URL
        var temporaries: [URL] = []
        defer {
            for t in temporaries { try? FileManager.default.removeItem(at: t) }
        }
        let date: Date
        if let clipID, let clip = tape.clips.first(where: { $0.id == clipID }) {
            date = clip.recordedAt
            if let o = library.originalURL(of: clip), original || clip.currentLook.format == nil {
                // The camera's own file, untouched.
                file = o
            } else if let o = library.originalURL(of: clip) {
                let out = temporary()
                temporaries.append(out)
                guard await Relook.render(original: o, look: clip.currentLook, recordedAt: clip.recordedAt, to: out) else {
                    return .failed
                }
                file = out
            } else {
                // From before originals were kept: the look is already in it.
                file = library.url(of: clip, on: tape)
            }
            guard FileManager.default.fileExists(atPath: file.path) else { return .failed }
        } else {
            // A whole tape: each clip with its look baked in, then joined.
            var parts: [(url: URL, range: CMTimeRange?)] = []
            for clip in tape.clips {
                if let o = library.originalURL(of: clip) {
                    let out = temporary()
                    temporaries.append(out)
                    guard await Relook.render(original: o, look: clip.currentLook, recordedAt: clip.recordedAt,
                                              from: clip.inPoint, until: clip.isTrimmed ? clip.outPoint : nil, to: out) else {
                        return .failed
                    }
                    parts.append((out, nil))
                } else {
                    let u = library.url(of: clip, on: tape)
                    guard FileManager.default.fileExists(atPath: u.path) else { continue }
                    let range = clip.isTrimmed
                        ? CMTimeRange(start: CMTime(seconds: clip.inPoint, preferredTimescale: 600),
                                      end: CMTime(seconds: clip.outPoint, preferredTimescale: 600))
                        : nil
                    parts.append((u, range))
                }
            }
            guard let joined = await join(parts) else { return .failed }
            let out = temporary()
            temporaries.append(out)
            guard await export(joined, to: out) else { return .failed }
            file = out
            date = tape.clips.first?.recordedAt ?? tape.created
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.creationDate = date
                request.addResource(with: .video, fileURL: file, options: nil)
            }
            return .saved
        } catch {
            return .failed
        }
    }

    private static func temporary() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
    }

    /// The files back to back on one timeline.
    private static func join(_ parts: [(url: URL, range: CMTimeRange?)]) async -> AVMutableComposition? {
        let comp = AVMutableComposition()
        guard let video = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
        let audio = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        var cursor = CMTime.zero
        for part in parts {
            let asset = AVURLAsset(url: part.url)
            guard let duration = try? await asset.load(.duration), duration.isNumeric, CMTimeGetSeconds(duration) > 0.05,
                  let v = (try? await asset.loadTracks(withMediaType: .video))?.first else { continue }
            let whole = CMTimeRange(start: .zero, duration: duration)
            let range = part.range.map { $0.intersection(whole) } ?? whole
            guard CMTimeGetSeconds(range.duration) > 0.05 else { continue }
            guard (try? video.insertTimeRange(range, of: v, at: cursor)) != nil else { continue }
            if let audio, let a = (try? await asset.loadTracks(withMediaType: .audio))?.first {
                try? audio.insertTimeRange(range, of: a, at: cursor)
            }
            cursor = CMTimeAdd(cursor, range.duration)
        }
        guard CMTimeGetSeconds(cursor) > 0 else { return nil }
        if let audio, audio.segments.isEmpty { comp.removeTrack(audio) }
        return comp
    }

    /// Joins the clips without re-encoding when it can, re-encoding when it must.
    private static func export(_ asset: AVAsset, to url: URL) async -> Bool {
        for preset in [AVAssetExportPresetPassthrough, AVAssetExportPresetHighestQuality] {
            guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { continue }
            try? FileManager.default.removeItem(at: url)
            session.outputURL = url
            session.outputFileType = .mov
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                session.exportAsynchronously { done.resume() }
            }
            if session.status == .completed { return true }
        }
        return false
    }
}
