// How a banner goes onto a printer's paper, and the typing that edits its words. Shared by the
// Mac app and the iPhone and iPad app.
import CoreGraphics
import Foundation

/// How a banner goes onto one printer's paper.
enum PrintPlan {
    /// One long page with the banner running down it: fanfold in an ImageWriter, or a roll in a
    /// receipt printer, where the banner is shrunk to the roll's width. `start` is how far down
    /// the page the banner begins, in inches.
    case strip(page: CGSize, scale: CGFloat, start: CGFloat, fanfold: Bool)
    /// Cut sheets, sideways, a slice of the banner on each, to trim and tape end to end.
    case sheets(paper: CGSize, margin: CGFloat, scale: CGFloat, pages: Int, name: String)

    /// How long the printed banner comes out, in inches.
    func printedLength(_ layout: Layout) -> CGFloat {
        switch self {
        case .strip(_, let s, _, _), .sheets(_, _, let s, _, _): return layout.length * s
        }
    }
    var scale: CGFloat {
        switch self { case .strip(_, let s, _, _), .sheets(_, _, let s, _, _): return s }
    }
    /// The page a strip is printed on, in points. Sheets have none.
    var stripPage: CGSize? {
        if case .strip(let page, _, _, _) = self { return page } else { return nil }
    }

    /// Fanfold 8.5 in across between the perforations: whole sheets, the banner in the middle.
    static func onFanfold(_ layout: Layout) -> PrintPlan {
        .strip(page: CGSize(width: 612, height: Fanfold.paperLength(for: layout.length) * 72), scale: 1,
               start: Fanfold.start(for: layout.length), fanfold: true)
    }
    /// A roll `width` points across: the banner shrunk to fit across it, or across the
    /// `printable` part of it if that is narrower.
    static func onRoll(_ layout: Layout, width: CGFloat, printable: CGFloat = .infinity) -> PrintPlan {
        let s = min(width - 8, printable) / (layout.height * 72)
        return .strip(page: CGSize(width: width, height: layout.length * 72 * s + 36), scale: s, start: 0.25, fanfold: false)
    }
    /// Cut sheets. `paper` is the sheet turned sideways, in points, and `margin` what the printer
    /// leaves blank at each edge.
    static func onSheets(_ layout: Layout, paper: CGSize, margin: CGFloat, name: String) -> PrintPlan {
        let s = min(1, (paper.height - 2 * margin) / (layout.height * 72))
        let pages = max(1, Int(ceil(layout.length * 72 * s / (paper.width - 2 * margin) - 0.001)))
        return .sheets(paper: paper, margin: margin, scale: s, pages: pages, name: name)
    }
}

/// The plan in words: the paper, how big the banner comes out, and what to do.
func describe(_ plan: PrintPlan, _ layout: Layout) -> (paper: String, size: String, heading: String, steps: [String]) {
    let long = feetAndInches(plan.printedLength(layout))
    let tall = String(format: "%.1f", layout.height * plan.scale).replacingOccurrences(of: ".0", with: "")
    func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
    switch plan {
    case .strip(_, _, _, true):
        return ("Continuous fanfold, 9½ in", "\(long) · \(count(layout.sheets, "sheet", "sheets"))", "Before you print",
                ["Load fanfold paper with a fold at the tear bar.",
                 "Leave \(count(layout.sheets, "sheet", "sheets")) free behind the printer."])
    case .strip(let page, _, _, _):
        let mm = Int((page.width / 72 * 25.4).rounded())
        return ("Roll, prints \(mm) mm wide", "\(long) long, \(tall) in tall", "Before you print",
                ["The banner is shrunk to fit across the roll and comes out as one strip.",
                 "Check there is at least \(long) of paper left on the roll."])
    case .sheets(_, _, _, let pages, let name):
        return ("\(name) sheets, sideways", "\(long) long, \(tall) in tall · \(count(pages, "page", "pages"))", "Then tape it together",
                pages == 1 ? ["It fits on one page."]
                : ["Trim the white edge off the left of each page after the first.",
                   "Tape the pages end to end, in the order they print."])
    }
}

/// The paper to show for a plan, in the banner's own inches. The banner's corner is kept on
/// the eighth-inch grid so its cells land on whole pixels.
func paperShape(_ plan: PrintPlan, _ layout: Layout) -> PaperShape {
    func snap(_ v: CGFloat) -> CGFloat { (v * 8).rounded() / 8 }
    switch plan {
    case .strip(_, _, _, true):
        return .fanfold(layout)
    case .strip(let page, let s, let start, _):
        let width = page.width / 72 / s
        return PaperShape(kind: .roll, length: page.height / 72 / s, width: width, start: snap(start / s),
                          top: snap((width - layout.height) / 2))
    case .sheets(let paper, let m, let s, let pages, _):
        let margin = m / 72 / s, slice = (paper.width - 2 * m) / 72 / s, width = paper.height / 72 / s
        return PaperShape(kind: .sheets, length: CGFloat(pages) * slice + 2 * margin, width: width, start: snap(margin),
                          top: snap((width - layout.height) / 2), seams: (1..<max(1, pages)).map { margin + CGFloat($0) * slice })
    }
}

func feetAndInches(_ inches: CGFloat) -> String {
    let i = Int(inches.rounded())
    return i < 12 ? "\(i) in" : i % 12 == 0 ? "\(i / 12) ft" : "\(i / 12) ft \(i % 12) in"
}

/// The banner's words with the typing caret and the selection, and the edits a keyboard makes.
struct Typing {
    var text: String
    var caret: Int               // typing goes in before this character
    var anchor: Int?             // the other end of the selection, if any
    static let limit = 60        // the most characters a banner holds

    var selection: Range<Int>? {
        let n = text.count
        guard let a = anchor, a != caret else { return nil }
        return max(0, min(n, min(a, caret)))..<max(0, min(n, max(a, caret)))
    }

    /// Types `s` at the caret, over the selection if there is one. False when nothing could go in.
    mutating func insert(_ s: String) -> Bool {
        var chars = Array(text)
        var at = min(caret, chars.count)
        let sel = selection
        if let sel { chars.removeSubrange(sel); at = sel.lowerBound }
        let add = Array(s.filter { !$0.isNewline && $0 != "\t" }.prefix(max(0, Typing.limit - chars.count)))
        if add.isEmpty && sel == nil { return false }
        anchor = nil
        chars.insert(contentsOf: add, at: at)
        caret = at + add.count
        text = String(chars)
        return true
    }

    /// A click or tap before character `i`: once puts the caret there (or stretches the selection
    /// to it with `extend`), twice selects the word, three times everything.
    mutating func press(at i: Int, clicks: Int, extend: Bool = false) {
        let chars = Array(text)
        if clicks >= 3 {
            anchor = 0; caret = chars.count
        } else if clicks == 2 {
            var a = min(i, chars.count), b = a
            while a > 0, chars[a - 1] != " " { a -= 1 }
            while b < chars.count, chars[b] != " " { b += 1 }
            anchor = a; caret = b
        } else if extend {
            if anchor == nil { anchor = caret }
            caret = i
        } else {
            anchor = nil; caret = i
        }
    }

    /// Carries out an editing command by its AppKit name, such as "moveWordLeft:" or
    /// "deleteBackward:". For "copy:" and "cut:" it returns the text for the clipboard.
    mutating func perform(_ command: String) -> String? {
        var chars = Array(text)
        let n = chars.count
        var name = command
        let extend = name.hasSuffix("AndModifySelection:")
        if extend { name = name.replacingOccurrences(of: "AndModifySelection:", with: ":") }
        func wordStart(_ from: Int) -> Int {
            var i = from
            while i > 0, chars[i - 1] == " " { i -= 1 }
            while i > 0, chars[i - 1] != " " { i -= 1 }
            return i
        }
        func wordEnd(_ from: Int) -> Int {
            var i = from
            while i < n, chars[i] == " " { i += 1 }
            while i < n, chars[i] != " " { i += 1 }
            return i
        }
        let sel = selection, at = max(0, min(n, caret))
        func move(to i: Int) {
            if extend { if anchor == nil { anchor = at } } else { anchor = nil }
            caret = max(0, min(n, i))
        }
        func delete(_ r: Range<Int>) {
            guard !r.isEmpty else { return }
            chars.removeSubrange(r); anchor = nil; caret = r.lowerBound; text = String(chars)
        }
        switch name {
        case "moveLeft:", "moveBackward:":
            if let sel, !extend { move(to: sel.lowerBound) } else { move(to: at - 1) }
        case "moveRight:", "moveForward:":
            if let sel, !extend { move(to: sel.upperBound) } else { move(to: at + 1) }
        case "moveWordLeft:", "moveWordBackward:": move(to: wordStart(at))
        case "moveWordRight:", "moveWordForward:": move(to: wordEnd(at))
        case "moveToBeginningOfLine:", "moveToLeftEndOfLine:", "moveUp:", "moveToBeginningOfDocument:",
             "moveToBeginningOfParagraph:", "scrollToBeginningOfDocument:", "moveParagraphBackward:":
            move(to: 0)
        case "moveToEndOfLine:", "moveToRightEndOfLine:", "moveDown:", "moveToEndOfDocument:",
             "moveToEndOfParagraph:", "scrollToEndOfDocument:", "moveParagraphForward:":
            move(to: n)
        case "deleteBackward:": delete(sel ?? max(0, at - 1)..<at)
        case "deleteForward:": delete(sel ?? at..<min(n, at + 1))
        case "deleteWordBackward:": delete(sel ?? wordStart(at)..<at)
        case "deleteWordForward:": delete(sel ?? at..<wordEnd(at))
        case "deleteToBeginningOfLine:": delete(sel ?? 0..<at)
        case "deleteToEndOfLine:": delete(sel ?? at..<n)
        case "selectAll:": anchor = 0; caret = n
        case "copy:", "cut:":
            guard let sel else { return nil }
            let copied = String(chars[sel])
            if name == "cut:" { delete(sel) }
            return copied
        default: break
        }
        return nil
    }
}
