// A banner as a file: `Name.bannerama`. The file is a picture of the banner on its paper (a PNG,
// so Quick Look, Finder and anything else that shows pictures can show it with no help from the
// app) with the banner itself tucked inside as a small piece of JSON that a person can read:
//
//     { "format": "bannerama", "version": 1,
//       "banner": { "text": "Happy Birthday", "font": "BIT:Windy", "fill": "Rainbow",
//                   "trim": "Ribbon", "left": "Cake", "right": null, "mono": false } }
//
// The JSON rides in a chunk of the PNG called `baNr`, which picture programs skip. The app reads
// only the JSON: the picture is for everything else. A file that is the JSON alone, as the first
// builds saved, still opens.
//
// Reading is forgiving, so every version of the app opens every version of the file: a key this
// version does not know is skipped, and a key that is missing, or holds something this version
// cannot read, takes the value a new banner has. Fills, trims and inks are saved by name.
//
// To save a new part of a banner, add one line to `Banner.saved`. Nothing else changes, and
// files written before it still open. Never change or reuse a key that has shipped.
import Foundation
import UniformTypeIdentifiers

extension UTType {
    /// The banner file. The app's Info.plist declares it (Tools/bundle.sh for the Mac, iOS/Info.plist
    /// for iPhone and iPad). Run with no app bundle, `swift run`, it is found by its ending instead.
    static let banneramaBanner = UTType(filenameExtension: BannerFile.ending, conformingTo: .png)
        ?? UTType(exportedAs: "ee.wells.bannerama.banner", conformingTo: .png)
}

/// What is in a `.bannerama` file.
struct BannerFile: Codable {
    static let ending = "bannerama"
    /// Goes up when a file starts to hold something an older app would get wrong. New keys
    /// alone do not need it: older apps skip them.
    static let version = 1

    var format = "bannerama"
    var version = BannerFile.version
    var banner: Banner

    init(_ banner: Banner) { self.banner = banner }

    /// Only the banner has to be there. A file from a newer version still opens: what this
    /// version knows of it is read, and the rest is skipped.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        banner = try c.decode(Banner.self, forKey: .banner)
        format = (try? c.decodeIfPresent(String.self, forKey: .format)) ?? format
        version = (try? c.decodeIfPresent(Int.self, forKey: .version)) ?? version
    }

    enum Problem: LocalizedError {
        case notABanner
        var errorDescription: String? { "This file is not a Bannerama banner." }
    }

    /// The file's bytes for a banner: its picture, with the banner inside.
    static func file(for banner: Banner) throws -> Data {
        let picture = Export.png(banner, ExportSettings(look: .onPaper, size: .small))
        return try PNGChunk.adding(data(for: banner), to: picture)
    }

    /// The banner as JSON, the part of the file the app reads. The keys are in A to Z order, so
    /// the same banner always makes the same JSON.
    static func data(for banner: Banner) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(BannerFile(banner))
    }

    /// The banner in a file, exactly as it was saved.
    static func banner(from data: Data) throws -> Banner {
        let data = PNGChunk.find(in: data) ?? data          // a picture with the banner inside, or the JSON alone
        guard let file = try? JSONDecoder().decode(BannerFile.self, from: data), file.format == "bannerama" else {
            throw Problem.notABanner
        }
        return file.banner
    }

    /// The banner in a file, ready for this device: see `Banner.fitted`.
    static func open(_ data: Data) throws -> Banner { try banner(from: data).fitted() }
}

// MARK: the banner inside the picture

/// One extra chunk in a PNG. A PNG is eight fixed bytes, then chunks: a length, a four-letter
/// name, the bytes, and a checksum. A name that starts in lower case tells programs they may skip it.
enum PNGChunk {
    static let name = Array("baNr".utf8)
    static let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    /// `png` with `payload` in a chunk of its own, just before the chunk that ends the file.
    static func adding(_ payload: Data, to png: Data) throws -> Data {
        // the end chunk is always the last twelve bytes: no length, "IEND", its checksum
        guard png.count > 20, png.starts(with: signature), Array(png.suffix(8).prefix(4)) == Array("IEND".utf8) else {
            throw BannerFile.Problem.notABanner
        }
        var out = Data(png.dropLast(12))
        func put(_ n: UInt32) { out.append(contentsOf: [UInt8(n >> 24), UInt8(n >> 16 & 255), UInt8(n >> 8 & 255), UInt8(n & 255)]) }
        put(UInt32(payload.count))
        out.append(contentsOf: name); out.append(payload)
        put(crc(name + Array(payload)))
        out.append(png.suffix(12))
        return out
    }

    /// The bytes in the banner's chunk, or nil if `data` is not a PNG with one.
    static func find(in data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard bytes.starts(with: signature) else { return nil }
        var at = 8
        while at + 12 <= bytes.count {
            let size = Int(bytes[at]) << 24 | Int(bytes[at + 1]) << 16 | Int(bytes[at + 2]) << 8 | Int(bytes[at + 3])
            guard size >= 0, at + 12 + size <= bytes.count else { return nil }
            if Array(bytes[at + 4..<at + 8]) == name { return Data(bytes[at + 8..<at + 8 + size]) }
            at += 12 + size
        }
        return nil
    }

    /// The PNG checksum (CRC-32) of `bytes`.
    static func crc(_ bytes: [UInt8]) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in bytes {
            c ^= UInt32(b)
            for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        }
        return ~c
    }
}

// MARK: the banner's own keys

/// One saved part of a banner: its key in the file, and how to write it and read it back.
struct SavedPart {
    let key: String
    let write: (Banner, inout KeyedEncodingContainer<SavedKey>) throws -> Void
    let read: (inout Banner, KeyedDecodingContainer<SavedKey>) -> Void

    init<T: Codable>(_ key: String, _ part: WritableKeyPath<Banner, T>) {
        self.key = key
        let k = SavedKey(key)
        write = { banner, file in try file.encode(banner[keyPath: part], forKey: k) }
        // a missing key, or a value this version cannot read, leaves what a new banner has
        read = { banner, file in
            if file.contains(k), let v = try? file.decode(T.self, forKey: k) { banner[keyPath: part] = v }
        }
    }
}

/// A key by its name, so the list of saved parts is the only place the names are written.
struct SavedKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

extension Banner: Codable {
    /// Everything about a banner that is saved. A new part of a banner is one more line here.
    static let saved: [SavedPart] = [
        SavedPart("text", \.text),
        SavedPart("font", \.font),
        SavedPart("fill", \.fill),
        SavedPart("trim", \.trim),
        SavedPart("left", \.left),       // null in the file means no picture at that end
        SavedPart("right", \.right),
        SavedPart("mono", \.mono),
        SavedPart("text2", \.text2),    // the second line; empty for a one-line banner
        SavedPart("split", \.split),
        SavedPart("align", \.align),
    ]

    init(from decoder: Decoder) throws {
        self.init()
        let file = try decoder.container(keyedBy: SavedKey.self)
        for part in Banner.saved { part.read(&self, file) }
    }

    func encode(to encoder: Encoder) throws {
        var file = encoder.container(keyedBy: SavedKey.self)
        for part in Banner.saved { try part.write(self, &file) }
    }

    /// The banner as this device can show it: a font or a picture it does not have (an iPhone
    /// has fewer fonts than a Mac, and a newer version may have more pictures) gives way to
    /// the usual font, or to no picture.
    func fitted() -> Banner {
        var b = self
        b.font = BitFonts.current(font: b.font)          // names from before the fonts were redrawn
        b.left = b.left.map(BitFonts.current(picture:))
        b.right = b.right.map(BitFonts.current(picture:))
        if !Banner.fonts.contains(where: { $0.ps == b.font }) { b.font = Banner().font }
        if let p = b.left, !Art.pictureNames.contains(p) { b.left = nil }
        if let p = b.right, !Art.pictureNames.contains(p) { b.right = nil }
        return b
    }
}

// MARK: fills, trims and inks, by name

extension Ink: Codable {
    init(from decoder: Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        guard let ink = Ink.solids.first(where: { $0.name == name }) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "No ink called \(name)"))
        }
        self = ink
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(name)
    }
}

extension Fill: Codable {
    /// "Red", "Rainbow", "Hearts": the name the fill has in the window.
    init(from decoder: Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        guard let fill = Fill.all.first(where: { $0.name == name }) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "No fill called \(name)"))
        }
        self = fill
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(name)
    }
}

/// By its name: "Candy Stripe".
extension Trim: Codable { }
