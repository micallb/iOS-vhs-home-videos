import AVFoundation
import CryptoKit
import XCTest
@testable import Homegrain

final class LibraryTests: LibraryCase {
    private func write(_ text: String, _ name: String) throws {
        try Data(text.utf8).write(to: root.appendingPathComponent(name))
    }

    private func names() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: root.path) }

    // MARK: Libraries from older builds

    /// What 0.2.25 wrote: no moments, no source.
    func testOpensTheLibraryAsTheLastBuildWroteIt() throws {
        let id = "6F1D1C0E-0000-4000-8000-000000000001", tape = "6F1D1C0E-0000-4000-8000-0000000000AA"
        let clip = """
        {"id":"\(id)","file":"a-original.mov","original":"a-original.mov","duration":12.5,"recordedAt":700000000,"format":"hi8",
         "machine":"vision99","look":{"format":"vhsc","tweaks":{"wear":1.5,"bleed":1,"softness":1,"colour":1,"warmth":0.2,"stamp":false}}}
        """
        try write("[\(clip)]", "clips.json")
        try write("""
        [{"id":"\(tape)","format":"hi8","minutes":60,"label":"Été à la plage 海","clips":[\(clip.replacingOccurrences(of: "\"format\":\"hi8\",", with: "\"format\":\"hi8\",\"trimStart\":2,\"trimEnd\":9,"))],"created":700000100,"shell":2,"draft":true}]
        """, "library.json")
        let l = TapeLibrary()
        XCTAssertFalse(l.indexWasDamaged)
        XCTAssertEqual(l.clips.count, 1)
        XCTAssertEqual(l.clips[0].look?.tweaks.wear, 1.5)
        XCTAssertEqual(l.clips[0].look?.tweaks.stamp, false)
        XCTAssertEqual(l.clips[0].allMoments, [])
        XCTAssertEqual(l.tapes[0].label, "Été à la plage 海")
        XCTAssertTrue(l.tapes[0].isDraft)
        XCTAssertEqual(l.tapes[0].clips[0].length, 7, accuracy: 0.001)
        XCTAssertEqual(l.tapes[0].clips[0].sourceID.uuidString, id)
    }

    /// Before the camera roll, takes lived in a folder per tape.
    func testMigratesTakesOutOfTheOldTapeFolders() throws {
        let tape = "6F1D1C0E-0000-4000-8000-0000000000AB"
        let old = root.appendingPathComponent("Tapes/\(tape)", isDirectory: true)
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("movie".utf8).write(to: old.appendingPathComponent("one.mov"))
        try write("""
        [{"id":"\(tape)","format":"vhsc","minutes":30,"label":"Beach","shell":0,"created":1,
          "clips":[{"id":"6F1D1C0E-0000-4000-8000-000000000002","file":"one.mov","duration":4,"recordedAt":5}]}]
        """, "library.json")
        let l = TapeLibrary()
        XCTAssertEqual(l.clips.count, 1)
        XCTAssertEqual(l.clips[0].format, .vhsc)
        XCTAssertEqual(l.tapes.count, 1)
        XCTAssertEqual(try Data(contentsOf: l.url(of: l.clips[0])), Data("movie".utf8))
    }

    // MARK: Damage

    func testOneBadEntryLosesOnlyItself() throws {
        try write("""
        [{"id":"6F1D1C0E-0000-4000-8000-000000000003","file":"a.mov","duration":4,"recordedAt":5},
         {"id":"nonsense","file":7},
         {"id":"6F1D1C0E-0000-4000-8000-000000000004","file":"b.mov","duration":4,"recordedAt":6}]
        """, "clips.json")
        let l = TapeLibrary()
        XCTAssertEqual(l.clips.map(\.file), ["a.mov", "b.mov"])
        XCTAssertTrue(l.indexWasDamaged)
        XCTAssertTrue(try names().contains { $0.hasPrefix("clips-damaged-") }, "the damaged list is kept")
        XCTAssertFalse(TapeLibrary().indexWasDamaged, "and it's sound the next time")
    }

    func testAnUnreadableIndexIsSetAsideAndTheVideosComeBack() async throws {
        let c = try await clip(1)
        try write("{{{ not json", "clips.json")
        try write("also not", "library.json")
        let l = TapeLibrary()
        XCTAssertTrue(l.indexWasDamaged)
        XCTAssertEqual(try names().filter { $0.contains("-damaged-") }.count, 2)
        await l.recoverStrays()
        XCTAssertEqual(l.clips.map(\.file), [c.file])
        XCTAssertEqual(l.clips[0].duration, 1.5, accuracy: 0.1)
        XCTAssertEqual(l.recovered, 1)
    }

    // MARK: Takes that were cut off

    func testACutOffTakeComesBackAsItWasShot() async throws {
        let url = try await film(seconds: 2)
        let look = ClipLook(format: .hi8, tweaks: LookTweaks(wear: 0.5))
        TakeNote(clip: Clip(file: url.lastPathComponent, duration: 0, recordedAt: date(3), format: .hi8, machine: "vision99",
                            original: url.lastPathComponent, look: look)).write(for: url)
        let bad = clipsFolder.appendingPathComponent("half-original.mov")
        try Data(repeating: 1, count: 5000).write(to: bad)
        let l = TapeLibrary()
        XCTAssertTrue(l.clips.isEmpty)
        await l.recoverStrays()
        XCTAssertEqual(l.clips.count, 1)
        XCTAssertEqual(l.clips[0].recordedAt, date(3))
        XCTAssertEqual(l.clips[0].machine, "vision99")
        XCTAssertEqual(l.clips[0].look, look)
        XCTAssertEqual(l.clips[0].duration, 2, accuracy: 0.1)
        XCTAssertEqual(l.unreadable, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: bad.path), "what can't be read is never deleted")
        XCTAssertNil(TakeNote.load(for: url))
        let again = TapeLibrary()
        await again.recoverStrays()
        XCTAssertEqual(again.clips.count, 1, "found once, not every time")
    }

    /// The app gone mid-take: no stop, no close. What was filmed still opens.
    func testATakeThatNeverStoppedStillOpens() async throws {
        let r = OriginalRecorder()
        let url = clipsFolder.appendingPathComponent("killed-original.mov")
        r.start(url: url, sampleRate: nil)
        for n in 0..<360 {
            r.appendVideo(try XCTUnwrap(Self.picture(640, 480, grey: UInt8(n % 200))), at: CMTime(value: CMTimeValue(n), timescale: 30))
            try await Task.sleep(nanoseconds: 12_000_000)
        }
        // Copied as it lies on disk, the way a kill would leave it.
        let left = clipsFolder.appendingPathComponent("left-original.mov")
        try FileManager.default.copyItem(at: url, to: left)
        let seconds = await TapeLibrary.playableLength(of: left)
        XCTAssertGreaterThan(try XCTUnwrap(seconds), 3)
        let ended = expectation(description: "closed")
        r.stop { ok, s in
            XCTAssertTrue(ok)
            XCTAssertGreaterThan(s, 10)
            ended.fulfill()
        }
        await fulfillment(of: [ended], timeout: 10)
        let whole = await TapeLibrary.playableLength(of: url)
        XCTAssertGreaterThan(try XCTUnwrap(whole), 10)
    }

    // MARK: Editing never touches the video

    func testEditingATapeLeavesTheOriginalByteForByte() async throws {
        let c = try await clip(1, seconds: 3)
        let l = TapeLibrary()
        l.add(c)
        let before = SHA256.hash(data: try Data(contentsOf: l.url(of: c)))
        var t = l.newDraft(with: [c.id], format: .vhsc)
        XCTAssertTrue(t.split(c.id, at: 1.5))
        t.clips[1].trimEnd = 2.5
        t.move(t.clips[1].id, to: 0)
        l.update(t)
        l.changeLook([c.id], to: ClipLook(format: .pocket))
        l.toggleMoment(c.id, at: 2)
        let made = try await MovieMaker.movie(of: try XCTUnwrap(l.tape(t.id)), library: l)
        XCTAssertNotEqual(made.url, l.url(of: c))
        l.delete(t.id)
        XCTAssertEqual(SHA256.hash(data: try Data(contentsOf: l.url(of: c))), before)
        let o = try MovieMaker.original(of: c, library: l)
        XCTAssertEqual(SHA256.hash(data: try Data(contentsOf: o.url)), before)
        try? FileManager.default.removeItem(at: made.url)
    }

    func testSplitKeepsEverySecondAndSharesTheVideo() {
        let c = Clip(file: "a.mov", duration: 10, recordedAt: date(1), original: "a.mov", trimStart: 1, trimEnd: 9)
        var t = Tape(format: .vhsc, minutes: 20, clips: [c])
        XCTAssertFalse(t.split(c.id, at: 1.2), "too short a first half")
        XCTAssertTrue(t.split(c.id, at: 4))
        XCTAssertEqual(t.clips.map(\.length), [3, 5])
        XCTAssertNotEqual(t.clips[0].id, t.clips[1].id)
        XCTAssertEqual(t.clips[1].sourceID, c.id)
        XCTAssertEqual(t.running, 8, accuracy: 0.001)
        let second = t.clips[1].id
        XCTAssertTrue(t.split(second, at: 6))
        XCTAssertEqual(t.clips[2].sourceID, c.id, "a split of a split still knows its video")
        XCTAssertEqual(t.start(of: second), 3)
        XCTAssertEqual(t.scene(at: 3.5)?.index, 1)
        XCTAssertEqual(t.scene(at: 3.5)?.seconds ?? 0, 4.5, accuracy: 0.001)
    }

    func testMomentsStayPutThroughTrimmingMovingAndSplitting() {
        let l = TapeLibrary()
        let a = Clip(file: "a.mov", duration: 10, recordedAt: date(1), original: "a.mov")
        let b = Clip(file: "b.mov", duration: 10, recordedAt: date(2), original: "b.mov")
        l.add(a); l.add(b)
        var t = l.newDraft(with: [a.id, b.id], format: .vhsc)
        l.toggleMoment(a.id, at: 7)
        l.toggleMoment(a.id, at: 2)
        t = l.tape(t.id)!
        XCTAssertEqual(t.clips[0].visibleMoments, [2, 7])
        t.clips[0].trimStart = 5
        t.move(a.id, to: 1)
        l.update(t)
        t = TapeLibrary().tape(t.id)!
        XCTAssertEqual(t.clips[1].visibleMoments, [7])
        XCTAssertEqual(t.clips[1].hiddenMoments, 1, "trimmed off, not lost")
        t.clips[1].trimStart = nil
        XCTAssertEqual(t.clips[1].visibleMoments, [2, 7])
        XCTAssertTrue(t.split(a.id, at: 5))
        l.update(t)
        l.toggleMoment(a.id, at: 8)
        XCTAssertEqual(l.tape(t.id)!.clips[2].visibleMoments, [7, 8], "both halves share the video's marks")
        l.toggleMoment(a.id, at: 7.2)
        XCTAssertEqual(l.clips[0].allMoments, [2, 8], "marking on a mark takes it off")
    }

    func testDeletingAVideoKeepsWhatTapesNeed() async throws {
        let c = try await clip(1), d = try await clip(2)
        let l = TapeLibrary()
        l.add(c); l.add(d)
        let t = l.newDraft(with: [c.id], format: .vhsc)
        XCTAssertEqual(l.tapes(holding: [c.id, d.id]).map(\.id), [t.id])
        l.deleteClips([c.id, d.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: l.url(of: c).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: l.url(of: d).path))
        XCTAssertTrue(l.goesWith(t.id).contains("for good"))
        l.delete(t.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: l.url(of: c).path))
    }

    func testLongTapesGoOntoSeveralInOrder() {
        let l = TapeLibrary()
        let list = (1...5).map { Clip(file: "\($0).mov", duration: 15 * 60, recordedAt: date($0), format: .vhsc, original: "\($0).mov") }
        list.forEach { l.add($0) }
        var t = l.newDraft(with: Set(list.map(\.id)), format: .vhsc)
        t.label = "Summer"
        l.update(t)
        let made = l.finish(t.id)
        XCTAssertEqual(made.map(\.label), ["Summer (1)", "Summer (2)", "Summer (3)"])
        XCTAssertEqual(made.flatMap { $0.clips.map(\.id) }, list.map(\.id))
        XCTAssertTrue(made.allSatisfy { $0.running <= 40 * 60 && !$0.isDraft })
    }

    func testDraftsAndWhereATapeWasLeftAreRemembered() {
        let l = TapeLibrary()
        let c = Clip(file: "a.mov", duration: 60, recordedAt: date(1), format: .hi8, original: "a.mov")
        l.add(c)
        let t = l.newDraft(with: [c.id], format: .vhsc)
        l.leave(t.id, at: 31)
        let again = TapeLibrary()
        XCTAssertEqual(again.lastDraft?.id, t.id)
        XCTAssertEqual(again.position(of: t.id), 31)
        again.leave(t.id, at: 59.8)
        XCTAssertEqual(again.position(of: t.id), 0, "played to the end, it starts over")
    }

    func testAFullPhoneIsSaidNotHidden() throws {
        let l = TapeLibrary()
        try FileManager.default.removeItem(at: root)
        try Data().write(to: root)
        XCTAssertFalse(l.add(Clip(file: "a.mov", duration: 1, recordedAt: date(1))))
        XCTAssertTrue(l.saveFailed)
    }

    // MARK: Finding things

    func testDaysAndSearch() {
        let clips = [(4, 9), (4, 20), (6, 1)].map { Clip(file: "x", duration: 1, recordedAt: date($0.0, $0.1)) }
        let days = ClipDay.group(clips)
        XCTAssertEqual(days.map(\.clips.count), [1, 2])
        XCTAssertGreaterThan(days[1].clips[0].recordedAt, days[1].clips[1].recordedAt)
        let a = Tape(format: .vhsc, minutes: 20, label: "Café, the dog", clips: [clips[0]], created: date(1))
        let b = Tape(format: .hi8, minutes: 60, label: "", clips: clips, created: date(2))
        XCTAssertEqual(TapeOrder.made.arrange([a, b]).map(\.id), [b.id, a.id])
        XCTAssertEqual(TapeOrder.made.arrange([a, b], matching: "dog cafe").map(\.id), [a.id])
        XCTAssertEqual(TapeOrder.title.arrange([b, a]).map(\.id), [a.id, b.id], "unlabelled last")
        XCTAssertEqual(TapeOrder.length.arrange([a, b]).map(\.id), [b.id, a.id])
        XCTAssertTrue(TapeOrder.made.arrange([a, b], matching: "zebra").isEmpty)
    }

    // MARK: The camera

    func testFindsTheSpotOnTheSensor() {
        let tall = CGSize(width: 1440, height: 1920)
        // Upright, the sensor lies on its side: the picture's top right is the sensor's top left.
        let p = PicturePoint.onSensor(CGPoint(x: 1, y: 0.5), frame: tall, angle: 90, mirrored: false)
        XCTAssertEqual(p.x, 0.5, accuracy: 0.001)
        XCTAssertEqual(p.y, 0, accuracy: 0.001)
        // The 4:3 picture is the middle of an upright frame.
        let top = PicturePoint.onSensor(CGPoint(x: 0.5, y: 0), frame: tall, angle: 90, mirrored: false)
        XCTAssertEqual(top.x, 0.5 - 1080.0 / 1920 / 2, accuracy: 0.001)
        let m = PicturePoint.onSensor(CGPoint(x: 0.2, y: 0.5), frame: CGSize(width: 1920, height: 1440), angle: 0, mirrored: true)
        XCTAssertEqual(m.x, 0.8, accuracy: 0.001)
    }

    func testKeysAreBigEnoughAndNeverOverlap() throws {
        let row = (0..<7).map { CGRect(x: CGFloat($0) * 30, y: 0, width: 24, height: 20) }
        let t = MachinePhotos.touchRects(row)
        for (i, a) in t.enumerated() {
            XCTAssertTrue(a.contains(row[i]))
            XCTAssertEqual(a.height, 44, accuracy: 0.01)
            for b in t.dropFirst(i + 1) { XCTAssertLessThan(a.intersection(b).width, 0.01) }
        }
        for m in Machine.all {
            let photos = try XCTUnwrap(MachinePhotos.load(m), m.id)
            XCTAssertEqual(photos.stripLayout?.keys.count, m.controls.count, m.id)
            XCTAssertTrue(m.controls.contains(.record) && m.controls.contains(.menu), m.id)
        }
    }

    /// The strip and the tape agree about where everything is.
    func testTheCuttingStripKeepsTimeAndPlace() {
        func c(_ s: Double) -> Clip { Clip(file: UUID().uuidString, duration: s, recordedAt: date(1)) }
        let clips = [c(3), c(600), c(0.5), c(20)]
        let m = StripMap(clips)
        for t in [0, 1.5, 2.99, 3, 300, 602.9, 603, 603.3, 610, 623.5] {
            XCTAssertEqual(m.time(at: m.x(at: t)), t, accuracy: 0.01)
        }
        XCTAssertEqual(m.x(at: 0), 0)
        XCTAssertEqual(m.x(at: 9999), m.width)
        XCTAssertTrue(m.blocks.allSatisfy { $0.width >= 72 && $0.width <= 262 })
        XCTAssertEqual(StripMap([]).time(at: 50), 0)
        // Held where it is, it stays; carried past the ends, it goes to the ends.
        for (i, b) in m.blocks.enumerated() { XCTAssertEqual(m.place(for: b.id, middle: b.x + b.width / 2), i) }
        XCTAssertEqual(m.place(for: clips[3].id, middle: -40), 0)
        XCTAssertEqual(m.place(for: clips[0].id, middle: m.width + 40), 3)
    }

    /// A tape keeps its hand, and its spine never says the year twice.
    func testATapeKeepsTheWayItWasLabelled() {
        var t = Tape(format: .vhsc, minutes: 30, clips: [Clip(file: "a", duration: 3, recordedAt: date(1))])
        XCTAssertEqual(t.hand, Hand(for: t.id))
        XCTAssertLessThanOrEqual(abs(t.hand.tilt), 1.2)
        let year = Calendar.current.component(.year, from: date(1)), two = String(format: "%02d", year % 100)
        t.label = "Pancakes"
        XCTAssertEqual(t.spineYear, "\u{2019}" + two)
        t.label = "Summer '" + two
        XCTAssertNil(t.spineYear)
        t.label = "July \(year)"
        XCTAssertNil(t.spineYear)
        XCTAssertFalse(t.starred)
    }
}
