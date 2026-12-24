import AVFoundation
import SwiftUI
import UIKit

/// Still frames from clips, with each clip's look on, made once and kept while there's
/// memory for them.
enum Thumbnails {
    private actor Gate {
        private var free = 2
        private var waiting: [CheckedContinuation<Void, Never>] = []
        func enter() async {
            if free > 0 { free -= 1 } else { await withCheckedContinuation { waiting.append($0) } }
        }
        func leave() {
            if waiting.isEmpty { free += 1 } else { waiting.removeFirst().resume() }
        }
    }
    private static let gate = Gate()
    private static let cache = NSCache<NSString, UIImage>()

    static func key(_ clip: Clip) -> String {
        var h = Hasher()
        h.combine(clip.currentLook)
        h.combine(Int(clip.inPoint * 10))
        return clip.file + "|" + String(h.finalize())
    }

    /// `at`: seconds into the video itself; nil for the scene's own still.
    private static func key(_ clip: Clip, at: Double?) -> NSString {
        guard let at else { return key(clip) as NSString }
        var h = Hasher()
        h.combine(clip.currentLook)
        return "\(clip.file)|\(h.finalize())@\(Int(at * 10))" as NSString
    }

    static func cached(_ clip: Clip, at: Double? = nil) -> UIImage? {
        cache.object(forKey: key(clip, at: at))
    }

    static func image(for clip: Clip, url: URL, at: Double? = nil) async -> UIImage? {
        let key = key(clip, at: at)
        if let img = cache.object(forKey: key) { return img }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let time = CMTime(seconds: at ?? clip.inPoint + min(1.0 / 3, clip.length / 2), preferredTimescale: 600)
        // A few at a time: a strip asks for dozens at once.
        await gate.enter()
        let img = Task.isCancelled ? nil : await make(clip, url: url, at: time)
        await gate.leave()
        if let img { cache.setObject(img, forKey: key) }
        return img
    }

    private static func make(_ clip: Clip, url: URL, at time: CMTime) async -> UIImage? {
        let asset = AVURLAsset(url: url)
        // The picture can stop a little before the sound does: past its end, the last frame.
        var time = time
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let range = try? await track.load(.timeRange), range.isValid, !range.isEmpty {
            time = max(range.start, min(time, range.end - CMTime(value: 1, timescale: 60)))
        }
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 640, height: 640)
        gen.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 2)
        gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 2)
        let cg: CGImage
        do {
            cg = try await gen.image(at: time).image
        } catch {
            print("Still not made: frame at \(time.seconds) s: \(error)")
            return nil
        }
        // Shot before originals were kept: the look is already in the picture.
        guard clip.original != nil else { return UIImage(cgImage: cg) }
        let look = clip.currentLook, date = clip.recordedAt
        let img: UIImage? = await withCheckedContinuation { done in
            DispatchQueue.global(qos: .utility).async {
                done.resume(returning: StillLook.shared.render(cg, look: look, date: date))
            }
        }
        if img == nil { print("Still not made: look at \(time.seconds) s") }
        return img
    }
}

/// A clip's first moments as a still, with its look.
struct ClipThumbnail: View {
    @Environment(TapeLibrary.self) var library
    let clip: Clip
    /// A frame from further in (seconds into the video itself).
    var at: Double?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(white: 0.1)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else if at != nil, let near = Thumbnails.cached(clip) {
                // The scene's own still until this frame is ready.
                Image(uiImage: near).resizable().scaledToFill().opacity(0.45)
            }
        }
        .clipped()
        .task(id: Thumbnails.key(clip) + String(Int((at ?? -1) * 10))) {
            if let had = Thumbnails.cached(clip, at: at) {
                image = had
            } else if let made = await Thumbnails.image(for: clip, url: library.url(of: clip), at: at), !Task.isCancelled {
                image = made
            }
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
