import AVFoundation
import XCTest
@testable import Homegrain

final class ExportTests: LibraryCase {
    func testEveryFormatComesOutPlayableInStepAndAudible() async throws {
        for f in TapeFormat.allCases {
            let c = try await clip(1, seconds: 2, format: f)
            let l = TapeLibrary()
            l.add(c)
            let m = try await MovieMaker.scene(c, on: Tape(format: f, minutes: 60, clips: [c]), library: l)
            let s = try await look(at: m.url)
            XCTAssertEqual(s.size, CGSize(width: f.outputSize.width, height: f.outputSize.height), f.rawValue)
            XCTAssertEqual(s.seconds, 2, accuracy: 0.12, f.rawValue)
            XCTAssertEqual(s.sound, s.seconds, accuracy: 0.12, f.rawValue)
            XCTAssertEqual(Double(s.frames), 60, accuracy: 2, f.rawValue)
            XCTAssertGreaterThan(s.loudest, 500, f.rawValue)
            try FileManager.default.removeItem(at: m.url)
        }
    }

    func testATapeComesOutTrimmedInOrderAtOneSize() async throws {
        // A DV scene on a VHS-C tape: two sizes in one movie, and one scene without sound.
        var a = try await clip(1, seconds: 3, format: .vhsc), b = try await clip(2, seconds: 2, format: .minidv, sound: false)
        a.trimStart = 1
        a.trimEnd = 2.5
        b.trimEnd = 1
        let l = TapeLibrary()
        let m = try await MovieMaker.movie(of: Tape(format: .vhsc, minutes: 20, clips: [a, b]), library: l)
        let s = try await look(at: m.url)
        XCTAssertEqual(s.seconds, 2.5, accuracy: 0.15)
        XCTAssertEqual(s.size, CGSize(width: 720, height: 540))
        XCTAssertEqual(Double(s.frames), 75, accuracy: 5)
        XCTAssertEqual(m.date.timeIntervalSince(a.recordedAt), 1, accuracy: 0.01)
        try FileManager.default.removeItem(at: m.url)
    }

    func testOneSceneSavedFromATapeKeepsItsTrim() async throws {
        var c = try await clip(1, seconds: 3)
        c.trimStart = 0.5
        c.trimEnd = 1.5
        let m = try await MovieMaker.scene(c, on: Tape(format: .vhsc, minutes: 20, clips: [c]), library: TapeLibrary())
        let s = try await look(at: m.url)
        XCTAssertEqual(s.seconds, 1, accuracy: 0.12)
        try FileManager.default.removeItem(at: m.url)
    }

    func testStoppingLeavesNothingBehind() async throws {
        let c = try await clip(1, seconds: 3)
        let stop = StopFlag()
        do {
            _ = try await MovieMaker.movie(of: Tape(format: .vhsc, minutes: 20, clips: [c]), library: TapeLibrary(), stop: stop) { p in
                if p > 0.1 { stop.set() }
            }
            XCTFail("it should have stopped")
        } catch { XCTAssertEqual(error as? MovieMaker.Failure, .cancelled) }
        let left = try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path).filter { $0.hasPrefix("made-") }
        XCTAssertEqual(left, [])
    }

    func testAMissingVideoIsAnErrorNotAGap() async throws {
        let c = try await clip(1)
        let gone = Clip(file: "gone.mov", duration: 2, recordedAt: date(2), original: "gone.mov")
        // This suite's first test: the scene that is there exports, with every codec still cold.
        let made = try await MovieMaker.movie(of: Tape(format: .vhsc, minutes: 20, clips: [c]), library: TapeLibrary())
        try FileManager.default.removeItem(at: made.url)
        do {
            _ = try await MovieMaker.movie(of: Tape(format: .vhsc, minutes: 20, clips: [c, gone]), library: TapeLibrary())
            XCTFail("it should have said so")
        } catch { XCTAssertEqual(error as? MovieMaker.Failure, .missing) }
    }

    /// The date goes on the picture only when it's asked for, in its own corner.
    func testTheDateIsOnlyThereWhenChosen() throws {
        let grey = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 960, height: 720), format: .preferred()).image { c in
            UIColor(white: 0.35, alpha: 1).setFill()
            c.fill(CGRect(x: 0, y: 0, width: 960, height: 720))
        }.cgImage)
        func brightest(stamp: Bool, _ f: TapeFormat) throws -> Int {
            var tw = LookTweaks(wear: 0)
            tw.stamp = stamp
            let cg = try XCTUnwrap(StillLook.shared.render(grey, look: ClipLook(format: f, tweaks: tw), date: date(4))?.cgImage)
            var px = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
            let ctx = CGContext(data: &px, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            return stride(from: 0, to: px.count, by: 4).filter { px[$0] > 175 }.count
        }
        for f in TapeFormat.allCases {
            XCTAssertGreaterThan(try brightest(stamp: true, f), 60, f.rawValue)
            XCTAssertEqual(try brightest(stamp: false, f), 0, f.rawValue)
        }
    }
}
