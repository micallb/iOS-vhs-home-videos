import SwiftUI
import UIKit

/// Where scenes sit along the strip. A block is wider the longer its scene, but within
/// bounds, so a ten-minute scene and a three-second one can both be seen and held; time
/// runs evenly inside each block.
struct StripMap {
    struct Block: Equatable {
        let id: UUID
        var x: CGFloat
        let width: CGFloat
        let start: Double
        let length: Double
    }

    static let gap: CGFloat = 4
    let blocks: [Block]

    init(_ clips: [Clip]) {
        var x: CGFloat = 0, t = 0.0
        blocks = clips.map { c in
            let w = 72 + min(CGFloat(c.length) * 7, 190)
            let b = Block(id: c.id, x: x, width: w, start: t, length: c.length)
            x += w + Self.gap
            t += c.length
            return b
        }
    }

    var width: CGFloat { blocks.last.map { $0.x + $0.width } ?? 0 }

    func x(at t: Double) -> CGFloat {
        guard t.isFinite, let b = blocks.last(where: { $0.start <= t + 0.0005 }) ?? blocks.first else { return 0 }
        guard b.length > 0 else { return b.x }
        return b.x + b.width * CGFloat(min(max((t - b.start) / b.length, 0), 1))
    }

    func time(at x: CGFloat) -> Double {
        guard x.isFinite, let b = blocks.last(where: { $0.x <= x }) ?? blocks.first else { return 0 }
        return b.start + b.length * Double(min(max((x - b.x) / max(b.width, 1), 0), 1))
    }

    /// Where a block let go with its middle at `middle` belongs in the running order.
    func place(for id: UUID, middle: CGFloat) -> Int {
        blocks.filter { $0.id != id && $0.x + $0.width / 2 < middle }.count
    }
}

/// The tape laid out as a strip under a fixed playhead: drag to run through it, tap a scene
/// to go to it, hold one to pick it up and put it somewhere else.
struct CuttingStrip: View {
    @Environment(AppSettings.self) private var settings
    let clips: [Clip]
    let player: LookPlayer
    let current: UUID?
    let jump: (UUID) -> Void
    let move: (UUID, Int) -> Void
    let remove: (UUID) -> Void
    let add: () -> Void

    private struct Lift: Equatable {
        let id: UUID
        var dx: CGFloat
    }

    @State private var grabbed: CGFloat?
    @State private var wasPlaying = false
    @GestureState private var lift: Lift?

    static let height: CGFloat = 78

    var body: some View {
        let map = StripMap(clips)
        GeometryReader { geo in
            let mid = geo.size.width / 2
            let origin = mid - map.x(at: player.position)
            ZStack(alignment: .topLeading) {
                Color.clear.contentShape(Rectangle())
                ForEach(shown(map, origin: origin, width: geo.size.width), id: \.id) { b in
                    if let clip = clips.first(where: { $0.id == b.id }) {
                        block(clip, b, map)
                            .offset(x: origin + b.x + slide(b, map))
                            .zIndex(lift?.id == b.id ? 2 : 0)
                    }
                }
                Button(action: add) {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Palette.white)
                        .frame(width: 60, height: Self.height)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.white.opacity(0.08)))
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 0.7))
                }
                .buttonStyle(KeyPress())
                .accessibilityLabel("Add videos")
                .offset(x: origin + map.width + 10)
                playhead.position(x: mid, y: Self.height / 2)
            }
            .gesture(scrub(map))
        }
        .frame(height: Self.height)
        .mask {
            LinearGradient(stops: [.init(color: .black.opacity(0.25), location: 0), .init(color: .black, location: 0.07),
                                   .init(color: .black, location: 0.93), .init(color: .black.opacity(0.25), location: 1)],
                           startPoint: .leading, endPoint: .trailing)
                .padding(.vertical, -20)
        }
        .onChange(of: lift?.id) { _, id in
            guard id != nil else { return }
            player.pause()
            if settings.haptics { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Scenes")
    }

    /// Only the blocks near the screen: a long tape has hundreds.
    private func shown(_ map: StripMap, origin: CGFloat, width: CGFloat) -> [StripMap.Block] {
        map.blocks.filter { lift?.id == $0.id || (origin + $0.x < width * 1.6 && origin + $0.x + $0.width > -width * 0.6) }
    }

    /// The held block follows the finger; the ones it passes make room.
    private func slide(_ b: StripMap.Block, _ map: StripMap) -> CGFloat {
        guard let lift, let held = map.blocks.first(where: { $0.id == lift.id }),
              let from = map.blocks.firstIndex(where: { $0.id == lift.id }),
              let i = map.blocks.firstIndex(where: { $0.id == b.id }) else { return 0 }
        if b.id == lift.id { return lift.dx }
        let to = map.place(for: lift.id, middle: held.x + held.width / 2 + lift.dx)
        let step = held.width + StripMap.gap
        if from < i, i <= to { return -step }
        if to <= i, i < from { return step }
        return 0
    }

    private func block(_ clip: Clip, _ b: StripMap.Block, _ map: StripMap) -> some View {
        let on = clip.id == current, held = lift?.id == clip.id
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return Frames(clip: clip, from: clip.inPoint, to: clip.outPoint, width: b.width, height: Self.height)
            .overlay(alignment: .topLeading) {
                GeometryReader { g in
                    ForEach(clip.visibleMoments, id: \.self) { m in
                        PenTick(color: Palette.white).frame(width: 11, height: 12)
                            .shadow(color: .black, radius: 1.5)
                            .position(x: g.size.width * CGFloat((m - clip.inPoint) / max(clip.length, 0.01)), y: 11)
                    }
                }
            }
            .overlay(alignment: .bottomLeading) {
                Text(clip.length.shortText)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4).padding(.vertical, 1.5)
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 3))
                    .padding(4)
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(on || held ? Palette.white : .white.opacity(0.14), lineWidth: on || held ? 2 : 0.7))
            .brightness(on || held ? 0 : -0.12)
            .scaleEffect(held ? 1.07 : 1)
            .shadow(color: .black.opacity(held ? 0.7 : 0.35), radius: held ? 14 : 3, y: held ? 10 : 2)
            .animation(UIAccessibility.isReduceMotionEnabled ? nil : .spring(response: 0.25, dampingFraction: 0.8), value: held)
            .contentShape(Rectangle())
            .onTapGesture { jump(clip.id) }
            .simultaneousGesture(pickUp(clip.id, map))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Scene \((clips.firstIndex { $0.id == clip.id } ?? 0) + 1), \(clip.recordedAt.formatted(date: .abbreviated, time: .shortened)), \(clip.length.counterText)")
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            .accessibilityHint("Goes to this scene")
            .accessibilityAction { jump(clip.id) }
            .accessibilityAction(named: "Move earlier") { nudge(clip.id, -1) }
            .accessibilityAction(named: "Move later") { nudge(clip.id, 1) }
            .accessibilityAction(named: "Take off this tape") { remove(clip.id) }
    }

    private func nudge(_ id: UUID, _ n: Int) {
        guard let i = clips.firstIndex(where: { $0.id == id }) else { return }
        move(id, i + n)
    }

    private func pickUp(_ id: UUID, _ map: StripMap) -> some Gesture {
        LongPressGesture(minimumDuration: 0.32, maximumDistance: 8)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .updating($lift) { value, state, _ in
                if case .second(true, let d) = value { state = Lift(id: id, dx: d?.translation.width ?? 0) }
            }
            .onEnded { value in
                guard case .second(true, let d?) = value, let b = map.blocks.first(where: { $0.id == id }) else { return }
                let to = map.place(for: id, middle: b.x + b.width / 2 + d.translation.width)
                if to != map.blocks.firstIndex(where: { $0.id == id }) { move(id, to) }
            }
    }

    private func scrub(_ map: StripMap) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { g in
                guard lift == nil, !clips.isEmpty else { return }
                if grabbed == nil {
                    grabbed = map.x(at: player.position)
                    wasPlaying = player.playing
                    player.pause()
                }
                player.seek(map.time(at: max(0, min((grabbed ?? 0) - g.translation.width, map.width))))
            }
            .onEnded { g in
                guard let from = grabbed else { return }
                grabbed = nil
                // A flick carries on a little way.
                let t = map.time(at: max(0, min(from - g.predictedEndTranslation.width, map.width)))
                withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .easeOut(duration: 0.35)) { player.seek(t) }
                if wasPlaying { player.play() }
            }
    }

    private var playhead: some View {
        // A brass pointer, reaching from one side of the tray to the other.
        Rectangle().fill(Color(red: 0.96, green: 0.84, blue: 0.56))
            .frame(width: 2.5, height: Self.height + 18)
            .overlay(alignment: .top) { Circle().fill(Palette.brass).frame(width: 12, height: 12).offset(y: -5) }
            .overlay(alignment: .bottom) { Circle().fill(Palette.brass).frame(width: 7, height: 7).offset(y: 3) }
            .shadow(color: .black.opacity(0.8), radius: 3)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension Double {
    /// 0:07, 12:30, 1:02:03: as short as it can be written.
    var shortText: String {
        let s = isFinite ? max(Int(rounded()), 0) : 0
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// To the tenth, for cutting: 0:07.4.
    var fineText: String {
        let t = isFinite ? max((self * 10).rounded() / 10, 0) : 0
        return String(format: "%d:%04.1f", Int(t) / 60, t.truncatingRemainder(dividingBy: 60))
    }
}

/// Pictures from along a stretch of a video, side by side.
struct Frames: View {
    let clip: Clip
    let from: Double
    let to: Double
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let each = height * 4 / 3
        let n = max(1, Int((width / each).rounded(.up)))
        HStack(spacing: 0) {
            ForEach(0..<n, id: \.self) { i in
                ClipThumbnail(clip: clip, at: from + max(to - from, 0) * (Double(i) + 0.4) / Double(n))
                    .frame(width: each, height: height)
                    .clipped()
            }
        }
        .frame(width: width, height: height, alignment: .leading)
        .clipped()
        .accessibilityHidden(true)
    }
}

/// The whole of one video with the part that plays between two handles. Dragging a handle
/// shows the very frame it's on; the steps beside the times move it a tenth of a second.
struct TrimStrip: View {
    @Environment(AppSettings.self) private var settings
    let clip: Clip
    @Binding var from: Double
    @Binding var to: Double
    /// Where the picture is, in seconds into the video.
    let position: Double
    let show: (Double) -> Void
    let released: () -> Void
    @State private var start: Double?

    static let height: CGFloat = 78
    private let grip: CGFloat = 18
    private var whole: Double { max(clip.duration.isFinite ? clip.duration : 0, 0.1) }

    var body: some View {
        VStack(spacing: 12) {
            GeometryReader { geo in
                let run = max(geo.size.width - grip * 2, 1)
                let a = grip + run * CGFloat(from / whole), b = grip + run * CGFloat(to / whole)
                ZStack(alignment: .topLeading) {
                    Frames(clip: clip, from: 0, to: whole, width: run, height: Self.height)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        .offset(x: grip)
                    Rectangle().fill(.black.opacity(0.66)).frame(width: max(a - grip, 0), height: Self.height).offset(x: grip)
                    Rectangle().fill(.black.opacity(0.66)).frame(width: max(grip + run - b, 0), height: Self.height).offset(x: b)
                    VStack {
                        Rectangle().fill(Palette.amber).frame(height: 3)
                        Spacer(minLength: 0)
                        Rectangle().fill(Palette.amber).frame(height: 3)
                    }
                    .frame(width: max(b - a, 0), height: Self.height)
                    .offset(x: a)
                    Capsule().fill(Palette.white).frame(width: 2.5, height: Self.height)
                        .shadow(color: .black, radius: 2)
                        .offset(x: grip + run * CGFloat(min(max(position / whole, 0), 1)) - 1.25)
                        .allowsHitTesting(false)
                    handle("chevron.compact.left", leading: true).offset(x: a - grip).gesture(drag(isStart: true, run: run))
                        .accessibilityLabel("Starts at \(from.fineText)")
                        .accessibilityAdjustableAction { step(true, $0 == .increment ? 0.1 : -0.1) }
                    handle("chevron.compact.right", leading: false).offset(x: b).gesture(drag(isStart: false, run: run))
                        .accessibilityLabel("Ends at \(to.fineText)")
                        .accessibilityAdjustableAction { step(false, $0 == .increment ? 0.1 : -0.1) }
                }
            }
            .frame(height: Self.height)
            ViewThatFits(in: .horizontal) {
                HStack {
                    stepper("Start", value: from, isStart: true)
                    Spacer(minLength: 10)
                    runs
                    Spacer(minLength: 10)
                    stepper("End", value: to, isStart: false)
                }
                VStack(spacing: 10) {
                    runs
                    HStack {
                        stepper("Start", value: from, isStart: true)
                        Spacer(minLength: 4)
                        stepper("End", value: to, isStart: false)
                    }
                }
            }
        }
    }

    private var runs: some View {
        Text((to - from).fineText)
            .font(.system(.callout, design: .monospaced, weight: .semibold)).foregroundStyle(Palette.amber)
            .fixedSize()
            .accessibilityLabel("Runs \((to - from).fineText)")
    }

    private func handle(_ symbol: String, leading: Bool) -> some View {
        UnevenRoundedRectangle(topLeadingRadius: leading ? 6 : 0, bottomLeadingRadius: leading ? 6 : 0,
                               bottomTrailingRadius: leading ? 0 : 6, topTrailingRadius: leading ? 0 : 6)
            .fill(Palette.amber)
            .overlay(Image(systemName: symbol).font(.system(size: 18, weight: .bold)).foregroundStyle(.black.opacity(0.7)))
            .frame(width: grip, height: Self.height)
            // Wider to take hold of than it looks.
            .contentShape(Rectangle().inset(by: -13))
            .accessibilityElement()
    }

    private func drag(isStart: Bool, run: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { g in
                let s = start ?? (isStart ? from : to)
                start = s
                set(isStart, s + Double(g.translation.width / run) * whole)
            }
            .onEnded { _ in
                start = nil
                released()
            }
    }

    private func set(_ isStart: Bool, _ v: Double) {
        let least = min(Tape.shortest, whole)
        let hit: Bool
        if isStart {
            let n = max(0, min(v, to - least))
            hit = n != v && n != from
            from = n
        } else {
            let n = min(whole, max(v, from + least))
            hit = n != v && n != to
            to = n
        }
        if hit, settings.haptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        show(isStart ? from : to)
    }

    private func step(_ isStart: Bool, _ d: Double) {
        set(isStart, (isStart ? from : to) + d)
        released()
    }

    private func stepper(_ name: String, value: Double, isStart: Bool) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                Button { step(isStart, -0.1) } label: { Image(systemName: "minus").frame(width: 40, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel("\(name) a tenth earlier")
                Text(value.fineText).font(.system(.footnote, design: .monospaced, weight: .medium)).fixedSize()
                    .frame(minWidth: 48)
                Button { step(isStart, 0.1) } label: { Image(systemName: "plus").frame(width: 40, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel("\(name) a tenth later")
            }
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(Palette.white)
            .background(Capsule().fill(.white.opacity(0.08)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 0.6))
            Text(name).font(.caption2).foregroundStyle(.white.opacity(0.6))
        }
        .buttonStyle(.plain)
    }
}
