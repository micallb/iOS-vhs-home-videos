import SwiftUI

/// The camcorders' character generator: a 5x7 dot font, drawn by us, used for the
/// burned-in date and for everything shown on the viewfinder.
enum PixelFont {
    static let glyphW = 5, glyphH = 7, advance = 6, lineAdvance = 9

    struct Dot: Hashable { let x: Int; let y: Int }
    struct Layout { let cols: Int; let rows: Int; let dots: [Dot] }

    /// Every lit dot of `lines`, in font-pixel coordinates.
    static func layout(_ lines: [String], alignRight: Bool = false) -> Layout {
        let longest = lines.map(\.count).max() ?? 0
        guard longest > 0 else { return Layout(cols: 0, rows: 0, dots: []) }
        let cols = longest * advance - 1
        let rows = lines.count * lineAdvance - 2
        var dots: [Dot] = []
        for (li, line) in lines.enumerated() {
            let shift = alignRight ? (longest - line.count) * advance : 0
            for (ci, ch) in line.enumerated() {
                guard let rowsOfGlyph = glyph(ch) else { continue }
                for (gy, row) in rowsOfGlyph.enumerated() {
                    for (gx, bit) in row.enumerated() where bit == "#" {
                        dots.append(Dot(x: shift + ci * advance + gx, y: li * lineAdvance + gy))
                    }
                }
            }
        }
        return Layout(cols: cols, rows: rows, dots: dots)
    }

    static func glyph(_ c: Character) -> [String]? {
        if let g = table[c] { return g }
        let up = String(c).uppercased()
        guard up.count == 1, let first = up.first else { return nil }
        return table[first]
    }

    private static let table: [Character: [String]] = [
        "0": [".###.", "#...#", "#..##", "#.#.#", "##..#", "#...#", ".###."],
        "1": ["..#..", ".##..", "..#..", "..#..", "..#..", "..#..", ".###."],
        "2": [".###.", "#...#", "....#", "...#.", "..#..", ".#...", "#####"],
        "3": ["#####", "...#.", "..#..", "...#.", "....#", "#...#", ".###."],
        "4": ["...#.", "..##.", ".#.#.", "#..#.", "#####", "...#.", "...#."],
        "5": ["#####", "#....", "####.", "....#", "....#", "#...#", ".###."],
        "6": ["..##.", ".#...", "#....", "####.", "#...#", "#...#", ".###."],
        "7": ["#####", "....#", "...#.", "..#..", ".#...", ".#...", ".#..."],
        "8": [".###.", "#...#", "#...#", ".###.", "#...#", "#...#", ".###."],
        "9": [".###.", "#...#", "#...#", ".####", "....#", "...#.", ".##.."],
        "A": [".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"],
        "B": ["####.", "#...#", "#...#", "####.", "#...#", "#...#", "####."],
        "C": [".###.", "#...#", "#....", "#....", "#....", "#...#", ".###."],
        "D": ["####.", "#...#", "#...#", "#...#", "#...#", "#...#", "####."],
        "E": ["#####", "#....", "#....", "####.", "#....", "#....", "#####"],
        "F": ["#####", "#....", "#....", "####.", "#....", "#....", "#...."],
        "G": [".###.", "#...#", "#....", "#.###", "#...#", "#...#", ".####"],
        "H": ["#...#", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"],
        "I": [".###.", "..#..", "..#..", "..#..", "..#..", "..#..", ".###."],
        "J": ["..###", "...#.", "...#.", "...#.", "...#.", "#..#.", ".##.."],
        "K": ["#...#", "#..#.", "#.#..", "##...", "#.#..", "#..#.", "#...#"],
        "L": ["#....", "#....", "#....", "#....", "#....", "#....", "#####"],
        "M": ["#...#", "##.##", "#.#.#", "#.#.#", "#...#", "#...#", "#...#"],
        "N": ["#...#", "#...#", "##..#", "#.#.#", "#..##", "#...#", "#...#"],
        "O": [".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."],
        "P": ["####.", "#...#", "#...#", "####.", "#....", "#....", "#...."],
        "Q": [".###.", "#...#", "#...#", "#...#", "#.#.#", "#..#.", ".##.#"],
        "R": ["####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#"],
        "S": [".####", "#....", "#....", ".###.", "....#", "....#", "####."],
        "T": ["#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.."],
        "U": ["#...#", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."],
        "V": ["#...#", "#...#", "#...#", "#...#", "#...#", ".#.#.", "..#.."],
        "W": ["#...#", "#...#", "#...#", "#.#.#", "#.#.#", "#.#.#", ".#.#."],
        "X": ["#...#", "#...#", ".#.#.", "..#..", ".#.#.", "#...#", "#...#"],
        "Y": ["#...#", "#...#", ".#.#.", "..#..", "..#..", "..#..", "..#.."],
        "Z": ["#####", "....#", "...#.", "..#..", ".#...", "#....", "#####"],
        ":": [".....", "..#..", "..#..", ".....", "..#..", "..#..", "....."],
        ".": [".....", ".....", ".....", ".....", ".....", ".##..", ".##.."],
        "/": ["....#", "....#", "...#.", "..#..", ".#...", "#....", "#...."],
        "-": [".....", ".....", ".....", "#####", ".....", ".....", "....."],
        "'": ["..#..", "..#..", ".#...", ".....", ".....", ".....", "....."],
        "+": [".....", "..#..", "..#..", "#####", "..#..", "..#..", "....."],
        "!": ["..#..", "..#..", "..#..", "..#..", "..#..", ".....", "..#.."],
        " ": [".....", ".....", ".....", ".....", ".....", ".....", "....."],
    ]
}

/// Viewfinder text in the character generator's font.
struct PixelText: View {
    let lines: [String]
    var dot: CGFloat = 2
    var color: Color = .white
    var shadow = true
    var alignRight = false

    init(_ text: String, dot: CGFloat = 2, color: Color = .white, shadow: Bool = true, alignRight: Bool = false) {
        self.lines = text.components(separatedBy: "\n")
        self.dot = dot
        self.color = color
        self.shadow = shadow
        self.alignRight = alignRight
    }

    var body: some View {
        let m = PixelFont.layout(lines, alignRight: alignRight)
        let d = dot.isFinite && dot > 0 ? dot : 2
        Canvas { ctx, _ in
            var path = Path()
            for p in m.dots {
                path.addRect(CGRect(x: CGFloat(p.x) * d, y: CGFloat(p.y) * d, width: d, height: d))
            }
            if shadow {
                ctx.fill(path.offsetBy(dx: d * 0.6, dy: d * 0.6), with: .color(.black.opacity(0.75)))
            }
            ctx.fill(path, with: .color(color))
        }
        .frame(width: CGFloat(max(m.cols, 0) + 1) * d, height: CGFloat(max(m.rows, 0) + 1) * d)
        .accessibilityElement()
        .accessibilityLabel(lines.joined(separator: " "))
    }
}
