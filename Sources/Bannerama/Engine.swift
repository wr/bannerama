// Proof of concept: a one-line banner in the manner of The Print Shop. Blocky letters on a
// coarse grid, a trim along both edges, a picture at each end. Units are inches, y down.
import CoreGraphics
import CoreText
import Foundation

struct Ink: Hashable {
    let name: String
    let r: CGFloat, g: CGFloat, b: CGFloat          // as it looks on paper
    let pr: CGFloat, pg: CGFloat, pb: CGFloat       // what the printer is sent: the pure ink
    func color(forPrint: Bool) -> CGColor {
        forPrint ? CGColor(srgbRed: pr, green: pg, blue: pb, alpha: 1) : CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }
    static let black   = Ink(name: "Black",  r: 0.15, g: 0.14, b: 0.17, pr: 0, pg: 0, pb: 0)
    static let yellow  = Ink(name: "Yellow", r: 0.98, g: 0.81, b: 0.13, pr: 1, pg: 1, pb: 0)
    static let magenta = Ink(name: "Red",    r: 0.84, g: 0.21, b: 0.48, pr: 1, pg: 0, pb: 1)
    static let cyan    = Ink(name: "Blue",   r: 0.13, g: 0.54, b: 0.82, pr: 0, pg: 1, pb: 1)
    static let orange  = Ink(name: "Orange", r: 0.90, g: 0.33, b: 0.19, pr: 1, pg: 0, pb: 0)   // yellow + magenta
    static let green   = Ink(name: "Green",  r: 0.24, g: 0.60, b: 0.33, pr: 0, pg: 1, pb: 0)   // yellow + cyan
    static let violet  = Ink(name: "Purple", r: 0.38, g: 0.28, b: 0.62, pr: 0, pg: 0, pb: 1)   // magenta + cyan
    static let paper = CGColor(srgbRed: 0.992, green: 0.986, blue: 0.968, alpha: 1)
    /// In black and white, whether the pattern dot at (i, j) is inked. Each ink has its own
    /// pattern. None is more than half black and the darker ones are coarse, because ink
    /// spreads on paper and finer or denser patterns fill in to solid black.
    static func monoDot(_ ink: Ink, _ i: Int, _ j: Int) -> Bool {
        let a = ((i % 8) + 8) % 8, b = ((j % 8) + 8) % 8
        switch ink {
        case violet: return a % 4 == 0 || b % 4 == 0                        // a grid
        case magenta: return (a + b) % 4 < 2                                // thick diagonals
        case green: return (a / 2 + b / 2) % 2 == 0                         // coarse checks
        case cyan: return b % 2 == 0                                        // lines along the banner
        case orange: return (a + 8 - b) % 4 == 0                            // thin diagonals, the other way
        case yellow: return (a % 4 == 0 && b % 4 == 0) || (a % 4 == 2 && b % 4 == 2)   // sparse dots
        default: return true
        }
    }
    static let solids: [Ink] = [black, magenta, orange, yellow, green, cyan, violet]
    /// Top to bottom in each letter, the old Apple logo's order.
    static let rainbow: [Ink] = [green, yellow, orange, magenta, violet, cyan]
}

enum Fill: Hashable {
    case solid(Ink)
    case rainbow
    case tile(String)            // each letter pixel drawn as a tiny picture
    var name: String {
        switch self {
        case .solid(let i): return i.name
        case .rainbow: return "Rainbow"
        case .tile(let n): return n
        }
    }
    static let all: [Fill] = Ink.solids.map { .solid($0) } + [.rainbow] + Art.tileNames.map { .tile($0) }
}

enum Trim: String, CaseIterable, Hashable {
    case none = "None", ribbon = "Ribbon", lines = "Lines", checks = "Checks"
    case stripes = "Candy Stripe", dots = "Dots", zigzag = "Zigzag", bars = "Rainbow"
}

struct Banner: Equatable {
    var text = "Happy Birthday"
    var font = BitFonts.all.isEmpty ? "Georgia-Bold" : "BIT:Windy"
    var fill: Fill = .rainbow
    var trim: Trim = .ribbon
    var left: String? = "Cake"
    var right: String? = "Cake"
    /// Black and white: every color becomes its own black pattern, with no grays, which prints
    /// crisply on a thermal or one-color printer.
    var mono = false
    /// A second line under the first. Empty for a one-line banner.
    var text2 = ""
    /// How two lines share the height, and where the shorter one sits.
    var split = LineSplit.equal
    var align = LineAlign.center

    /// Fonts that come with the system. Not every one is on every device (an iPhone has fewer
    /// than a Mac), so the menu shows only the ones that are there.
    static let systemFontGroups: [(name: String, fonts: [(name: String, ps: String)])] = allSystemFontGroups
        .map { (name: $0.name, fonts: $0.fonts.filter { installed($0.ps) }) }.filter { !$0.fonts.isEmpty }
    static func installed(_ ps: String) -> Bool {
        CTFontCopyPostScriptName(CTFontCreateWithName(ps as CFString, 12, nil)) as String == ps
    }
    static let allSystemFontGroups: [(name: String, fonts: [(name: String, ps: String)])] = [
        ("Classic", [("Georgia", "Georgia-Bold"), ("Rockwell", "Rockwell-Bold"), ("Clarendon", "Superclarendon-Black"),
                     ("Typewriter", "AmericanTypewriter-Bold"), ("Didot", "Didot-Bold"), ("Baskerville", "Baskerville-Bold"),
                     ("Copperplate", "Copperplate-Bold")]),
        ("Bold", [("Futura", "Futura-Bold"), ("Arial Black", "Arial-Black"), ("Gill Sans Ultra", "GillSans-UltraBold"),
                  ("Rounded", "ArialRoundedMTBold"), ("Helvetica", "Helvetica-Bold"), ("Impact", "Impact"),
                  ("Phosphate", "Phosphate-Solid")]),
        ("Retro", [("Krungthep", "Krungthep"), ("Silom", "Silom"), ("Monaco", "Monaco"), ("Geneva", "Geneva"),
                   ("Courier", "Courier-Bold"), ("PT Mono", "PTMono-Bold"), ("Herculanum", "Herculanum")]),
        ("Fun", [("Marker", "MarkerFelt-Wide"), ("Chalk", "Chalkduster"), ("Chalkboard", "ChalkboardSE-Bold"),
                 ("Comic Sans", "ComicSansMS-Bold"), ("Noteworthy", "Noteworthy-Bold"),
                 ("Sign Painter", "SignPainter-HouseScript"), ("Luminari", "Luminari-Regular"),
                 ("Trattatello", "Trattatello"), ("Papyrus", "Papyrus")]),
    ]
    static let scripts: Set<String> = ["SignPainter-HouseScript"]
    /// The bitmap fonts first when the app has them; they replace the look-alikes.
    static let fontGroups: [(name: String, fonts: [(name: String, ps: String)])] = BitFonts.all.isEmpty
        ? systemFontGroups
        : [(name: "Classic Mac", fonts: BitFonts.all.map { (name: $0.name, ps: BitFonts.prefix + $0.name) })]
            + systemFontGroups.filter { $0.name != "Retro" }
    static var fonts: [(name: String, ps: String)] { fontGroups.flatMap { $0.fonts } }
    /// A ready-made banner whose font is not on this device takes the usual font instead.
    static let readyMade: [Banner] = allReadyMade.map { b in
        var b = b
        if !fonts.contains(where: { $0.ps == b.font }) { b.font = Banner().font }
        return b
    }
    static let allReadyMade: [Banner] = [
        Banner(),
        Banner(text: "Welcome Home", font: "Rockwell-Bold", fill: .solid(.cyan), trim: .lines, left: "Heart", right: "Heart"),
        Banner(text: "Go Team!", font: "Impact", fill: .solid(.orange), trim: .checks, left: "Star", right: "Star"),
        Banner(text: "Yard Sale Today", font: "AmericanTypewriter-Bold", fill: .solid(.black), trim: .none, left: "Sun", right: nil),
        Banner(text: "Congratulations", font: "Didot-Bold", fill: .tile("Stars"), trim: .ribbon, left: "Balloons", right: "Present"),
        Banner(text: "Be Mine", font: "MarkerFelt-Wide", fill: .tile("Hearts"), trim: .none, left: "Heart", right: "Heart"),
        Banner(text: "Welcome to Macintosh", font: "BIT:Windy", fill: .solid(.black), trim: .none, left: "Computer", right: nil),
        Banner(text: "Happy New Year", font: "BIT:Ransom", fill: .rainbow, trim: .dots, left: "Firework", right: "Firework"),
        Banner(text: "Happy Halloween", font: "BIT:Thames", fill: .solid(.orange), trim: .zigzag, left: "Pumpkin", right: "Ghost"),
        Banner(text: "Merry Christmas", font: "BIT:Lagoon", fill: .tile("Trees"), trim: .stripes, left: "Tree", right: "Snowman"),
        Banner(text: "Bake Sale", font: "SignPainter-HouseScript", fill: .solid(.magenta), trim: .stripes, left: "Cake", right: "Coffee Cup"),
        Banner(text: "Lost Cat", font: "Arial-Black", fill: .solid(.black), trim: .checks, left: "Cat", right: nil),
        Banner(text: "Science Fair", font: "BIT:Leman 12", fill: .solid(.cyan), trim: .bars, left: "Rocket", right: "Lightning"),
        Banner(text: "Garage Band Tonight", font: "Phosphate-Solid", fill: .tile("Stripes"), trim: .none, left: "Music Notes", right: "Music Notes"),
        Banner(text: "It's a Girl!", font: "ArialRoundedMTBold", fill: .tile("Dots"), trim: .dots, left: "Balloons", right: "Heart"),
        Banner(text: "Bon Voyage", font: "BIT:Hudson", fill: .solid(.violet), trim: .lines, left: "Rocket", right: "Sun"),
        Banner(text: "Happy Birthday", font: "BIT:Windy", fill: .rainbow, trim: .ribbon, left: "Balloons", right: "Cake",
               text2: "Grandma", split: .smallOverLarge),
        Banner(text: "Congratulations", font: "Rockwell-Bold", fill: .solid(.violet), trim: .dots, left: "Star", right: "Star",
               text2: "Class of 2027"),
        Banner(text: "Welcome", font: "Futura-Bold", fill: .solid(.green), trim: .lines, left: "Sun", right: nil,
               text2: "to the neighborhood", split: .largeOverSmall),
    ]
    /// A new look for the same words, never the one it has now.
    func surprised() -> Banner {
        var b = self
        repeat {
            b.font = Banner.fonts.randomElement()!.ps
            b.fill = Fill.all.randomElement()!
            b.trim = Trim.allCases.randomElement()!
            b.left = Art.pictureNames.randomElement()!
            b.right = Bool.random() ? b.left : Art.pictureNames.randomElement()!
        } while b == self
        return b
    }
}

enum Art {
    // Stand-in pixel art, one character per pixel: . paper, k black, y yellow, m magenta (red),
    // c cyan (blue), o orange, g green, v violet (purple).
    static var pictureNames: [String] { groups.flatMap { $0.pictures } }
    /// The drawn pictures, then the classic Mac picture fonts when they are on this Mac.
    static let groups: [(name: String, pictures: [String])] = Pictures.groups + BitFonts.pictureGroups
    static let pictures: [String: [String]] = Pictures.art.merging(BitFonts.pictureArt) { a, _ in a }
    static let tileNames = ["Hearts", "Stars", "Trees", "Checks", "Stripes", "Dots"]
    /// The ink that outlines letters filled with each pattern.
    static let tileOutline: [String: Ink] = ["Hearts": .magenta, "Stars": .black, "Trees": .green, "Checks": .cyan,
                                             "Stripes": .violet, "Dots": .orange]
    static let tiles: [String: [String]] = [
        "Hearts": ["mm.mm", "mmmmm", "mmmmm", ".mmm.", "..m.."],
        "Stars":  ["..y..", "yyyyy", ".yyy.", "yy.yy", "y...y"],
        "Trees":  ["..g..", ".ggg.", "ggggg", ".ggg.", "..o.."],
        "Checks": ["ccc..", "ccc..", "ccc..", "...cc", "...cc"],
        "Stripes": ["v..mm", "..mmv", ".mmv.", "mmv..", "mv..m"],
        "Dots":    [".oo..", "oooo.", "oooo.", ".oo..", "....."],
    ]
    static func ink(_ ch: Character) -> Ink? {
        switch ch {
        case "k": return .black
        case "y": return .yellow
        case "m": return .magenta
        case "c": return .cyan
        case "o": return .orange
        case "g": return .green
        case "v": return .violet
        default: return nil
        }
    }
}

/// Letter pixels for one banner: a grid `rows` tall, a column per cell along the banner.
final class Layout {
    let banner: Banner
    let rows = 64                    // cells across the strip
    let cell: CGFloat = 0.125        // inches per cell: 64 cells = 8 in
    let trimRows = 4                 // how deep the trim is at each edge
    let picCells = 48                // a picture's side: 6 in
    /// The letters' band. With no trim the letters grow to fill the strip.
    var letterTop: Int { banner.trim == .none ? 2 : trimRows + 3 }
    var letterRows: Int { lineRows ?? rows - 2 * letterTop }
    /// Set when this lays out one line of a two-line banner: how many rows tall its letters are.
    let lineRows: Int?
    /// A two-line banner's lines, first then second. Empty for one line.
    var bands: [LineBand] = []
    var cols = 0
    /// Where the typing caret sits before each character and after the last, in cells.
    var carets: [CGFloat] = []
    /// Each letter's inked squares. `q` is the side of a square in cells: 1 for outline fonts,
    /// more for a bitmap font, whose own pixels are scaled up to fill the band. `y` is the row
    /// its band starts at.
    var letters: [(x0: CGFloat, q: CGFloat, cells: [(Int, Int)], top: Int, bottom: Int, edge: Set<Int>, y: CGFloat)] = []
    var height: CGFloat { CGFloat(rows) * cell }
    var length: CGFloat { CGFloat(cols) * cell }
    var sheets: Int { Int(Fanfold.paperLength(for: length) / Fanfold.sheet) }
    var lengthText: String { let i = Int(length.rounded()); return i < 12 ? "\(i) in" : "\(i / 12) ft \(i % 12) in" }

    /// `open` keeps room for a second line that has nothing typed on it yet.
    init(_ b: Banner, open: Bool = false, lineRows: Int? = nil) {
        banner = b
        self.lineRows = lineRows
        if lineRows == nil, open || !b.text2.isEmpty { layoutTwoLines(); return }
        if let bits = BitFonts.font(b.font) { layoutBits(bits); return }
        let lr = letterRows
        let probe = CTFontCreateWithName(b.font as CFString, 100, nil)
        func glyph(_ ch: Character, _ font: CTFont) -> CGGlyph? {
            var u = Array(String(ch).utf16); var g = [CGGlyph](repeating: 0, count: u.count)
            return CTFontGetGlyphsForCharacters(font, &u, &g, u.count) ? g[0] : nil
        }
        // Size and place the letters by their ink, not the font's own line height, so every font
        // sits in the middle: from the lowest descender in this message (or the baseline) up to
        // its tallest letter (or the height of a capital).
        // The top is measured over every letter and digit, so typing a tall letter never resizes
        // the banner; only the first letter that hangs below the line does.
        var top = CTFontGetCapHeight(probe), bottom: CGFloat = 0
        for ch in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789" {
            guard var g = glyph(ch, probe) else { continue }
            top = max(top, CTFontGetBoundingRectsForGlyphs(probe, .horizontal, &g, nil, 1).maxY)
        }
        for ch in b.text where ch != " " {
            guard var g = glyph(ch, probe) else { continue }
            let box = CTFontGetBoundingRectsForGlyphs(probe, .horizontal, &g, nil, 1)
            if box.isEmpty { continue }
            top = max(top, box.maxY); bottom = min(bottom, box.minY)
        }
        let scale = CGFloat(lr) / (top - bottom)
        let font = CTFontCreateCopyWithAttributes(probe, 100 * scale, nil, nil)
        let baseline = -bottom * scale                 // cells from the band's bottom edge
        var space = glyph(" ", font) ?? 0
        let spaceWidth = max(CGFloat(lr) * 0.3, CGFloat(CTFontGetAdvancesForGlyphs(font, .horizontal, &space, nil, 1)))

        // a script's letters join up, so it keeps the font's own spacing
        let joined = Banner.scripts.contains(b.font)
        var x = CGFloat(2 + (b.left == nil ? 0 : picCells + 5))
        var inkEnd = Int(x) - 3
        var rowRight = [Int](repeating: Int.min, count: lr)     // the last inked column so far, row by row
        for ch in b.text {
            carets.append(x)
            guard ch != " ", var g = glyph(ch, font) else { x += spaceWidth; continue }
            let adv = CGFloat(CTFontGetAdvancesForGlyphs(font, .horizontal, &g, nil, 1))
            let box = CTFontGetBoundingRectsForGlyphs(font, .horizontal, &g, nil, 1)
            guard let path = CTFontCreatePathForGlyph(font, g, nil), !box.isEmpty else { x += adv; continue }
            // rasterize at one pixel per cell; a cell is inked when the letter covers half of it
            let pad = 2 - Int(floor(min(0, box.minX)))
            let w = Int(ceil(max(adv, box.maxX))) + pad + 2
            let ctx = CGContext(data: nil, width: w, height: lr, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            ctx.setFillColor(gray: 0, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w, height: lr))
            ctx.translateBy(x: CGFloat(pad), y: baseline)
            ctx.addPath(path); ctx.setFillColor(gray: 1, alpha: 1); ctx.fillPath()
            let data = ctx.data!.assumingMemoryBound(to: UInt8.self)
            var cells: [(Int, Int)] = []; var t = lr, bot = 0, minC = w, maxC = 0
            for r in 0..<lr {
                for c in 0..<w where data[r * ctx.bytesPerRow + c] > 120 {
                    cells.append((c, r)); t = min(t, r); bot = max(bot, r); minC = min(minC, c); maxC = max(maxC, c)
                }
            }
            if cells.isEmpty { x += adv; continue }
            // Keep two clear cells between one letter's ink and the next, so tight fonts stay
            // readable. It is measured row by row (and one row either side), so a tail that swings
            // under its neighbour does not push the two apart.
            var lefts = [Int](repeating: Int.max, count: lr), rights = [Int](repeating: Int.min, count: lr)
            for (c, r) in cells { lefts[r] = min(lefts[r], c); rights[r] = max(rights[r], c) }
            var x0 = Int(x.rounded()) - pad
            if !joined {
                var d = 0
                for r in 0..<lr where lefts[r] != Int.max {
                    for rr in max(0, r - 1)...min(lr - 1, r + 1) where rowRight[rr] != Int.min {
                        d = max(d, rowRight[rr] + 3 - (x0 + lefts[r]))
                    }
                }
                if d > 0 { x0 += d; x += CGFloat(d); carets[carets.count - 1] += CGFloat(d) }
            }
            for r in 0..<lr where rights[r] != Int.min { rowRight[r] = max(rowRight[r], x0 + rights[r]) }
            inkEnd = max(inkEnd, x0 + maxC)
            // the cells on the letter's rim, two deep, for fills that need an outline
            var edge = Set<Int>()
            if case .tile = b.fill {
                let inside = Set(cells.map { $0.0 &* 4096 &+ $0.1 })
                for (c, r) in cells {
                    var rim = false
                    for dc in -2...2 { for dr in -2...2 where abs(dc) + abs(dr) <= 2 && !inside.contains((c + dc) &* 4096 &+ (r + dr)) { rim = true } }
                    if rim { edge.insert(c &* 4096 &+ r) }
                }
            }
            letters.append((CGFloat(x0), 1, cells, t, bot, edge, CGFloat(letterTop)))
            x += adv
        }
        carets.append(x)
        cols = max(Int(ceil(x)), inkEnd + 1) + 2 + (b.right == nil ? 0 : picCells + 5)
    }

    /// A bitmap font: its pixels become squares that fill the band. Letters use the spacing built
    /// into the font, or sit two pixels from the nearest ink of the one before when it has none.
    private func layoutBits(_ f: BitFont) {
        var bottom = f.ascent                          // rows used: down to the baseline, or the lowest descender
        for ch in banner.text {
            guard let g = f.glyph(ch) else { continue }
            for (r, row) in g.enumerated() where r >= bottom && row.contains(true) { bottom = r + 1 }
        }
        let q = CGFloat(letterRows) / CGFloat(bottom)
        var x = CGFloat(2 + (banner.left == nil ? 0 : picCells + 5))
        var prev: (g: [[Bool]], x: CGFloat)?
        for ch in banner.text {
            guard ch != " ", let g = f.glyph(ch), let width = g.first?.count else {
                carets.append(x); x += CGFloat(f.space + (f.fixed ? 0 : 2)) * q; prev = nil; continue
            }
            var px = x
            if let p = prev, !f.fixed {
                var gap: Int?
                for r in 0..<min(g.count, p.g.count) {
                    if let a = p.g[r].lastIndex(of: true), let b = g[r].firstIndex(of: true) {
                        let d = p.g[r].count - 1 - a + b
                        gap = min(gap ?? d, d)
                    }
                }
                px = p.x + CGFloat(p.g[0].count + 2 - (gap ?? 0)) * q
            }
            carets.append(prev == nil || f.fixed ? px : px - q)
            var cells: [(Int, Int)] = []; var t = g.count, bot = 0
            for (r, row) in g.enumerated() { for (c, on) in row.enumerated() where on { cells.append((c, r)); t = min(t, r); bot = max(bot, r) } }
            var edge = Set<Int>()
            if case .tile = banner.fill {
                func ink(_ c: Int, _ r: Int) -> Bool { r >= 0 && r < g.count && c >= 0 && c < width && g[r][c] }
                for (c, r) in cells where !(ink(c - 1, r) && ink(c + 1, r) && ink(c, r - 1) && ink(c, r + 1)) { edge.insert(c &* 4096 &+ r) }
            }
            letters.append((px, q, cells, t, bot, edge, CGFloat(letterTop)))
            prev = (g, px)
            x = px + CGFloat(width) * q
        }
        carets.append(x)
        cols = Int(ceil(x)) + 2 + (banner.right == nil ? 0 : picCells + 5)
    }

    private func cellRect(_ c: Int, _ r: Int) -> CGRect {
        CGRect(x: CGFloat(c) * cell, y: CGFloat(r) * cell, width: cell, height: cell)
    }

    /// Draws the banner with its top-left at the origin. `forPrint` sends the pure inks.
    /// A black and white banner draws every ink in black, each as its own pattern. `dot` is the
    /// size of the pattern's dots in inches, a quarter of a cell unless it says otherwise.
    func draw(in ctx: CGContext, forPrint: Bool = false, dot: CGFloat? = nil) {
        let mono = banner.mono
        let u = dot ?? cell / 4                            // a pattern dot
        func paint(_ ink: Ink, _ rect: CGRect) {
            guard mono else { ctx.setFillColor(ink.color(forPrint: forPrint)); ctx.fill(rect); return }
            ctx.setFillColor(gray: 0, alpha: 1)
            if ink == .black { ctx.fill(rect); return }
            // dots on one grid across the whole banner, so a pattern runs unbroken from cell to cell
            var j = Int(floor(rect.minY / u + 0.001))
            while CGFloat(j) * u < rect.maxY - 0.0001 {
                var i = Int(floor(rect.minX / u + 0.001))
                while CGFloat(i) * u < rect.maxX - 0.0001 {
                    if Ink.monoDot(ink, i, j) {
                        ctx.fill(CGRect(x: CGFloat(i) * u, y: CGFloat(j) * u, width: u, height: u).intersection(rect))
                    }
                    i += 1
                }
                j += 1
            }
        }
        // trim along both edges, in blocks two cells deep
        if banner.trim != .none {
            for c in 0..<cols {
                for t in 0..<trimRows {
                    let ru = t / 2, cu = c / 4
                    let ink: Ink?
                    switch banner.trim {
                    case .ribbon: ink = (cu % 2 == ru % 2) ? Ink.rainbow[cu % 6] : .black
                    case .lines: ink = ru == 0 ? .magenta : .cyan
                    case .checks: ink = ((c / 2 + ru) % 2 == 0) ? .black : nil
                    case .stripes: ink = ((c + t) / 3 % 2 == 0) ? .magenta : nil
                    case .dots: ink = (t == 1 || t == 2) && (c % 4 == 1 || c % 4 == 2) ? Ink.rainbow[cu % 6] : nil
                    case .zigzag: let ph = c % 6, y = ph < 3 ? ph : 6 - ph; ink = (t == y || t == y - 1) ? .orange : nil
                    case .bars: ink = [Ink.orange, .yellow, .green, .cyan][t]
                    case .none: ink = nil
                    }
                    guard let ink else { continue }
                    paint(ink, cellRect(c, t)); paint(ink, cellRect(c, rows - 1 - t))
                }
            }
        }
        // a picture at each end
        for (name, c0) in [(banner.left, 2), (banner.right, cols - 2 - picCells)] {
            guard let name, let art = Art.pictures[name] else { continue }
            let p = CGFloat(picCells) * cell / CGFloat(art.count)
            let y0 = CGFloat(rows - picCells) / 2 * cell
            for (j, row) in art.enumerated() {
                for (i, ch) in row.enumerated() {
                    guard let ink = Art.ink(ch) else { continue }
                    paint(ink, CGRect(x: CGFloat(c0) * cell + CGFloat(i) * p, y: y0 + CGFloat(j) * p, width: p, height: p))
                }
            }
        }
        // letters; a bitmap font's squares do not sit on the cell grid, so they are drawn hard-edged
        let bits = letters.contains { $0.q != 1 }
        let outline = BitFonts.font(banner.font) == nil
        if bits { ctx.setShouldAntialias(false) }
        defer { if bits && !forPrint { ctx.setShouldAntialias(true) } }
        for L in letters {
            if mono, case .tile(let name) = banner.fill {
                ctx.setFillColor(gray: 0, alpha: 1)
                fillMonoTile(name, L, in: ctx)
                continue
            }
            for (c, r) in L.cells {
                let side = L.q * cell
                let rect = CGRect(x: L.x0 * cell + CGFloat(c) * side, y: L.y * cell + CGFloat(r) * side, width: side, height: side)
                switch banner.fill {
                case .solid(let ink):
                    paint(ink, rect)
                case .rainbow:
                    let span = max(1, L.bottom - L.top + 1)
                    paint(Ink.rainbow[min(5, (r - L.top) * 6 / span)], rect)
                case .tile(let name):
                    // A solid outline keeps the letter's shape; the pattern fills the inside,
                    // repeating across the whole banner, two cells to a pattern pixel.
                    guard let art = Art.tiles[name] else { continue }
                    if L.edge.contains(c &* 4096 &+ r) { paint(Art.tileOutline[name] ?? .black, rect); continue }
                    let n = art.count + 1
                    let i = outline ? ((Int((L.x0 / L.q).rounded()) + c) / 2) % n : (Int((L.x0 / L.q).rounded()) + c) % n
                    let j = outline ? (r / 2) % n : r % n
                    guard j < art.count, i < art[j].count, let ink = Art.ink(Array(art[j])[i]) else { continue }
                    paint(ink, rect)
                }
            }
        }
    }

    /// One letter of a tile fill in black and white: a thin outline with small solid pictures
    /// inside. The color fill's outline is a whole square of a bitmap font deep, which covers a
    /// thin stroke; in one ink that would leave every tile the same solid black.
    private func fillMonoTile(_ name: String, _ L: (x0: CGFloat, q: CGFloat, cells: [(Int, Int)], top: Int, bottom: Int, edge: Set<Int>, y: CGFloat),
                              in ctx: CGContext) {
        guard let art = Art.tiles[name]?.map(Array.init), let left = L.cells.map(\.0).min() else { return }
        let side = L.q * cell, n = art.count + 1
        // small enough for a picture to fit in a bitmap font's stroke, and never finer than a pattern dot
        let p = BitFonts.font(banner.font) == nil ? side : max(cell / 4, min(cell, side / 8))
        let rim = min(p, side)
        let x0 = L.x0 * cell, y0 = L.y * cell
        // the pictures start just inside each letter's own corner, so a letter looks the same wherever it is
        let px = x0 + CGFloat(left) * side + rim, py = y0 + CGFloat(L.top) * side + rim
        let inside = Set(L.cells.map { $0.0 &* 4096 &+ $0.1 })
        for (c, r) in L.cells {
            let rect = CGRect(x: x0 + CGFloat(c) * side, y: y0 + CGFloat(r) * side, width: side, height: side)
            for j in Int(floor((rect.minY - py) / p + 0.001))..<Int(ceil((rect.maxY - py) / p - 0.001)) {
                for i in Int(floor((rect.minX - px) / p + 0.001))..<Int(ceil((rect.maxX - px) / p - 0.001)) {
                    let a = ((i % n) + n) % n, b = ((j % n) + n) % n
                    guard b < art.count, a < art[b].count, art[b][a] != "." else { continue }
                    ctx.fill(CGRect(x: px + CGFloat(i) * p, y: py + CGFloat(j) * p, width: p, height: p).intersection(rect))
                }
            }
            // the outline, along each side and corner that has no ink beyond it
            for dx in -1...1 {
                for dy in -1...1 where (dx != 0 || dy != 0) && !inside.contains((c + dx) &* 4096 &+ (r + dy)) {
                    ctx.fill(CGRect(x: dx > 0 ? rect.maxX - rim : rect.minX, y: dy > 0 ? rect.maxY - rim : rect.minY,
                                    width: dx == 0 ? side : rim, height: dy == 0 ? side : rim))
                }
            }
        }
    }
}

enum Fanfold {
    static let sheet: CGFloat = 11       // inches between folds
    static let strip: CGFloat = 0.5      // tractor strip each side
    static let width: CGFloat = 9.5      // across, strips included
    static let lead: CGFloat = 1.0       // the first inch under the bail

    /// Inches of paper the banner needs, whole sheets.
    static func paperLength(for banner: CGFloat) -> CGFloat { max(1, ceil((banner + lead) / sheet)) * sheet }
    /// Where the banner starts: in the middle of its sheets, and never under the bail.
    static func start(for banner: CGFloat) -> CGFloat { max(lead, (paperLength(for: banner) - banner) / 2) }

    /// The paper with the banner on it, in the banner's own inches. Fanfold has its tractor
    /// strips, holes and folds; a roll is a plain strip; sheets show where each page is taped.
    static func draw(_ layout: Layout, on paper: PaperShape, in ctx: CGContext) {
        let len = paper.length
        ctx.setFillColor(Ink.paper)
        ctx.fill(CGRect(x: 0, y: 0, width: len, height: paper.width))
        // every other sheet a touch darker, so the sheets can be counted
        var edges: [CGFloat] = [0] + paper.seams + [len]
        if paper.kind == .fanfold { edges = stride(from: 0, through: len, by: sheet).map { $0 } }
        for i in edges.indices.dropLast() where i % 2 == 1 {
            ctx.setFillColor(CGColor(gray: 0, alpha: 0.022))
            ctx.fill(CGRect(x: edges[i], y: 0, width: edges[i + 1] - edges[i], height: paper.width))
        }
        ctx.saveGState()
        ctx.translateBy(x: paper.start, y: paper.top)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        layout.draw(in: ctx)
        if paper.kind == .fanfold {
            // the head's passes: faint seams every 8 dots
            ctx.setBlendMode(.sourceAtop)
            ctx.setFillColor(CGColor(gray: 1, alpha: 0.18))
            var x: CGFloat = 0
            while x < layout.length { ctx.fill(CGRect(x: x, y: -1, width: 0.016, height: layout.height + 2)); x += 8.0 / 72 }
            ctx.setBlendMode(.normal)
        }
        ctx.endTransparencyLayer()
        ctx.restoreGState()
        switch paper.kind {
        case .roll: break
        case .sheets:
            // where one page is taped to the next
            ctx.setStrokeColor(CGColor(gray: 0.35, alpha: 0.55)); ctx.setLineWidth(0.02)
            for x in paper.seams { ctx.move(to: CGPoint(x: x, y: 0)); ctx.addLine(to: CGPoint(x: x, y: paper.width)) }
            ctx.strokePath()
        case .fanfold:
            // perforations along the strips and at each fold
            ctx.setStrokeColor(CGColor(gray: 0.55, alpha: 0.55)); ctx.setLineWidth(0.012)
            ctx.setLineDash(phase: 0, lengths: [0.05, 0.035])
            for y in [strip, width - strip] { ctx.move(to: CGPoint(x: 0, y: y)); ctx.addLine(to: CGPoint(x: len, y: y)) }
            ctx.strokePath()
            ctx.setStrokeColor(CGColor(gray: 0.45, alpha: 0.6))
            for fx in edges.dropFirst().dropLast() {
                ctx.move(to: CGPoint(x: fx, y: 0)); ctx.addLine(to: CGPoint(x: fx, y: width))
            }
            ctx.strokePath(); ctx.setLineDash(phase: 0, lengths: [])
            // tractor holes
            var hx: CGFloat = 0.25
            while hx < len {
                for y in [strip / 2, width - strip / 2] {
                    let r = CGRect(x: hx - 0.078, y: y - 0.078, width: 0.156, height: 0.156)
                    ctx.setBlendMode(.clear); ctx.fillEllipse(in: r); ctx.setBlendMode(.normal)
                    ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.12)); ctx.setLineWidth(0.01); ctx.strokeEllipse(in: r)
                }
                hx += 0.5
            }
        }
    }
}

/// The paper a banner is shown on, measured in the banner's own inches, so the banner is drawn
/// the same size on screen whatever it prints on and the paper around it changes.
struct PaperShape: Equatable {
    enum Kind { case fanfold, roll, sheets }
    var kind: Kind
    var length: CGFloat          // along the banner
    var width: CGFloat           // across it
    var start: CGFloat           // where the banner's left edge sits
    var top: CGFloat             // where its top edge sits
    var seams: [CGFloat] = []    // where sheets join

    /// The place along the paper that typing leaves alone, in inches from its left end. Fanfold
    /// keeps the banner in the middle of its sheets, so it grows both ways from there; other
    /// paper grows at its right end.
    var still: CGFloat { kind == .fanfold ? length / 2 : 0 }

    /// How much more paper is drawn past each end than shows, in inches, for `GlidingPaper` to
    /// pull in when the paper gets shorter. Two sheets, so every other one is still the darker.
    static let spare = 2 * Fanfold.sheet
    /// This paper with the spare at each end.
    var withSpare: PaperShape {
        var p = self
        p.length += 2 * Self.spare; p.start += Self.spare; p.seams = seams.map { $0 + Self.spare }
        return p
    }

    static func fanfold(_ layout: Layout) -> PaperShape {
        PaperShape(kind: .fanfold, length: Fanfold.paperLength(for: layout.length), width: Fanfold.width,
                   start: Fanfold.start(for: layout.length),
                   top: Fanfold.strip + (Fanfold.width - 2 * Fanfold.strip - layout.height) / 2)
    }
}

/// A bitmap context, y down, measured in units of `scale` pixels each.
func makeContext(width: Int, height: Int, scale: CGFloat = 1) -> CGContext {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: scale, y: -scale)
    return ctx
}

/// The paper and banner as an image, `ppi` pixels to the inch.
func renderPaper(_ layout: Layout, on paper: PaperShape, ppi: CGFloat) -> CGImage {
    let ctx = makeContext(width: Int((paper.length * ppi).rounded()), height: Int((paper.width * ppi).rounded()), scale: ppi)
    Fanfold.draw(layout, on: paper, in: ctx)
    return ctx.makeImage()!
}

/// A square sample of `banner`'s letters or one picture, on paper, `px` pixels a side.
/// In black and white the sample is `dots` pattern dots across, far coarser than on the banner:
/// at the banner's own size the dots are smaller than a pixel here, and fill in to solid black.
/// `px` should be a multiple of `dots`, so that every dot is whole pixels.
/// A tile fill in black and white is a swatch of its pictures with no letter, because many
/// fonts' strokes are too thin at this size to hold one.
func renderSample(letter: String, font: String, fill: Fill, mono: Bool = false, px: Int, dots: Int) -> CGImage {
    let L = Layout(Banner(text: letter, font: font, fill: fill, trim: .none, left: nil, right: nil, mono: mono))
    let ctx = makeContext(width: px, height: px)
    ctx.setFillColor(Ink.paper); ctx.fill(CGRect(x: 0, y: 0, width: px, height: px))
    if mono, case .tile(let name) = fill, let art = Art.tiles[name]?.map(Array.init) {
        // four pictures across, each with half a clear pixel around it
        let n = art.count + 1, p = CGFloat(px) / CGFloat(4 * n)
        ctx.setFillColor(gray: 0, alpha: 1)
        for j in 0..<(4 * n) {
            for i in 0..<(4 * n) where j % n < art.count && i % n < art[j % n].count && art[j % n][i % n] != "." {
                ctx.fill(CGRect(x: (CGFloat(i) + 0.5) * p, y: (CGFloat(j) + 0.5) * p, width: p, height: p))
            }
        }
        return ctx.makeImage()!
    }
    let s = CGFloat(px) * 0.8 / (CGFloat(L.letterRows) * L.cell)
    var x = (CGFloat(px) - L.length * s) / 2, y = CGFloat(px) * 0.1 - CGFloat(L.letterTop) * L.cell * s
    if mono { x.round(); y.round() }                       // the dots land on pixels
    ctx.translateBy(x: x, y: y)
    ctx.scaleBy(x: s, y: s)
    L.draw(in: ctx, dot: CGFloat(px / dots) / s)
    return ctx.makeImage()!
}

func renderPicture(_ name: String, px: Int) -> CGImage {
    let ctx = makeContext(width: px, height: px)
    ctx.setFillColor(Ink.paper); ctx.fill(CGRect(x: 0, y: 0, width: px, height: px))
    let art = Art.pictures[name] ?? []
    let p = CGFloat(px) * 0.84 / CGFloat(max(1, art.count)), o = CGFloat(px) * 0.08
    for (j, row) in art.enumerated() {
        for (i, ch) in row.enumerated() {
            guard let ink = Art.ink(ch) else { continue }
            ctx.setFillColor(ink.color(forPrint: false))
            ctx.fill(CGRect(x: o + CGFloat(i) * p, y: o + CGFloat(j) * p, width: p, height: p))
        }
    }
    return ctx.makeImage()!
}
