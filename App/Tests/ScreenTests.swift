import AVFoundation
import SwiftUI
import XCTest
@testable import Homegrain

/// Puts each screen up at the sizes it has to work at and keeps a picture of it (in
/// SNAPSHOT_DIR) for looking over. Live video doesn't show in these; everything else does.
@MainActor
final class ScreenTests: LibraryCase {
    private static let sizes: [(String, CGSize)] = [
        ("small", CGSize(width: 320, height: 568)), ("phone", CGSize(width: 393, height: 800)),
        ("side", CGSize(width: 780, height: 372)), ("open", CGSize(width: 1000, height: 760)),
    ]

    private func shoot<V: View>(_ name: String, library: TapeLibrary, cam: Camcorder, sizes: [String]? = nil,
                                type: DynamicTypeSize = .large, _ view: V) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        for (tag, size) in Self.sizes where sizes?.contains(tag) ?? true {
            let host = UIHostingController(rootView: view
                .environment(AppSettings()).environment(MotionLight()).environment(cam).environment(library)
                .dynamicTypeSize(type).preferredColorScheme(.dark))
            host.safeAreaRegions = []
            let w = UIWindow(windowScene: scene)
            w.frame = CGRect(origin: .zero, size: size)
            w.rootViewController = host
            w.isHidden = false
            host.view.frame = w.bounds
            try await Task.sleep(nanoseconds: 1_100_000_000)
            let f = UIGraphicsImageRendererFormat()
            f.scale = 1
            let img = UIGraphicsImageRenderer(bounds: w.bounds, format: f).image { _ in w.drawHierarchy(in: w.bounds, afterScreenUpdates: true) }
            w.isHidden = true
            w.rootViewController = nil
            XCTAssertEqual(img.size, size)
            guard let dir = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] else { continue }
            try img.jpegData(compressionQuality: 0.6)?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name)-\(tag).jpg"))
        }
    }

    /// A small made-up library, from the app's own sample pictures.
    private func stocked() async throws -> TapeLibrary {
        let l = TapeLibrary()
        for (i, day) in [1, 1, 4, 4, 4, 9].enumerated() {
            let f: TapeFormat = [.vhsc, .vhsc, .hi8, .minidv, .pocket, .vhsc][i]
            let url = clipsFolder.appendingPathComponent("s\(i)-original.mov")
            try await sampleMovie(to: url, sample: i % 4 + 1)
            l.add(Clip(file: url.lastPathComponent, duration: 1, recordedAt: date(day, 9 + i), format: f,
                       original: url.lastPathComponent, look: ClipLook(format: f)))
        }
        // A strip asks for all its frames at once, and every one has to come.
        let strip = l.clips[0], u = l.url(of: strip)
        let got = await withTaskGroup(of: Bool.self) { g in
            for i in 0..<9 { g.addTask { await Thumbnails.image(for: strip, url: u, at: Double(i) / 10) != nil } }
            return await g.reduce(into: 0) { $0 += $1 ? 1 : 0 }
        }
        XCTAssertEqual(got, 9, "frames for a strip")
        let past = await Thumbnails.image(for: strip, url: u, at: 4)
        XCTAssertNotNil(past, "past the end of the picture, its last frame")
        let ids = l.clips.map(\.id)
        l.toggleMoment(ids[0], at: 0.5)
        for (f, label, n) in [(TapeFormat.vhsc, "Pancakes", 3), (.vhsc, "Dog & sprinkler", 2), (.hi8, "July", 4), (.minidv, "", 1),
                              (.vhsc, "Block tower", 4), (.vhsc, "Summer '96", 6), (.vhsc, "Backyard", 1), (.hi8, "Nap time", 4), (.minidv, "Mixing bowl", 5)] {
            var t = l.newDraft(with: Set(ids.prefix(n)), format: f)
            t.format = f
            t.label = label
            l.update(t)
            l.finish(t.id)
        }
        _ = l.newDraft(with: Set(ids.suffix(3)), format: .vhsc)
        // Every still made up front: the simulator is slow at the first of them.
        for c in l.clips + l.tapes.flatMap(\.clips) {
            let t = Date()
            let made = await Thumbnails.image(for: c, url: l.url(of: c))
            print("Still made in \(Date().timeIntervalSince(t)) s")
            XCTAssertNotNil(made, "a still of \(c.file)")
        }
        return l
    }

    private func sampleMovie(to url: URL, sample: Int) async throws {
        let cg = try XCTUnwrap(Skin.image("sample_\(sample)")?.cgImage)
        let big = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 960, height: 720), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
            .image { _ in UIImage(cgImage: cg).draw(in: CGRect(x: 0, y: 0, width: 960, height: 720)) }.cgImage)
        let pb = try XCTUnwrap(StillLook.pixelBuffer(big))
        let r = OriginalRecorder()
        r.start(url: url, sampleRate: nil)
        // At the camera's own pace: the recorder drops what the encoder can't keep up with.
        for n in 0..<30 {
            r.appendVideo(pb, at: CMTime(value: CMTimeValue(n), timescale: 30))
            try await Task.sleep(nanoseconds: 33_000_000)
        }
        let done = expectation(description: "made")
        r.stop { ok, _ in XCTAssertTrue(ok); done.fulfill() }
        await fulfillment(of: [done], timeout: 10)
    }

    func testScreens() async throws {
        let l = try await stocked()
        let cam = Camcorder(library: l)
        cam.machine = try XCTUnwrap(Machine.find("palm91"))
        let shelf = try XCTUnwrap(l.tapes.first { $0.label == "Pancakes" })
        let draft = try XCTUnwrap(l.lastDraft)

        try await shoot("finder", library: l, cam: cam, FullFinder(close: {}, showMenu: {}))
        cam.section = .recents
        try await shoot("recents", library: l, cam: cam, LibraryView(camera: {}))
        cam.section = .tapes
        try await shoot("tapes", library: l, cam: cam, LibraryView(camera: {}))
        cam.section = .recents
        try await shoot("recents-bigtype", library: l, cam: cam, sizes: ["phone"], type: .accessibility2, LibraryView(camera: {}))
        l.leave(shelf.id, at: 1.5)
        try await shoot("detail", library: l, cam: cam,
                        ZStack { ShelfBack(); TapeDetail(tape: shelf, close: {}, play: { _, _ in }, canPlay: true) })
        try await shoot("editor", library: l, cam: cam, TapeEditor(tapeID: draft.id))
        try await shoot("trim", library: l, cam: cam, sizes: ["small", "phone", "side"], TapeEditor(tapeID: draft.id, trimFirst: draft.clips.last?.id))
        try await shoot("screening", library: l, cam: cam, Screening(tape: shelf, television: { _ in }))
        try await shoot("tv", library: l, cam: cam, TVView(tape: shelf, plain: { _ in }))
        try await shoot("bag", library: l, cam: cam, CameraBag())
        try await shoot("export", library: l, cam: cam, sizes: ["phone"], ExportSheet(request: .tape(shelf)))
        try await shoot("menu", library: l, cam: cam, sizes: ["phone"], SettingsView())
        for m in ["palm91", "vision99", "ultra07"] {
            cam.machine = try XCTUnwrap(Machine.find(m))
            try await shoot("camera-\(m)", library: l, cam: cam, sizes: ["phone", "side"], CamcorderView(showMenu: {}, lookThrough: {}))
        }
    }

    func testAnEmptyLibraryInvitesFilming() async throws {
        let l = TapeLibrary()
        let cam = Camcorder(library: l)
        cam.section = .recents
        try await shoot("empty-recents", library: l, cam: cam, sizes: ["phone"], LibraryView(camera: {}))
        cam.section = .tapes
        try await shoot("empty-tapes", library: l, cam: cam, sizes: ["phone"], LibraryView(camera: {}))
        XCTAssertTrue(l.clips.isEmpty && l.tapes.isEmpty)
    }

    /// Playing something rests the camera, and it takes as many ends as starts to wake it.
    func testTheCameraRestsWhileAnythingPlays() {
        let cam = Camcorder(library: TapeLibrary())
        cam.beginRest()
        cam.beginRest()
        cam.endRest()
        XCTAssertFalse(cam.live)
        cam.pressStartStop()
        XCTAssertFalse(cam.recording, "nothing records without a live camera")
        cam.endRest()
        cam.endRest()
        XCTAssertFalse(cam.live, "and no camera is woken that was never allowed")
    }
}
