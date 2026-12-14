import AVFoundation
import Photos

/// Saves a scene or a whole tape to the photo library, look and sound baked in
/// (they already are: that's what was recorded).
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
        var temporary: URL?
        let date: Date
        if let clipID, let clip = tape.clips.first(where: { $0.id == clipID }) {
            if original {
                guard let o = library.originalURL(of: clip) else { return .failed }
                file = o
            } else {
                file = library.url(of: clip, on: tape)
            }
            date = clip.recordedAt
            guard FileManager.default.fileExists(atPath: file.path) else { return .failed }
        } else {
            guard let built = await TapeComposer.build(tape, library: library) else { return .failed }
            let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
            guard await export(built.composition, to: out) else { return .failed }
            file = out
            temporary = out
            date = tape.clips.first?.recordedAt ?? tape.created
        }
        defer {
            if let temporary { try? FileManager.default.removeItem(at: temporary) }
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
