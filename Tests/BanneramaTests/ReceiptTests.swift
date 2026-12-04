// Checks the receipt printer's bytes with no printer: a small reader of ESC/POS turns the bytes
// back into dots, as a printer would, and they must be the banner that went in.
import XCTest
@testable import Bannerama

/// What a printer would make of some ESC/POS bytes. It knows only the commands Bannerama sends
/// and fails on anything else.
struct ReceiptReader {
    var width = 0                    // dots across, from the first block
    var rows: [[UInt8]] = []         // the printed rows, top first, `width / 8` bytes each
    var blocks: [Int] = []           // the rows in each block, in order
    var resets = 0, cuts = 0
    var fed = 0                      // dots of paper fed after the last block
    var events: [String] = []        // the commands in order, by name

    struct Unreadable: Error, CustomStringConvertible { let description: String }

    init(_ data: Data) throws {
        let b = [UInt8](data)
        var i = 0
        func need(_ n: Int) throws {
            guard i + n <= b.count else { throw Unreadable(description: "the bytes stop in the middle of a command at \(i)") }
        }
        while i < b.count {
            try need(2)
            switch (b[i], b[i + 1]) {
            case (0x1B, 0x40):                               // ESC @
                resets += 1; events.append("reset"); i += 2
            case (0x1B, 0x4A):                               // ESC J n
                try need(3)
                fed += Int(b[i + 2]); events.append("feed"); i += 3
            case (0x1D, 0x56):                               // GS V 66 n
                try need(4)
                guard b[i + 2] == 0x42 else { throw Unreadable(description: "an unknown cut \(b[i + 2]) at \(i)") }
                cuts += 1; events.append("cut"); i += 4
            case (0x1D, 0x76):                               // GS v 0 m xL xH yL yH d…
                try need(8)
                guard b[i + 2] == 0x30, b[i + 3] == 0 else { throw Unreadable(description: "an unknown block mode at \(i)") }
                let n = Int(b[i + 4]) | Int(b[i + 5]) << 8, count = Int(b[i + 6]) | Int(b[i + 7]) << 8
                guard n > 0, count > 0 else { throw Unreadable(description: "an empty block at \(i)") }
                if width == 0 { width = n * 8 }
                guard width == n * 8 else { throw Unreadable(description: "the width changes at \(i)") }
                i += 8
                try need(n * count)
                for r in 0..<count { rows.append(Array(b[(i + r * n)..<(i + (r + 1) * n)])) }
                i += n * count
                blocks.append(count); fed = 0
                if events.last != "block" { events.append("block") }
            default:
                throw Unreadable(description: "an unknown command \(b[i]) \(b[i + 1]) at \(i)")
            }
        }
    }

    var raster: ReceiptRaster { ReceiptRaster(width: width, height: rows.count, bits: rows.flatMap { $0 }) }
}

final class ReceiptTests: XCTestCase {
    /// Banners that between them use every ink, a pattern fill, every kind of trim and both ends.
    let banners: [Banner] = [
        Banner(),
        Banner(text: "Go Team!", font: "Helvetica-Bold", fill: .solid(.orange), trim: .checks, left: "Star", right: nil),
        Banner(text: "Be Mine", font: "Georgia-Bold", fill: .tile("Hearts"), trim: .none, left: nil, right: "Heart"),
        Banner(text: "Science Fair 2026", font: "Courier-Bold", fill: .solid(.cyan), trim: .bars, left: "Rocket", right: "Lightning"),
        Banner(text: "", font: "Georgia-Bold", fill: .solid(.black), trim: .zigzag, left: nil, right: nil),
    ]

    func testRoundTripAtBothWidths() throws {
        for paper in ReceiptPaper.allCases {
            for banner in banners {
                for cut in [false, true] {
                    let raster = ReceiptRaster(banner, dots: paper.dots)
                    let read = try ReceiptReader(ESCPOS.job(raster, cut: cut))
                    XCTAssertEqual(read.width, paper.dots)
                    XCTAssertEqual(read.raster, raster, "\(banner.text) on \(paper.name)")
                    XCTAssertEqual(read.events, cut ? ["reset", "block", "cut"] : ["reset", "block", "feed"])
                    XCTAssertEqual(read.fed, cut ? 0 : ESCPOS.tail)
                    XCTAssertLessThanOrEqual(ESCPOS.band, 255)
                    XCTAssertEqual(read.blocks.reduce(0, +), raster.height)
                    XCTAssertTrue(read.blocks.allSatisfy { $0 <= ESCPOS.band })
                    XCTAssertTrue(read.blocks.dropLast().allSatisfy { $0 == ESCPOS.band })
                }
            }
        }
    }

    func testPaperWidths() {
        XCTAssertEqual(ReceiptPaper.mm58.dots, 384)
        XCTAssertEqual(ReceiptPaper.mm80.dots, 576)
        // 8 dots to the millimeter: 48 mm and 72 mm print
        XCTAssertEqual(ReceiptPaper.mm58.printable, 48 / 25.4 * 72, accuracy: 0.001)
        XCTAssertEqual(ReceiptPaper.mm80.printable, 72 / 25.4 * 72, accuracy: 0.001)
    }

    /// The banner fills the roll from edge to edge and is as long as its own shape says.
    func testRasterSize() {
        for paper in ReceiptPaper.allCases {
            for banner in banners {
                let layout = Layout(banner), raster = ReceiptRaster(banner, dots: paper.dots)
                XCTAssertEqual(raster.width, paper.dots)
                XCTAssertEqual(raster.height, Int((layout.length / layout.height * CGFloat(paper.dots)).rounded()))
                XCTAssertEqual(raster.bits.count, raster.height * paper.dots / 8)
            }
        }
    }

    /// The raster against the banner's own rules rather than against itself: a checked trim is
    /// solid black squares whose places are known, so each cell's middle dot can be looked up.
    /// This pins down the scale and which way round the banner runs on the roll.
    func testTrimLandsWhereTheBannerPutsIt() {
        for paper in ReceiptPaper.allCases {
            let banner = Banner(text: "", font: "Georgia-Bold", fill: .solid(.black), trim: .checks, left: nil, right: nil)
            let layout = Layout(banner), raster = ReceiptRaster(banner, dots: paper.dots)
            let cell = paper.dots / layout.rows                  // dots to a cell: 6 or 9
            XCTAssertEqual(cell * layout.rows, paper.dots)
            var black = 0
            for c in 0..<Int(layout.length / layout.cell) {
                for r in 0..<layout.rows {
                    let t = min(r, layout.rows - 1 - r)          // rows in from the nearer edge
                    let inked = t < layout.trimRows && (c / 2 + t / 2) % 2 == 0
                    // along the roll is along the banner; the banner's top is at the paper's right
                    let y = c * cell + cell / 2, x = paper.dots - 1 - (r * cell + cell / 2)
                    XCTAssertEqual(raster.isBlack(x, y), inked, "cell \(c),\(r) on \(paper.name)")
                    if inked { black += 1 }
                }
            }
            XCTAssertGreaterThan(black, 0)
            // and nothing else is inked: every black dot is in an inked cell
            let total = raster.bits.reduce(0) { $0 + $1.nonzeroBitCount }
            XCTAssertEqual(total, black * cell * cell)
        }
    }

    /// Color makes no difference: the receipt is always the black and white patterns.
    func testAlwaysBlackAndWhite() {
        var color = Banner(), mono = Banner()
        color.mono = false; mono.mono = true
        XCTAssertEqual(ReceiptRaster(color, dots: 384), ReceiptRaster(mono, dots: 384))
    }

    /// A blank banner is blank paper, and a patterned ink is neither blank nor solid.
    func testInkPatterns() {
        let blank = ReceiptRaster(Banner(text: "", trim: .none, left: nil, right: nil), dots: 384)
        XCTAssertTrue(blank.bits.allSatisfy { $0 == 0 })
        XCTAssertGreaterThan(blank.height, 0)
        // "Lines" trim is red over blue: thick diagonals, then lines along the banner
        let lines = ReceiptRaster(Banner(text: "", trim: .lines, left: nil, right: nil), dots: 576)
        let inked = lines.bits.reduce(0) { $0 + $1.nonzeroBitCount }
        let trimDots = lines.height * 576 * 8 / 64           // the trim covers 8 of the 64 rows of cells
        XCTAssertGreaterThan(inked, trimDots / 4)
        XCTAssertLessThan(inked, trimDots * 3 / 4)
    }

    func testBlockBytes() {
        let raster = ReceiptRaster(width: 16, height: 3, bits: [0x80, 0x01, 0xFF, 0x00, 0x00, 0x0F])
        XCTAssertTrue(raster.isBlack(0, 0)); XCTAssertFalse(raster.isBlack(1, 0)); XCTAssertTrue(raster.isBlack(15, 0))
        let bytes = [UInt8](ESCPOS.job(raster, cut: true, band: 2))
        XCTAssertEqual(bytes, [0x1B, 0x40,
                               0x1D, 0x76, 0x30, 0x00, 0x02, 0x00, 0x02, 0x00, 0x80, 0x01, 0xFF, 0x00,
                               0x1D, 0x76, 0x30, 0x00, 0x02, 0x00, 0x01, 0x00, 0x00, 0x0F,
                               0x1D, 0x56, 0x42, 0x00])
        XCTAssertEqual([UInt8](ESCPOS.job(raster, cut: false, band: 2)).suffix(3), [0x1B, 0x4A, UInt8(ESCPOS.tail)])
        // stopping partway: enough blank rows to finish any block, then a feed
        for paper in ReceiptPaper.allCases {
            let stop = [UInt8](ESCPOS.stop(paper))
            XCTAssertEqual(stop.count, paper.dots / 8 * ESCPOS.band + 3)
            XCTAssertTrue(stop.dropLast(3).allSatisfy { $0 == 0 })
        }
    }

    /// The reader itself notices bytes that are cut short or not ESC/POS.
    func testReaderRejectsDamage() {
        let good = ESCPOS.job(ReceiptRaster(Banner(), dots: 384), cut: false)
        XCTAssertThrowsError(try ReceiptReader(good.dropLast(40)))
        XCTAssertThrowsError(try ReceiptReader(Data([0x1B, 0x40, 0x41])))
    }

    /// The roll shown on screen is the receipt's: the banner across the part that prints.
    func testRollPlan() {
        let layout = Layout(Banner())
        for paper in ReceiptPaper.allCases {
            let plan = paper.plan(layout)
            XCTAssertEqual(plan.scale * layout.height * 72, paper.printable, accuracy: 0.001)
            XCTAssertEqual(plan.stripPage?.width ?? 0, paper.width, accuracy: 0.001)
        }
    }
}
