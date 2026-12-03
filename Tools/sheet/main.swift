// Draws every picture in Pictures.swift on one sheet, with names, and checks each is square.
// Build and run from the package folder:
//   swiftc Sources/Bannerama/Pictures.swift Tools/sheet/main.swift -o <somewhere>/sheet && <somewhere>/sheet out.png
import AppKit

func rgb(_ ch: Character) -> (CGFloat, CGFloat, CGFloat)? {
    switch ch {
    case "k": return (0.15, 0.14, 0.17)
    case "y": return (0.98, 0.81, 0.13)
    case "m": return (0.84, 0.21, 0.48)
    case "c": return (0.13, 0.54, 0.82)
    case "o": return (0.90, 0.33, 0.19)
    case "g": return (0.24, 0.60, 0.33)
    case "v": return (0.38, 0.28, 0.62)
    default: return nil
    }
}
let names = Pictures.groups.flatMap { $0.pictures }
var bad = 0
for n in names {
    guard let a = Pictures.art[n] else { print("MISSING art for \(n)"); bad += 1; continue }
    for (i, row) in a.enumerated() where row.count != a.count { print("\(n): row \(i) is \(row.count) wide, want \(a.count)"); bad += 1 }
    for row in a { for ch in row where ch != "." && rgb(ch) == nil { print("\(n): unknown character \(ch)"); bad += 1 } }
}
for n in Pictures.art.keys where !names.contains(n) { print("\(n) has art but is in no group"); bad += 1 }
let perRow = 8, tile = 240, label = 34
let rowsN = (names.count + perRow - 1) / perRow
let W = perRow * tile, H = rowsN * (tile + label)
let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)
ctx.setFillColor(CGColor(gray: 0.86, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
for (k, n) in names.enumerated() {
    let x0 = CGFloat(k % perRow * tile), y0 = CGFloat(k / perRow * (tile + label))
    ctx.setFillColor(CGColor(srgbRed: 0.992, green: 0.986, blue: 0.968, alpha: 1))
    ctx.fill(CGRect(x: x0 + 8, y: y0 + 8, width: CGFloat(tile - 16), height: CGFloat(tile - 16)))
    let a = Pictures.art[n] ?? []
    let p = CGFloat(tile - 32) / CGFloat(max(1, a.count))
    for (j, row) in a.enumerated() { for (i, ch) in row.enumerated() {
        guard let c = rgb(ch) else { continue }
        ctx.setFillColor(CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1))
        ctx.fill(CGRect(x: x0 + 16 + CGFloat(i) * p, y: y0 + 16 + CGFloat(j) * p, width: p, height: p))
    } }
    (n as NSString).draw(at: CGPoint(x: x0 + 10, y: y0 + CGFloat(tile) + 4), withAttributes: [.font: NSFont.systemFont(ofSize: 20)])
}
let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "sheet.png")
try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: out)
print("\(names.count) pictures, \(bad) problems, wrote \(out.path)")
