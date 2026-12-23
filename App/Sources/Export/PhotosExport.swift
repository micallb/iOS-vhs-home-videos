import AVFoundation
import Photos

/// Makes the files that leave the app. A look is only ever baked into a new file here; the
/// original is never touched. Every file made is checked to open and play before it's
/// handed over.
enum MovieMaker {
    enum Failure: Error, Equatable { case missing, noRoom, cancelled, failed, denied }

    /// A file ready to save or share. `temporary` ones are ours to throw away after.
    struct Made {
        let url: URL
        let date: Date
        let temporary: Bool
    }

    /// The camera's own file for a clip, exactly as it was recorded.
    static func original(of clip: Clip, library: TapeLibrary) throws -> Made {
        guard let url = library.originalURL(of: clip) else { throw Failure.missing }
        return Made(url: url, date: clip.recordedAt, temporary: false)
    }

    /// One scene as it looks and as it's trimmed.
    static func scene(_ clip: Clip, on tape: Tape, library: TapeLibrary, stop: StopFlag = StopFlag(),
                      progress: @escaping (Double) -> Void = { _ in }) async throws -> Made {
        guard let o = library.originalURL(of: clip) else {
            // From before originals were kept: the look is already in it.
            let url = library.url(of: clip, on: tape)
            guard FileManager.default.fileExists(atPath: url.path) else { throw Failure.missing }
            guard clip.isTrimmed else { return Made(url: url, date: clip.recordedAt, temporary: false) }
            return try await join([Part(url: url, range: range(of: clip))], date: clip.recordedAt.addingTimeInterval(clip.inPoint), stop: stop)
        }
        if clip.currentLook.format == nil, !clip.isTrimmed {
            return Made(url: o, date: clip.recordedAt, temporary: false)
        }
        try room(for: clip.length)
        let out = temporary()
        let ok = await Relook.render(original: o, look: clip.currentLook, recordedAt: clip.recordedAt,
                                     from: clip.inPoint, until: clip.isTrimmed ? clip.outPoint : nil, to: out,
                                     stop: stop, progress: progress)
        if stop.isSet { try? FileManager.default.removeItem(at: out); throw Failure.cancelled }
        guard ok, await TapeLibrary.playableLength(of: out) != nil else {
            try? FileManager.default.removeItem(at: out)
            throw Failure.failed
        }
        return Made(url: out, date: clip.recordedAt.addingTimeInterval(clip.inPoint), temporary: true)
    }

    /// A whole tape as one movie: its scenes in order, trims, looks, dates and sound as they
    /// play. A scene whose file has gone stops it, rather than leaving a hole unsaid.
    static func movie(of tape: Tape, library: TapeLibrary, stop: StopFlag = StopFlag(),
                      progress: @escaping (Double) -> Void = { _ in }) async throws -> Made {
        guard let first = tape.clips.first else { throw Failure.missing }
        // Said before any work is done, not after half the tape.
        for clip in tape.clips where library.originalURL(of: clip) == nil {
            guard FileManager.default.fileExists(atPath: library.url(of: clip, on: tape).path) else { throw Failure.missing }
        }
        try room(for: tape.running * 2)
        let total = max(tape.running, 0.1)
        var done = 0.0
        var parts: [Part] = []
        var made: [URL] = []
        defer { made.forEach { try? FileManager.default.removeItem(at: $0) } }
        for clip in tape.clips {
            let before = done
            if library.originalURL(of: clip) != nil {
                let out: URL
                if clip.currentLook.format == nil {
                    // On a tape the original is still cropped to the tape's 4:3 picture.
                    out = temporary()
                    made.append(out)
                    guard let o = library.originalURL(of: clip) else { throw Failure.missing }
                    let ok = await Relook.render(original: o, look: clip.currentLook, recordedAt: clip.recordedAt,
                                                 from: clip.inPoint, until: clip.isTrimmed ? clip.outPoint : nil, to: out,
                                                 stop: stop) { progress((before + $0 * clip.length) / total * 0.95) }
                    if stop.isSet { throw Failure.cancelled }
                    guard ok else { throw Failure.failed }
                } else {
                    let m = try await scene(clip, on: tape, library: library, stop: stop) {
                        progress((before + $0 * clip.length) / total * 0.95)
                    }
                    if m.temporary { made.append(m.url) }
                    out = m.url
                }
                parts.append(Part(url: out, range: nil))
            } else {
                let u = library.url(of: clip, on: tape)
                guard FileManager.default.fileExists(atPath: u.path) else { throw Failure.missing }
                parts.append(Part(url: u, range: clip.isTrimmed ? range(of: clip) : nil))
            }
            done += clip.length
            if stop.isSet { throw Failure.cancelled }
        }
        let out = try await join(parts, date: first.recordedAt.addingTimeInterval(first.inPoint), stop: stop)
        progress(1)
        return out
    }

    // MARK: Pieces

    struct Part {
        let url: URL
        let range: CMTimeRange?
    }

    private static func range(of clip: Clip) -> CMTimeRange {
        CMTimeRange(start: CMTime(seconds: clip.inPoint, preferredTimescale: 600),
                    end: CMTime(seconds: clip.outPoint, preferredTimescale: 600))
    }

    /// Enough space for this many seconds of finished video, with some to spare.
    private static func room(for seconds: Double) throws {
        let need = Int64((seconds.isFinite ? max(seconds, 0) : 0) * 8_500_000 / 8) + 150_000_000
        if let free = TapeLibrary.freeSpace, free < need { throw Failure.noRoom }
    }

    static func temporary() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("made-" + UUID().uuidString + ".mov")
    }

    /// Files a stopped or crashed export left in the temporary folder.
    static func clearLeftovers() {
        let fm = FileManager.default
        for u in (try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil)) ?? []
        where u.lastPathComponent.hasPrefix("made-") { try? fm.removeItem(at: u) }
    }

    /// The files back to back in one movie. Files all of one size are joined as they are;
    /// mixed sizes (a DV scene on a VHS-C tape) are brought to the biggest.
    static func join(_ parts: [Part], date: Date, stop: StopFlag) async throws -> Made {
        let comp = AVMutableComposition()
        guard let video = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw Failure.failed }
        let audio = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        var cursor = CMTime.zero
        var laid: [(range: CMTimeRange, size: CGSize)] = []
        for part in parts {
            let asset = AVURLAsset(url: part.url)
            guard let duration = try? await asset.load(.duration), duration.isNumeric,
                  let v = (try? await asset.loadTracks(withMediaType: .video))?.first,
                  let size = try? await v.load(.naturalSize), size.width > 1, size.height > 1 else { throw Failure.failed }
            let whole = CMTimeRange(start: .zero, duration: duration)
            let range = part.range.map { $0.intersection(whole) } ?? whole
            guard CMTimeGetSeconds(range.duration) > 0.02 else { continue }
            do { try video.insertTimeRange(range, of: v, at: cursor) } catch { throw Failure.failed }
            if let audio, let a = (try? await asset.loadTracks(withMediaType: .audio))?.first {
                try? audio.insertTimeRange(range, of: a, at: cursor)
            }
            laid.append((CMTimeRange(start: cursor, duration: range.duration), size))
            cursor = CMTimeAdd(cursor, range.duration)
        }
        guard !laid.isEmpty else { throw Failure.missing }
        if let audio, audio.segments.isEmpty { comp.removeTrack(audio) }

        let w = laid.map(\.size.width).max() ?? 640, h = laid.map(\.size.height).max() ?? 480
        let mixed = laid.contains { $0.size != CGSize(width: w, height: h) }
        var scaled: AVMutableVideoComposition?
        if mixed {
            let vc = AVMutableVideoComposition()
            vc.renderSize = CGSize(width: w, height: h)
            vc.frameDuration = CMTime(value: 1, timescale: 30)
            vc.instructions = laid.map { piece in
                let i = AVMutableVideoCompositionInstruction()
                i.timeRange = piece.range
                let l = AVMutableVideoCompositionLayerInstruction(assetTrack: video)
                let k = min(w / piece.size.width, h / piece.size.height)
                l.setTransform(CGAffineTransform(scaleX: k, y: k)
                    .concatenating(CGAffineTransform(translationX: (w - piece.size.width * k) / 2, y: (h - piece.size.height * k) / 2)),
                               at: piece.range.start)
                i.layerInstructions = [l]
                return i
            }
            scaled = vc
        }
        for preset in mixed ? [AVAssetExportPresetHighestQuality] : [AVAssetExportPresetPassthrough, AVAssetExportPresetHighestQuality] {
            guard let session = AVAssetExportSession(asset: comp, presetName: preset) else { continue }
            let out = temporary()
            session.outputURL = out
            session.outputFileType = .mov
            session.videoComposition = scaled
            session.metadata = [Relook.dateItem(date)]
            let watch = Task {
                while !Task.isCancelled {
                    if stop.isSet { return session.cancelExport() }
                    try? await Task.sleep(nanoseconds: 150_000_000)
                }
            }
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                session.exportAsynchronously { done.resume() }
            }
            watch.cancel()
            if stop.isSet {
                try? FileManager.default.removeItem(at: out)
                throw Failure.cancelled
            }
            if session.status == .completed, await TapeLibrary.playableLength(of: out) != nil {
                return Made(url: out, date: date, temporary: true)
            }
            try? FileManager.default.removeItem(at: out)
        }
        throw Failure.failed
    }
}

/// Puts finished files into the photo library (add-only access, asked for the first time).
enum PhotosExport {
    static func save(_ files: [MovieMaker.Made]) async throws {
        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .addOnly) }
        guard status == .authorized || status == .limited else { throw MovieMaker.Failure.denied }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                for f in files {
                    let request = PHAssetCreationRequest.forAsset()
                    request.creationDate = f.date
                    request.addResource(with: .video, fileURL: f.url, options: nil)
                }
            }
        } catch {
            throw MovieMaker.Failure.failed
        }
    }
}
