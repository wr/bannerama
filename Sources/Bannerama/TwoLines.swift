// A second line of words under the first, so "Happy Birthday" can sit over a name. The two lines
// share the strip's height in one of five splits; the banner is as long as the longer line.
import CoreGraphics
import Foundation

/// How two lines share the banner's height: the first line's size over the second's.
enum LineSplit: String, CaseIterable, Hashable, Codable {
    case extraSmallOverExtraLarge, smallOverLarge, equal, largeOverSmall, extraLargeOverExtraSmall
    var name: String {
        switch self {
        case .extraSmallOverExtraLarge: return "Extra Small over Extra Large"
        case .smallOverLarge: return "Small over Large"
        case .equal: return "Same Size"
        case .largeOverSmall: return "Large over Small"
        case .extraLargeOverExtraSmall: return "Extra Large over Extra Small"
        }
    }
    /// The first line's share of the height.
    var share: CGFloat {
        switch self {
        case .extraSmallOverExtraLarge: return 1.0 / 4
        case .smallOverLarge: return 1.0 / 3
        case .equal: return 1.0 / 2
        case .largeOverSmall: return 2.0 / 3
        case .extraLargeOverExtraSmall: return 3.0 / 4
        }
    }
}

/// Where the shorter of two lines sits along the banner.
enum LineAlign: String, CaseIterable, Hashable, Codable {
    case left, center, right
    var name: String { rawValue.capitalized }
}

extension Banner {
    /// Both lines' words, for a title or a menu.
    var title: String { text2.isEmpty ? text : text.isEmpty ? text2 : "\(text) \(text2)" }
    /// Nothing typed on either line.
    var isBlank: Bool { text.isEmpty && text2.isEmpty }
    /// The words on a line: 0 is the first, 1 the second.
    subscript(line: Int) -> String {
        get { line == 0 ? text : text2 }
        set { if line == 0 { text = newValue } else { text2 = newValue } }
    }
}

/// One line's place on the banner: the rows its letters fill, and where the typing caret sits
/// before each character and after the last, in cells.
struct LineBand {
    var top: Int
    var rows: Int
    var carets: [CGFloat]
}

extension Layout {
    /// Clear rows between two lines.
    static let lineGap = 3

    /// Lays out a banner's two lines. Each line is laid out by itself, as a one-line banner whose
    /// letters are as tall as its share of the height, then set in place over or under the other.
    func layoutTwoLines() {
        let b = banner
        let room = letterRows - Layout.lineGap
        let first = max(4, Int((CGFloat(room) * b.split.share).rounded(.down)))
        let second = max(4, Int((CGFloat(room) * (1 - b.split.share)).rounded(.down)))
        let outline = BitFonts.font(b.font) == nil
        var lines: [(layout: Layout, k: CGFloat, top: Int, rows: Int, width: Int)] = []
        for (text, rows, top) in [(b.text, first, letterTop), (b.text2, second, letterTop + letterRows - second)] {
            // A line in an outline font is drawn in half-size squares unless it is nearly as tall
            // as a banner's only line, so thin strokes and small counters still read. A bitmap font's own pixels scale to any height.
            let k = outline && rows < 40 ? 2 : 1
            var one = b
            one.text = text; one.text2 = ""; one.left = nil; one.right = nil
            let L = Layout(one, lineRows: rows * k)
            // a line by itself keeps two cells clear at each end
            lines.append((L, CGFloat(k), top, rows, Int(ceil(CGFloat(L.cols - 4) / CGFloat(k)))))
        }
        let start = 2 + (b.left == nil ? 0 : picCells + 5)
        let width = lines.map(\.width).max() ?? 0
        for line in lines {
            let spare = width - line.width
            let dx = CGFloat(start + (b.align == .left ? 0 : b.align == .center ? spare / 2 : spare))
            for l in line.layout.letters {
                letters.append((dx + (l.x0 - 2) / line.k, l.q / line.k, l.cells, l.top, l.bottom, l.edge, CGFloat(line.top)))
            }
            bands.append(LineBand(top: line.top, rows: line.rows, carets: line.layout.carets.map { dx + ($0 - 2) / line.k }))
        }
        carets = bands[0].carets
        cols = start + width + 2 + (b.right == nil ? 0 : picCells + 5)
    }

    /// A line's rows and carets. A one-line banner has only line 0.
    func band(_ line: Int) -> LineBand {
        if bands.isEmpty { return LineBand(top: letterTop, rows: letterRows, carets: carets) }
        return bands[max(0, min(line, bands.count - 1))]
    }

    /// The line at `y` cells down from the banner's top edge.
    func line(atRow y: CGFloat) -> Int {
        guard bands.count == 2 else { return 0 }
        let between = CGFloat(bands[0].top + bands[0].rows + bands[1].top) / 2
        return y < between ? 0 : 1
    }

    /// The caret in `line` nearest to `x` cells along the banner.
    func caret(in line: Int, nearest x: CGFloat) -> Int {
        let c = band(line).carets
        return c.indices.min { abs(c[$0] - x) < abs(c[$1] - x) } ?? 0
    }
}

/// Where an editing command takes the caret when it moves from one line to the other: Return or
/// the down arrow from the first line, the up arrow from the second, and Delete at the start of
/// an empty second line. Nil when the command stays in its line.
func crossLines(_ command: String, line: Int, caret: Int, selecting: Bool, banner: Banner, layout: Layout) -> (line: Int, caret: Int)? {
    let carets = layout.band(line).carets
    let x = carets.isEmpty ? 0 : carets[max(0, min(caret, carets.count - 1))]
    switch command {
    case "insertNewline:", "insertLineBreak:", "insertNewlineIgnoringFieldEditor:":
        // Return goes on typing at the end of the second line
        return line == 0 ? (1, banner.text2.count) : nil
    case "moveDown:":
        if line != 0 { return nil }
        return (1, banner.text2.isEmpty ? 0 : layout.caret(in: 1, nearest: x))
    case "moveUp:":
        return line == 1 ? (0, layout.caret(in: 0, nearest: x)) : nil
    case "deleteBackward:":
        return line == 1 && caret == 0 && !selecting && banner.text2.isEmpty ? (0, banner.text.count) : nil
    default:
        return nil
    }
}

// MARK: for checking

extension Banner {
    /// The banner with the words and look named in the environment, for checking without typing:
    /// BANNERAMA_TEXT, BANNERAMA_TEXT2, BANNERAMA_SPLIT (0 to 4), BANNERAMA_ALIGN (left, center
    /// or right), BANNERAMA_FONT, BANNERAMA_NOTRIM.
    func with(_ env: [String: String]) -> Banner {
        var b = self
        if let t = env["BANNERAMA_TEXT"] { b.text = t }
        if let t = env["BANNERAMA_TEXT2"] { b.text2 = t }
        if let i = env["BANNERAMA_SPLIT"].flatMap({ Int($0) }), LineSplit.allCases.indices.contains(i) { b.split = LineSplit.allCases[i] }
        if let a = env["BANNERAMA_ALIGN"].flatMap({ LineAlign(rawValue: $0) }) { b.align = a }
        if let f = env["BANNERAMA_FONT"] { b.font = f }
        if env["BANNERAMA_NOTRIM"] != nil { b.trim = .none }
        return b
    }

    /// Two lines in every split, in a bitmap font, a bold font and a thin one, to check they read.
    static func twoLineSamples(mono: Bool) -> [(String, Layout)] {
        ["BIT:Chicago", "Rockwell-Bold", "Didot-Bold"].filter { f in fonts.contains { $0.ps == f } }.flatMap { font in
            LineSplit.allCases.map { split in
                (split.name, Layout(Banner(text: "Happy Birthday", font: font, fill: split == .equal ? .tile("Hearts") : .rainbow,
                                           trim: split == .smallOverLarge ? .none : .ribbon, left: "Cake", right: nil, mono: mono,
                                           text2: "Grandma Jo", split: split)))
            }
        }
    }
}
