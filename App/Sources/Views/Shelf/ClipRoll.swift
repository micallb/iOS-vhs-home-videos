import AVFoundation
import SwiftUI
import UIKit

/// Still frames from clips, with each clip's look on, made once and kept while there's
/// memory for them.
enum Thumbnails {
    private static let cache = NSCache<NSString, UIImage>()

    static func key(_ clip: Clip) -> String {
        var h = Hasher()
        h.combine(clip.currentLook)
        return clip.file + "|" + String(h.finalize())
    }

    static func cached(_ clip: Clip) -> UIImage? {
        cache.object(forKey: key(clip) as NSString)
    }

    static func image(for clip: Clip, url: URL) async -> UIImage? {
        let key = key(clip) as NSString
        if let img = cache.object(forKey: key) { return img }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 640, height: 640)
        gen.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 2)
        gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 2)
        guard let cg = try? await gen.image(at: CMTime(value: 1, timescale: 3)).image else { return nil }
        let img: UIImage?
        if clip.original != nil {
            let look = clip.currentLook, date = clip.recordedAt
            img = await withCheckedContinuation { done in
                DispatchQueue.global(qos: .utility).async {
                    done.resume(returning: StillLook.shared.render(cg, look: look, date: date))
                }
            }
        } else {
            // Shot before originals were kept: the look is already in the picture.
            img = UIImage(cgImage: cg)
        }
        if let img { cache.setObject(img, forKey: key) }
        return img
    }
}

/// A clip's first moments as a still, with its look.
struct ClipThumbnail: View {
    @Environment(TapeLibrary.self) var library
    let clip: Clip
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(white: 0.1)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .clipped()
        .task(id: Thumbnails.key(clip)) {
            image = Thumbnails.cached(clip)
            if image == nil { image = await Thumbnails.image(for: clip, url: library.url(of: clip)) }
        }
    }
}

/// Everything you've shot, newest first, one group per format. Tap clips to choose them.
struct ClipRoll: View {
    @Environment(TapeLibrary.self) var library
    @Environment(AppSettings.self) var settings
    @Binding var selection: Set<UUID>
    var play: (Clip) -> Void = { _ in }
    var save: (Clip, _ original: Bool) -> Void = { _, _ in }
    var delete: (Clip) -> Void = { _ in }
    var changeLook: (Clip) -> Void = { _ in }
    /// Only for choosing (adding scenes to a tape): no menu on the clips.
    var pickOnly = false
    /// Already chosen elsewhere (on the tape): shown, not choosable.
    var taken: Set<UUID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(TapeFormat.allCases) { f in
                let clips = library.roll(f)
                if !clips.isEmpty {
                    group(f, clips: Array(clips.reversed()))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
    }

    private func group(_ f: TapeFormat, clips: [Clip]) -> some View {
        let ids = Set(clips.map(\.id)).subtracting(taken)
        let all = !ids.isEmpty && ids.isSubset(of: selection)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(f.legend)
                    .font(.system(size: 13, weight: .heavy).width(.condensed))
                    .foregroundStyle(.white.opacity(0.8))
                Spacer()
                Button {
                    tick()
                    if all { selection.subtract(ids) } else { selection.formUnion(ids) }
                } label: {
                    Text(all ? "NONE" : "ALL")
                        .font(.system(size: 11, weight: .heavy).width(.condensed))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.white.opacity(0.12)))
                }
                .accessibilityLabel(all ? "Choose none of the \(f.legend) videos" : "Choose all \(f.legend) videos")
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 6)], spacing: 6) {
                ForEach(clips) { c in
                    cell(c)
                }
            }
        }
    }

    private func cell(_ c: Clip) -> some View {
        let on = selection.contains(c.id) || taken.contains(c.id)
        let locked = taken.contains(c.id)
        return ClipThumbnail(clip: c)
            .aspectRatio(4 / 3, contentMode: .fit)
            .overlay(alignment: .bottomTrailing) {
                Text(c.duration.counterText)
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.55))
                    .padding(4)
            }
            .overlay(alignment: .topTrailing) {
                ZStack {
                    Circle().fill(on ? Color(red: 0.86, green: 0.1, blue: 0.08) : Color.black.opacity(0.3))
                    Circle().strokeBorder(.white, lineWidth: 1.5)
                    if on {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 20, height: 20)
                .padding(5)
            }
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(on ? Color.white : .clear, lineWidth: 2))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .opacity(locked ? 0.4 : 1)
            .contentShape(Rectangle())
            .onTapGesture {
                guard !locked else { return }
                tick()
                if on { selection.remove(c.id) } else { selection.insert(c.id) }
            }
            .contextMenu {
                if !pickOnly {
                    Button { play(c) } label: { Label("Play", systemImage: "play.fill") }
                    if c.original != nil {
                        Button { changeLook(c) } label: { Label("Change Look", systemImage: "camera.filters") }
                    }
                    Button { save(c, false) } label: { Label("Save to Photos", systemImage: "square.and.arrow.down") }
                    if c.original != nil {
                        Button { save(c, true) } label: { Label("Save Original to Photos", systemImage: "photo.badge.arrow.down") }
                    }
                    Button(role: .destructive) { delete(c) } label: { Label("Delete", systemImage: "trash") }
                }
            }
            .accessibilityElement()
            .accessibilityLabel(c.recordedAt.formatted(date: .abbreviated, time: .shortened) + ", " + c.duration.counterText)
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private func tick() {
        if settings.haptics { UISelectionFeedbackGenerator().selectionChanged() }
    }
}
