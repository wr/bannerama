// From the repo root on macOS:
// swiftc Sources/Bannerama/{Engine,BitFonts,Pictures,TwoLines}.swift Tools/site-banners/main.swift -o .build/site-banners
// BANNERAMA_FONTFILE="$PWD/Fonts/homage.json" .build/site-banners site/img/banners
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
func preset(_ text: String) -> Banner {
    Banner.readyMade.first { $0.text == text }!
}
let designs: [(String, Banner)] = [
    ("bannerama", Banner(text: "Bannerama", font: "Futura-Bold", trim: .none, left: nil, right: nil)),
    ("birthday", Banner(text: "IT IS YOUR BIRTHDAY.", font: "Helvetica-Bold", fill: .solid(.black), trim: .none, left: nil, right: nil)),
    ("welcome", Banner(text: "Welcome Home", left: "Balloons", right: "Balloons")),
    ("letter", Banner(text: "PC LOAD LETTER", font: "BIT:Windy", fill: .solid(.black), trim: .none, left: nil, right: nil)),
    ("mine", preset("Be Mine")),
    ("mac", preset("Welcome to Macintosh")),
    ("halloween", preset("Happy Halloween")),
    ("room", Banner(text: "Wells's Room", font: "BIT:Windy", fill: .solid(.cyan), trim: .checks, left: "Computer", right: "Floppy Disk")),
    ("science", preset("Science Fair")),
    ("cat", preset("Lost Cat")),
    ("bake-sale", preset("Bake Sale")),
    ("voyage", preset("Bon Voyage")),
    ("decemberween", Banner(text: "Happy Decemberween!", font: "BIT:Thames", fill: .solid(.green), trim: .stripes, left: "Snowflake", right: "Ghost")),
    ("new-year", preset("Happy New Year")),
    ("christmas", preset("Merry Christmas")),
    ("farts", Banner(text: "farts", font: "Baskerville-Bold", fill: .solid(.violet), trim: .none, left: "Flower", right: "Flower")),
    ("team", preset("Go Team!")),
    ("cake", preset("Happy Birthday"))
]
precondition(!BitFonts.all.isEmpty)
for (name, banner) in designs {
    precondition(Banner.fonts.contains { $0.ps == banner.font }, banner.font)
    let layout = Layout(banner)
    let paper = PaperShape.fanfold(layout)
    // Keep the website's tractor strip a constant height as different jobs feed through.
    // Use the app's own ink at its original aspect ratio, and count actual fanfold sheets.
    let sheets = Int(paper.length / Fanfold.sheet)
    let ctx = makeContext(width: 1520, height: 304, scale: 4)
    let page = 380 / CGFloat(sheets)
    ctx.setFillColor(gray: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 380, height: 76))
    ctx.setFillColor(gray: 0, alpha: 0.022)
    for i in stride(from: 1, to: sheets, by: 2) {
        ctx.fill(CGRect(x: CGFloat(i) * page, y: 0, width: page, height: 76))
    }
    ctx.setStrokeColor(gray: 0, alpha: 0.14)
    ctx.setLineWidth(0.7)
    ctx.setLineDash(phase: 0, lengths: [2, 2])
    for i in 1..<sheets {
        let x = CGFloat(i) * page
        ctx.move(to: CGPoint(x: x, y: 0))
        ctx.addLine(to: CGPoint(x: x, y: 76))
    }
    ctx.strokePath()
    ctx.setLineDash(phase: 0, lengths: [])
    let scale = min(380 / paper.length, 346 / layout.length, 54 / layout.height)
    ctx.translateBy(x: (380 - layout.length * scale) / 2, y: (76 - layout.height * scale) / 2)
    ctx.scaleBy(x: scale, y: scale)
    layout.draw(in: ctx)
    let image = ctx.makeImage()!
    let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
    try png.write(to: output.appendingPathComponent(name + ".png"))
    print(name, Int(paper.length / Fanfold.sheet), banner.font, banner.text)
}
