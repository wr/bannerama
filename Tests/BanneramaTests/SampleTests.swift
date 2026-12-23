// The small samples on the fill buttons: in black and white, each ink shows its own pattern.
import XCTest
@testable import Bannerama

final class SampleTests: XCTestCase {
    /// Which pixels of a sample are inked.
    func ink(_ image: CGImage) -> [Bool] {
        let ctx = makeContext(width: image.width, height: image.height)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
        return (0..<image.height).flatMap { y in (0..<image.width).map { x in p[y * ctx.bytesPerRow + x * 4] < 128 } }
    }

    func testBlackAndWhiteSamplesAreNotSolid() {
        for font in ["BIT:Windy", "BIT:Leman", "BIT:Hudson 12", "Georgia-Bold"] {
            for dots in [24, 32] {         // the Mac's buttons, and the iPhone's
                func sample(_ f: Fill) -> [Bool] {
                    ink(renderSample(letter: "A", font: font, fill: f, mono: true, px: 96, dots: dots))
                }
                let black = sample(.solid(.black)).filter { $0 }.count
                var seen: Set<[Bool]> = []
                for i in Ink.solids where i != .black {
                    let s = sample(.solid(i)), n = s.filter { $0 }.count
                    XCTAssertGreaterThan(n, 0, "\(i.name) in \(font) is blank")
                    XCTAssertLessThan(n, black * 3 / 4, "\(i.name) in \(font) is nearly solid")
                    XCTAssertTrue(seen.insert(s).inserted, "\(i.name) in \(font) looks like another ink")
                }
            }
        }
    }
}
