// A banner as a picture, for someone with no printer: a PNG or a PDF, on its fanfold paper or
// by itself. These are for looking at, so they use the inks as they look on paper, not the pure
// values a printer is sent. Shared by the Mac app and the iPhone and iPad app.
import CoreGraphics
import Foundation
import ImageIO

/// What the picture shows.
enum ExportLook: String, CaseIterable {
    case onPaper        // the banner on fanfold paper, with its tractor holes and folds
    case bannerOnly     // just the banner
    var title: String { self == .onPaper ? "On Paper" : "Banner Only" }
}

enum ExportFormat: String, CaseIterable {
    case png, pdf
    var title: String { rawValue.uppercased() }
}

/// How big a PNG is. Each size is a whole number of pixels to a letter's square, so edges stay sharp.
enum ExportSize: String, CaseIterable {
    case small, medium, large
    var title: String { rawValue.capitalized }
    var ppi: CGFloat { self == .small ? 32 : self == .medium ? 64 : 128 }
}

struct ExportSettings: Equatable {
    var look = ExportLook.onPaper
    var clear = false               // banner only: nothing behind it, instead of paper
    var format = ExportFormat.png
    var size = ExportSize.medium

    /// The choices made the last time something was exported, shared or copied.
    static var saved: ExportSettings {
        let d = UserDefaults.standard
        return ExportSettings(look: d.string(forKey: "exportLook").flatMap(ExportLook.init) ?? .onPaper,
                              clear: d.bool(forKey: "exportClear"),
                              format: d.string(forKey: "exportFormat").flatMap(ExportFormat.init) ?? .png,
                              size: d.string(forKey: "exportSize").flatMap(ExportSize.init) ?? .medium)
    }
    /// The same look as a PNG, for sharing and copying.
    var picture: ExportSettings { var s = self; s.format = .png; return s }
}

enum Export {
    /// Paper left around a banner by itself, in inches.
    static let margin: CGFloat = 0.25
    /// The widest PNG, in pixels. Past this many programs will not open one.
    static let widest: CGFloat = 16384
    /// The longest PDF page, in points: the most the format's readers agree on.
    static let longest: CGFloat = 14400

    /// The picture's size in inches.
    static func extent(_ layout: Layout, _ s: ExportSettings) -> CGSize {
        switch s.look {
        case .onPaper: let p = PaperShape.fanfold(layout); return CGSize(width: p.length, height: p.width)
        case .bannerOnly: return CGSize(width: layout.length + 2 * margin, height: layout.height + 2 * margin)
        }
    }

    /// Pixels to the inch for a PNG: the chosen size, halved until a very long banner fits.
    static func ppi(_ layout: Layout, _ s: ExportSettings) -> CGFloat {
        var ppi = s.size.ppi
        while ppi > 8, extent(layout, s).width * ppi > widest { ppi /= 2 }
        return ppi
    }

    /// A PNG's size in pixels.
    static func pixels(_ layout: Layout, _ s: ExportSettings) -> (width: Int, height: Int) {
        let e = extent(layout, s), k = ppi(layout, s)
        return (Int((e.width * k).rounded()), Int((e.height * k).rounded()))
    }

    /// Draws the picture with its top-left at the origin, in inches, y down.
    static func draw(_ layout: Layout, _ s: ExportSettings, in ctx: CGContext) {
        switch s.look {
        case .onPaper:
            Fanfold.draw(layout, on: .fanfold(layout), in: ctx)
        case .bannerOnly:
            if !s.clear {
                ctx.setFillColor(Ink.paper)
                ctx.fill(CGRect(origin: .zero, size: extent(layout, s)))
            }
            ctx.translateBy(x: margin, y: margin)
            ctx.setShouldAntialias(false)            // squares with hard edges, and no seams between them
            layout.draw(in: ctx)
        }
    }

    /// The picture as an image. `ppi` overrides the chosen size, for a small preview.
    static func image(_ layout: Layout, _ s: ExportSettings, ppi: CGFloat? = nil) -> CGImage {
        let e = extent(layout, s), k = ppi ?? self.ppi(layout, s)
        let ctx = makeContext(width: max(1, Int((e.width * k).rounded())), height: max(1, Int((e.height * k).rounded())), scale: k)
        draw(layout, s, in: ctx)
        return ctx.makeImage()!
    }

    static func png(_ banner: Banner, _ s: ExportSettings) -> Data {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return Data() }
        CGImageDestinationAddImage(dest, image(Layout(banner), s), nil)
        CGImageDestinationFinalize(dest)
        return data as Data
    }

    /// One long page, an inch to an inch, or shrunk to the longest page a PDF can have.
    static func pdf(_ banner: Banner, _ s: ExportSettings) -> Data {
        let layout = Layout(banner)
        let e = extent(layout, s)
        let k = 72 * min(1, longest / (e.width * 72))
        var box = CGRect(x: 0, y: 0, width: e.width * k, height: e.height * k)
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, [kCGPDFContextTitle: fileName(banner)] as CFDictionary) else { return Data() }
        ctx.beginPDFPage(nil)
        ctx.translateBy(x: 0, y: box.height)
        ctx.scaleBy(x: k, y: -k)
        // The banner goes in as a picture with hard-edged pixels, sharp at any zoom. Drawn square by
        // square, a PDF shows hairlines between the squares, and it cannot punch the paper's holes.
        var large = s; large.size = .large
        ctx.interpolationQuality = .none
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image(layout, s, ppi: ppi(layout, large)), in: CGRect(x: 0, y: -e.height, width: e.width, height: e.height))
        ctx.endPDFPage()
        ctx.closePDF()
        return data as Data
    }

    static func data(_ banner: Banner, _ s: ExportSettings) -> Data {
        s.format == .png ? png(banner, s) : pdf(banner, s)
    }

    /// A file name from the banner's words, with no extension.
    static func fileName(_ banner: Banner) -> String {
        let name = banner.text.map { "/:\\".contains($0) || $0.isNewline ? " " : String($0) }.joined()
            .trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Banner" : String(name.prefix(80))
    }
}
