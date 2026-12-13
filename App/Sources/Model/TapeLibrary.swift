import Foundation
import Observation

/// Every tape you own, and which one is in the camcorder. Stored as JSON next to a
/// folder per tape holding its clips.
@Observable
final class TapeLibrary {
    private(set) var tapes: [Tape] = []
    /// The tape in the camcorder, if any.
    var loadedID: UUID? {
        didSet { UserDefaults.standard.set(loadedID?.uuidString, forKey: "loadedTape") }
    }

    var loaded: Tape? { loadedID.flatMap { tape($0) } }

    static var root: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return docs
    }
    private static var indexURL: URL { root.appendingPathComponent("library.json") }

    init() {
        if let data = try? Data(contentsOf: Self.indexURL),
           let list = try? JSONDecoder().decode([Tape].self, from: data) {
            tapes = list
        }
        if let s = UserDefaults.standard.string(forKey: "loadedTape"), let id = UUID(uuidString: s),
           tapes.contains(where: { $0.id == id }) {
            loadedID = id
        }
    }

    func tape(_ id: UUID) -> Tape? { tapes.first { $0.id == id } }

    func folder(for id: UUID) -> URL {
        let dir = Self.root.appendingPathComponent("Tapes", isDirectory: true).appendingPathComponent(id.uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func url(of clip: Clip, on tape: Tape) -> URL {
        folder(for: tape.id).appendingPathComponent(clip.file)
    }

    /// A fresh blank cassette of this format.
    @discardableResult
    func newTape(format: TapeFormat, minutes: Int = 60) -> Tape {
        let shells = format == .pocket ? 1 : 4
        let t = Tape(format: format, minutes: Tape.lengths.contains(minutes) ? minutes : 60,
                     shell: Int.random(in: 0..<shells))
        tapes.insert(t, at: 0)
        save()
        return t
    }

    func update(_ t: Tape) {
        guard let i = tapes.firstIndex(where: { $0.id == t.id }) else { return }
        tapes[i] = t
        save()
    }

    func append(_ clip: Clip, to id: UUID) {
        guard let i = tapes.firstIndex(where: { $0.id == id }) else { return }
        tapes[i].clips.append(clip)
        save()
    }

    func delete(_ id: UUID) {
        tapes.removeAll { $0.id == id }
        if loadedID == id { loadedID = nil }
        try? FileManager.default.removeItem(at: Self.root.appendingPathComponent("Tapes").appendingPathComponent(id.uuidString))
        save()
    }

    func save() {
        guard let data = try? JSONEncoder().encode(tapes) else { return }
        try? data.write(to: Self.indexURL, options: .atomic)
    }
}
