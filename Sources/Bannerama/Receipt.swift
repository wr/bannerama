// A banner as the bytes a thermal receipt printer takes: ESC/POS, the command set nearly every
// cheap receipt printer understands. The banner is drawn in black and white, one bit to each of
// the printer's dots, running along the roll. There is no Bluetooth here, only the bytes; the
// sending is in ReceiptBluetooth.swift.
import CoreGraphics
import Foundation

/// The two usual receipt rolls. Both print 203 dots to the inch (8 to the millimeter), and
/// neither prints right to the paper's edges.
enum ReceiptPaper: Int, CaseIterable, Identifiable {
    case mm58 = 58, mm80 = 80
    var id: Int { rawValue }
    /// Dots across the part of the roll the printer can reach.
    var dots: Int { self == .mm58 ? 384 : 576 }
    var name: String { "\(rawValue) mm" }
    /// The roll's width, and the width that prints, in points.
    var width: CGFloat { CGFloat(rawValue) / 25.4 * 72 }
    var printable: CGFloat { CGFloat(dots) / 8 / 25.4 * 72 }

    static let key = "receiptPaper"              // where the chosen width is kept in the settings
    static var chosen: ReceiptPaper {
        get { ReceiptPaper(rawValue: UserDefaults.standard.integer(forKey: key)) ?? .mm58 }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }

    /// How a banner goes on this roll: shrunk to fit across the part that prints.
    func plan(_ layout: Layout) -> PrintPlan { .onRoll(layout, width: width, printable: printable) }
}

/// A black and white picture, one bit to a dot. Row 0 is printed first; in each row the first
/// byte's top bit is the dot at the left edge of the paper, and a 1 is black.
struct ReceiptRaster: Equatable {
    let width: Int               // dots across the roll, a multiple of 8
    let height: Int              // rows along it
    var bits: [UInt8]            // `width / 8` bytes to a row

    var bytesPerRow: Int { width / 8 }
    func isBlack(_ x: Int, _ y: Int) -> Bool { bits[y * bytesPerRow + x / 8] & (0x80 >> UInt8(x % 8)) != 0 }

    init(width: Int, height: Int, bits: [UInt8]) {
        precondition(width % 8 == 0 && bits.count == width / 8 * height)
        self.width = width; self.height = height; self.bits = bits
    }

    /// `banner` in black and white, each ink as its own pattern, filling `dots` across the roll.
    /// It runs along the roll the way it does on every other strip: its left end comes out
    /// first, with its top along the paper's right edge.
    init(_ banner: Banner, dots: Int) {
        precondition(dots % 8 == 0)
        var b = banner
        b.mono = true
        let layout = Layout(b)
        // drawn the right way up first, `dots` tall, then turned
        let ppi = CGFloat(dots) / layout.height
        let long = max(1, Int((layout.length * ppi).rounded()))
        var gray = [UInt8](repeating: 255, count: long * dots)
        gray.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: long, height: dots, bitsPerComponent: 8, bytesPerRow: long,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            ctx.translateBy(x: 0, y: CGFloat(dots))
            ctx.scaleBy(x: ppi, y: -ppi)
            ctx.setShouldAntialias(false)            // every dot is black or white, never gray
            ctx.interpolationQuality = .none
            layout.draw(in: ctx, forPrint: true)
        }
        var bits = [UInt8](repeating: 0, count: dots / 8 * long)
        for y in 0..<long {                          // y along the roll is x along the banner
            for x in 0..<dots where gray[(dots - 1 - x) * long + y] < 128 {
                bits[y * (dots / 8) + x / 8] |= 0x80 >> UInt8(x % 8)
            }
        }
        self.init(width: dots, height: long, bits: bits)
    }
}

/// ESC/POS, the receipt printer's commands.
enum ESCPOS {
    /// `ESC @`: forget whatever came before and start afresh.
    static let reset: [UInt8] = [0x1B, 0x40]
    /// `GS V 66 0`: feed the paper to the cutter and cut it, leaving a small tab. Only for a
    /// printer that has a cutter.
    static let cut: [UInt8] = [0x1D, 0x56, 0x42, 0x00]
    /// `ESC J n`: feed the paper `n` dots, 255 at most.
    static func feed(dots n: Int) -> [UInt8] { [0x1B, 0x4A, UInt8(max(0, min(255, n)))] }

    /// `GS v 0`: print a block of dots. After the command come its mode (0, one dot to a dot),
    /// the bytes in a row and the number of rows, each as two bytes, low one first, then the rows.
    static func block(bytesPerRow: Int, rows: Int, data: ArraySlice<UInt8>) -> [UInt8] {
        [0x1D, 0x76, 0x30, 0x00, UInt8(bytesPerRow & 0xFF), UInt8(bytesPerRow >> 8), UInt8(rows & 0xFF), UInt8(rows >> 8)] + data
    }

    /// Rows sent in one block. Some printers read only the low byte of the row count, so a
    /// block is never more than 255 rows; a cheap one also holds only a few thousand bytes at
    /// once, so the picture goes as many short blocks. They print with no gap between them.
    static let band = 64
    /// Paper fed after the banner so its end clears the tear bar: about 15 mm.
    static let tail = 120
    /// What to send when a job is stopped partway. The printer may be in the middle of a block
    /// and would swallow the start of the next job as dots, so the block is filled out with
    /// blank rows; any zeros left over mean nothing to it. Then the paper is fed to tear off.
    static func stop(_ paper: ReceiptPaper) -> Data { Data([UInt8](repeating: 0, count: paper.dots / 8 * band) + feed(dots: tail)) }

    /// Everything to send for one copy of `raster`: reset, the picture in blocks, then either a
    /// feed past the tear bar or, with `cut`, a cut, which feeds the paper to the cutter itself.
    /// Blank rows at either end are sent like any others, so what comes out is exactly as long
    /// as the picture.
    static func job(_ raster: ReceiptRaster, cut: Bool, band: Int = ESCPOS.band) -> Data {
        var out = reset
        let n = raster.bytesPerRow
        out.reserveCapacity(raster.bits.count + (raster.height / band + 1) * 8 + 16)
        var y = 0
        while y < raster.height {
            let rows = min(band, raster.height - y)
            out += block(bytesPerRow: n, rows: rows, data: raster.bits[(y * n)..<((y + rows) * n)])
            y += rows
        }
        out += cut ? ESCPOS.cut : feed(dots: tail)
        return Data(out)
    }
}
