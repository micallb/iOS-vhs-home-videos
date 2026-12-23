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
        h.combine(Int(clip.inPoint * 10))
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
        guard let cg = try? await gen.image(at: CMTime(seconds: clip.inPoint + min(1.0 / 3, clip.length / 2), preferredTimescale: 600)).image else { return nil }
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

/// Videos by the day they were shot, newest first.
struct ClipDay: Identifiable {
    let day: Date
    let clips: [Clip]
    var id: Date { day }

    static func group(_ clips: [Clip], calendar: Calendar = .current) -> [ClipDay] {
        Dictionary(grouping: clips) { calendar.startOfDay(for: $0.recordedAt) }
            .map { ClipDay(day: $0.key, clips: $0.value.sorted { $0.recordedAt > $1.recordedAt }) }
            .sorted { $0.day > $1.day }
    }

    func title(calendar: Calendar = .current, now: Date = Date()) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: y) { return "Yesterday" }
        let sameYear = calendar.isDate(day, equalTo: now, toGranularity: .year)
        return day.formatted(sameYear ? .dateTime.weekday(.wide).month(.wide).day() : .dateTime.month(.wide).day().year())
    }
}

/// Everything you've shot, day by day. Tap a video to watch it, or, while choosing, to
/// choose it.
struct ClipGrid: View {
    @Environment(TapeLibrary.self) private var library
    @Environment(AppSettings.self) private var settings
    let clips: [Clip]
    @Binding var selection: Set<UUID>
    var choosing = false
    /// Already on the tape: shown, not choosable.
    var taken: Set<UUID> = []
    var watch: (Clip) -> Void = { _ in }
    /// What a long press offers, when it isn't for choosing.
    var menu: ((Clip) -> AnyView)?

    var body: some View {
        let onTape = Set(library.tapes.flatMap { $0.clips.map(\.sourceID) })
        LazyVStack(alignment: .leading, spacing: 20) {
            ForEach(ClipDay.group(clips)) { d in
                VStack(alignment: .leading, spacing: 8) {
                    heading(d)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 6)], spacing: 6) {
                        ForEach(d.clips) { cell($0, onTape: onTape.contains($0.id)) }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private func heading(_ d: ClipDay) -> some View {
        let ids = Set(d.clips.map(\.id)).subtracting(taken)
        let all = !ids.isEmpty && ids.isSubset(of: selection)
        return HStack(alignment: .firstTextBaseline) {
            Text(d.title())
                .font(.headline)
                .foregroundStyle(Palette.white)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if choosing, !ids.isEmpty {
                Button(all ? "NONE" : "ALL") {
                    tick()
                    if all { selection.subtract(ids) } else { selection.formUnion(ids) }
                }
                .buttonStyle(PlateButton())
                .accessibilityLabel(all ? "Choose none from \(d.title())" : "Choose all from \(d.title())")
            } else {
                Text(d.clips.reduce(0) { $0 + $1.length }.counterText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
    }

    private func cell(_ c: Clip, onTape: Bool) -> some View {
        let locked = taken.contains(c.id)
        let on = selection.contains(c.id) || locked
        return Button {
            if choosing {
                guard !locked else { return }
                tick()
                if on { selection.remove(c.id) } else { selection.insert(c.id) }
            } else {
                watch(c)
            }
        } label: {
            ClipThumbnail(clip: c)
                .aspectRatio(4 / 3, contentMode: .fit)
                .overlay(alignment: .bottom) {
                    HStack(spacing: 4) {
                        if onTape { Image(systemName: "recordingtape") }
                        if !c.allMoments.isEmpty { PenTick(color: .white).frame(width: 8, height: 9) }
                        Spacer(minLength: 0)
                        Text(c.duration.counterText).monospacedDigit()
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.bottom, 4)
                    .padding(.top, 14)
                    .background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                }
                .overlay(alignment: .topTrailing) {
                    if choosing {
                        ZStack {
                            Circle().fill(on ? Palette.amber : Color.black.opacity(0.35))
                            Circle().strokeBorder(.white, lineWidth: 1.5)
                            if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.black) }
                        }
                        .frame(width: 22, height: 22)
                        .padding(5)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(on ? Palette.amber : .white.opacity(0.08), lineWidth: on ? 2.5 : 0.5))
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .opacity(locked ? 0.4 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { if !choosing, let menu { menu(c) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(c.recordedAt.formatted(date: .abbreviated, time: .shortened) + ", " + c.duration.counterText
                            + (onTape ? ", on a tape" : "") + (c.allMoments.isEmpty ? "" : ", \(c.allMoments.count) marked"))
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private func tick() {
        if settings.haptics { UISelectionFeedbackGenerator().selectionChanged() }
    }
}
