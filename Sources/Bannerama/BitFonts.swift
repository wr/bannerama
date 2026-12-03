// The classic Mac bitmap fonts (Chicago, Geneva, New York, Monaco), read at launch from
// Fonts/apple.json: the copy inside the app, or the one in the package folder when the Mac app
// is run with `swift run`. They were decoded from Apple system disks:
// the fonts are Apple's.
import Foundation

struct BitFont {
    let height: Int                         // rows in every glyph
    let ascent: Int                         // rows above the baseline
    let space: Int                          // width of a space, in font pixels
    let fixed: Bool                         // glyphs carry their own side spacing; no gap rule
    let glyphs: [Character: [[Bool]]]       // rows of ink, top first

    func glyph(_ ch: Character) -> [[Bool]]? {
        if let g = glyphs[ch] { return g }
        let up = String(ch).uppercased()
        return (up.count == 1 ? glyphs[up.first!] : nil) ?? glyphs["?"]
    }
}

enum BitFonts {
    static let prefix = "BIT:"
    private static let loaded = load()
    /// The lettering fonts. The picture fonts (Cairo, Mobile) are pictures for the banner's ends instead.
    static let all: [(name: String, font: BitFont)] = loaded.filter { !pictureFonts.contains($0.name) }
    static let pictureFonts = ["Cairo", "Mobile"]

    /// Each picture font's drawings as square black pictures, named "Cairo 1", "Cairo 2", …
    private static let pictureSets: [(name: String, pictures: [(String, [String])])] = loaded
        .filter { pictureFonts.contains($0.name) }
        .map { f in
            var out: [(String, [String])] = []
            for ch in f.font.glyphs.keys.sorted() {
                let g = f.font.glyphs[ch]!
                let rows = g.indices.filter { g[$0].contains(true) }
                let cols = (0..<(g.first?.count ?? 0)).filter { c in g.contains { $0[c] } }
                guard let r0 = rows.first, let r1 = rows.last, let c0 = cols.first, let c1 = cols.last,
                      r1 - r0 >= 7, c1 - c0 >= 7 else { continue }
                let n = max(r1 - r0, c1 - c0) + 3, dx = (n - (c1 - c0 + 1)) / 2, dy = (n - (r1 - r0 + 1)) / 2
                var art = [[Character]](repeating: [Character](repeating: ".", count: n), count: n)
                for r in r0...r1 { for c in c0...c1 where g[r][c] { art[r - r0 + dy][c - c0 + dx] = "k" } }
                out.append(("\(f.name) \(out.count + 1)", art.map { String($0) }))
            }
            return (f.name, out)
        }
    static let pictureGroups: [(name: String, pictures: [String])] = pictureSets.map { ($0.name, $0.pictures.map(\.0)) }
    static let pictureArt: [String: [String]] = Dictionary(pictureSets.flatMap(\.pictures)) { a, _ in a }

    static func font(_ id: String) -> BitFont? {
        guard id.hasPrefix(prefix) else { return nil }
        return all.first { $0.name == id.dropFirst(prefix.count) }?.font
    }

    private static func load() -> [(name: String, font: BitFont)] {
        // An app bundle carries the file in its Resources; `swift run` reads it from the package folder.
        let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = ProcessInfo.processInfo.environment["BANNERAMA_FONTFILE"].map { URL(fileURLWithPath: $0) }
            ?? Bundle.main.url(forResource: "apple", withExtension: "json")
            ?? package.appendingPathComponent("Fonts/apple.json")
        guard let data = try? Data(contentsOf: url),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return list.compactMap { f in
            guard let name = f["name"] as? String, let h = f["height"] as? Int, let a = f["ascent"] as? Int,
                  let raw = f["glyphs"] as? [String: [String]] else { return nil }
            var glyphs: [Character: [[Bool]]] = [:]
            for (k, rows) in raw where k.count == 1 { glyphs[k.first!] = rows.map { $0.map { $0 == "#" } } }
            return (name, BitFont(height: h, ascent: a, space: min(f["space"] as? Int ?? h / 2, h),
                                  fixed: f["fixed"] as? Bool ?? false, glyphs: glyphs))
        }
    }
}
