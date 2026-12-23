// The small samples on the fill buttons: in black and white, each fill looks different.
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
                var seen: [(name: String, ink: [Bool])] = []
                for f in Fill.all where f != .solid(.black) {
                    let s = sample(f), n = s.filter { $0 }.count
                    XCTAssertGreaterThan(n, 0, "\(f.name) in \(font) is blank")
                    if case .solid = f { XCTAssertLessThan(n, black * 3 / 4, "\(f.name) in \(font) is nearly solid") }
                    for other in seen {        // far enough apart to see, not just a stray pixel
                        let differ = zip(s, other.ink).filter { $0 != $1 }.count
                        XCTAssertGreaterThan(differ, black / 20, "\(f.name) in \(font) looks like \(other.name)")
                    }
                    seen.append((f.name, s))
                }
            }
        }
    }

    /// On the banner too, thin strokes included.
    func testBlackAndWhiteTilesDifferOnTheBanner() {
        for font in ["BIT:Windy", "BIT:Leman", "Georgia-Bold"] {
            for second in ["", "Jo"] {
                func banner(_ f: Fill) -> [Bool] {
                    let L = Layout(Banner(text: "Hi", font: font, fill: f, left: nil, right: nil, mono: true, text2: second))
                    return ink(renderPaper(L, on: .fanfold(L), ppi: 64))
                }
                var seen: Set<[Bool]> = [banner(.solid(.black))]
                for name in Art.tileNames {
                    XCTAssertTrue(seen.insert(banner(.tile(name))).inserted, "\(name) in \(font) looks like another fill")
                }
            }
        }
    }
}
