// A banner as a file: `Name.bannerama`, a small piece of JSON that a person can read.
//
//     { "format": "bannerama", "version": 1,
//       "banner": { "text": "Happy Birthday", "font": "BIT:Chicago", "fill": "Rainbow",
//                   "trim": "Ribbon", "left": "Cake", "right": null, "mono": false } }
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
    static let banneramaBanner = UTType(filenameExtension: BannerFile.ending, conformingTo: .json)
        ?? UTType(exportedAs: "ee.wells.bannerama.banner", conformingTo: .json)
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

    /// The file's bytes for a banner. The keys are in A to Z order, so the same banner always
    /// makes the same file.
    static func data(for banner: Banner) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(BannerFile(banner))
    }

    /// The banner in a file, exactly as it was saved.
    static func banner(from data: Data) throws -> Banner {
        guard let file = try? JSONDecoder().decode(BannerFile.self, from: data), file.format == "bannerama" else {
            throw Problem.notABanner
        }
        return file.banner
    }

    /// The banner in a file, ready for this device: see `Banner.fitted`.
    static func open(_ data: Data) throws -> Banner { try banner(from: data).fitted() }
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
