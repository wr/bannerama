// Watch It Print: a banner worked out the way an ImageWriter lays it down. The head sweeps
// across the paper's width eight dots at a time, once for each ink on the ribbon that the band
// needs, and the paper steps on by one band. The picture (WatchPrint.swift) and the sound
// (PrinterSound.swift) both read this, so they stay in step.
import CoreGraphics
import Foundation

/// The four inks on a color ribbon, as bits. They go down lightest first, so a dark ink never
/// dirties a light one: orange is yellow then red, green is yellow then blue, purple is red
/// then blue.
enum Ribbon {
    static let yellow: UInt8 = 1, magenta: UInt8 = 2, cyan: UInt8 = 4, black: UInt8 = 8
    static let order: [UInt8] = [yellow, magenta, cyan, black]
    /// How the inks laid down so far look on the paper.
    static func ink(_ bits: UInt8) -> Ink? {
        if bits == 0 { return nil }
        if bits & black != 0 { return .black }
        switch bits {
        case yellow: return .yellow
        case magenta: return .magenta
        case cyan: return .cyan
        case yellow | magenta: return .orange
        case yellow | cyan: return .green
        case magenta | cyan: return .violet
        default: return .black
        }
    }
}

/// One thing the printer does, from `t0` to `t1` in seconds at real speed.
struct PrintStep {
    enum Kind: UInt8 { case rest, feed, seek, ribbon, print, home, settle }
    var kind: Kind
    var band: Int32             // the band under the head; every band before it is finished
    var done: UInt8             // the inks already down in this band
    var ink: UInt8              // the ink on the ribbon in front of the pins
    var x0: Float, x1: Float    // the head, in inches from the banner's top edge
    var feed0: Float, feed1: Float   // how far along the banner the head's line is, in inches
    var t0: Double, t1: Double
}

/// Where everything is at one moment.
struct PrintMoment {
    var band = 0
    var done: UInt8 = 0
    var ink: UInt8 = Ribbon.black
    var head: Float = 0
    var from: Float = 0         // where this sweep began
    var feed: Float = 0
    var printing = false
}

final class PrintRoll {
    // How fast the printer goes at real speed. These are measured from a real ImageWriter II
    // printing graphics at 144 dots to the inch, the density a banner is sent at: the pins fire
    // on a fixed clock of about 1435 columns a second, so the head crosses 1435 / 144 inches a
    // second, and a pass and its turn at the end take about a quarter of a second longer.
    static let pinClock: Float = 1435       // columns a second, whatever the density
    static let printSpeed: Float = 1435.0 / 144   // inches a second across the paper, pins firing
    static let seekSpeed: Float = 24        // without: a dash over blank paper
    static let lineFeed = 0.14              // seconds to step the paper on one band
    static let formFeed: Float = 3.3        // inches a second when the paper runs through
    static let homeSpeed: Float = 2.35      // when the head is run home at the start: slow, and humming
    static let nudge: Float = 0.4           // inches the paper is run out and back in as it settles
    static let settle = 1.32                // seconds of knocking and shuffling once it is home
    static let ribbonShift = 0.2            // seconds to bring another ink in front of the pins
    static let tile = 512                   // the finished picture is drawn in pieces this many pixels long

    let layout: Layout
    let paper: PaperShape
    let ppi: CGFloat
    let width: Int, height: Int             // pixels along the banner and across it
    /// Which inks each pixel takes, a row at a time from the banner's top edge.
    let mask: UnsafeMutablePointer<UInt8>
    /// The pixel column each band starts at, and one more for the end of the last.
    let bandStart: UnsafeMutablePointer<Int32>
    let bandCount: Int
    let steps: UnsafeMutablePointer<PrintStep>
    let stepCount: Int
    let total: Double                       // seconds for the whole banner at real speed
    /// The finished banner with nothing behind it, cut into pieces along its length.
    let tiles: [CGImage]

    deinit { mask.deallocate(); bandStart.deallocate(); steps.deallocate() }

    init(_ layout: Layout) {
        self.layout = layout
        paper = .fanfold(layout)
        // 8 pixels to a cell; half that for a banner too long to hold at once
        let ppi: CGFloat = layout.length * 64 > 16000 ? 32 : 64
        self.ppi = ppi
        let W = max(1, Int((layout.length * ppi).rounded())), H = Int((layout.height * ppi).rounded())
        width = W; height = H

        // the banner in the pure inks a printer is sent, to tell which ribbon inks each pixel takes
        let ctx = makeContext(width: W, height: H, scale: ppi)
        layout.draw(in: ctx, forPrint: true)
        let px = ctx.data!.assumingMemoryBound(to: UInt8.self), stride = ctx.bytesPerRow
        mask = .allocate(capacity: W * H)
        for y in 0..<H {
            for x in 0..<W {
                let p = px + y * stride + x * 4
                let a = Int(p[3])
                var bits: UInt8 = 0
                if a >= 128 {
                    let half = a / 2
                    let c = Int(p[0]) < half, m = Int(p[1]) < half, yl = Int(p[2]) < half
                    bits = c && m && yl ? Ribbon.black
                        : (c ? Ribbon.cyan : 0) | (m ? Ribbon.magenta : 0) | (yl ? Ribbon.yellow : 0)
                    if bits == 0 { bits = Ribbon.black }      // ink of some kind was drawn here
                }
                mask[y * W + x] = bits
            }
        }

        // bands eight dots deep at 72 to the inch, each starting on a whole pixel
        let bandPx = Double(ppi) * 8 / 72
        let n = Int((Double(W) / bandPx).rounded(.up))
        bandCount = n
        bandStart = .allocate(capacity: n + 1)
        for b in 0...n { bandStart[b] = Int32(min(W, Int((Double(b) * bandPx).rounded()))) }

        // the same pixels as they look on paper: each as heavy as the ribbon left it, with a
        // faint seam where each pass began
        var shades = [(UInt8, UInt8, UInt8)](repeating: (0, 0, 0), count: 16)
        for bits in 1..<16 {
            let ink = Ribbon.ink(UInt8(bits))!
            shades[bits] = (UInt8(ink.r * 255), UInt8(ink.g * 255), UInt8(ink.b * 255))
        }
        var bandOf = [Int](repeating: 0, count: W)
        for b in 0..<n { for x in Int(bandStart[b])..<Int(bandStart[b + 1]) { bandOf[x] = b } }
        for y in 0..<H {
            for x in 0..<W {
                let p = px + y * stride + x * 4
                let bits = Int(mask[y * W + x])
                if bits == 0 { p[0] = 0; p[1] = 0; p[2] = 0; p[3] = 0; continue }
                let (r, g, b) = shades[bits]
                let band = bandOf[x], c0 = Int(bandStart[band])
                let w = PrintRoll.weight(x: x - c0, y: y, band: band, wide: Int(bandStart[band + 1]) - c0, ppi: Float(ppi))
                p[0] = UInt8(Float(r) * w); p[1] = UInt8(Float(g) * w); p[2] = UInt8(Float(b) * w); p[3] = UInt8(255 * w)
            }
        }
        let whole = ctx.makeImage()!
        // each piece runs one pixel into the next, so no hairline shows where they meet
        tiles = Swift.stride(from: 0, to: W, by: PrintRoll.tile).compactMap {
            whole.cropping(to: CGRect(x: $0, y: 0, width: min(PrintRoll.tile + 1, W - $0), height: H))
        }

        // where each ink starts and stops across every band, so the head goes no further than it must
        var list: [PrintStep] = []
        var t = 0.0, head: Float = 4, ribbon = Ribbon.black     // the head is found mid-carriage, wherever the last job left it
        let scale = Float(ppi)
        let starts = bandStart, mask = mask
        func feedAt(_ b: Int) -> Float { Float(starts[min(n, b + 1)]) / scale }
        var feed = Float(Fanfold.lead - PaperShape.fanfold(layout).start)   // an inch of paper is past the head to begin with
        func add(_ kind: PrintStep.Kind, band: Int, done: UInt8, to x: Float? = nil, feedTo: Float? = nil, _ seconds: Double) {
            list.append(PrintStep(kind: kind, band: Int32(band), done: done, ink: ribbon, x0: head, x1: x ?? head,
                                  feed0: feed, feed1: feedTo ?? feed, t0: t, t1: t + seconds))
            t += seconds; head = x ?? head; feed = feedTo ?? feed
        }
        add(.rest, band: 0, done: 0, 0.4)
        add(.home, band: 0, done: 0, to: 0, Double(head / PrintRoll.homeSpeed))     // the printer runs the head home before anything else
        add(.settle, band: 0, done: 0, to: 4, PrintRoll.settle)       // and then back to the middle, where it nudges the paper out and in
        add(.rest, band: 0, done: 0, 0.3)
        add(.feed, band: 0, done: 0, feedTo: feedAt(0), Double((feedAt(0) - feed) / PrintRoll.formFeed) + 0.1)
        var owed = 0        // line feeds not yet taken
        for b in 0..<n {
            let c0 = Int(starts[b]), c1 = Int(starts[b + 1])
            var lo = [Int](repeating: Int.max, count: 9), hi = [Int](repeating: -1, count: 9)
            for y in 0..<H {
                var any: UInt8 = 0
                for x in c0..<c1 { any |= mask[y * W + x] }
                for ink in Ribbon.order where any & ink != 0 { lo[Int(ink)] = min(lo[Int(ink)], y); hi[Int(ink)] = y }
            }
            var done: UInt8 = 0
            // the paper steps on only when there is something to print, so a run of blank bands
            // goes by in one quick feed, as the real printer takes several line feeds in a row
            if owed > 0, hi.contains(where: { $0 >= 0 }) {
                let far = feedAt(b) - feed
                add(.feed, band: b, done: 0, feedTo: feedAt(b), PrintRoll.lineFeed + Double(far * Float(owed - 1) / Float(owed) / PrintRoll.formFeed))
                owed = 0
            }
            for ink in Ribbon.order where hi[Int(ink)] >= 0 {
                if ribbon != ink { ribbon = ink; add(.ribbon, band: b, done: done, PrintRoll.ribbonShift) }
                // the head is measured from home, at the printer's left, which is the banner's bottom edge
                let a = Float(H - hi[Int(ink)] - 1) / scale, z = Float(H - lo[Int(ink)]) / scale
                let (from, to) = abs(head - a) <= abs(head - z) ? (a, z) : (z, a)     // start from the nearer end
                if abs(head - from) > 0.02 {
                    add(.seek, band: b, done: done, to: from, Double(abs(head - from) / PrintRoll.seekSpeed) + 0.04)
                }
                add(.print, band: b, done: done, to: to, Double(abs(to - from) / PrintRoll.printSpeed) + 0.06)
                done |= ink
            }
            if b < n - 1 { owed += 1 }
        }
        // the head goes home and the end of the banner runs clear of the printer
        if head > 0.02 { add(.seek, band: n, done: 0, to: 0, Double(head / PrintRoll.seekSpeed) + 0.04) }
        let clear = feedAt(n - 1) + 2.5
        add(.feed, band: n, done: 0, feedTo: clear, Double((clear - feed) / PrintRoll.formFeed) + 0.1)
        stepCount = list.count
        steps = .allocate(capacity: list.count)
        steps.initialize(from: list, count: list.count)
        total = t
    }

    /// The step going on at `t`, or `stepCount` when the banner is finished.
    func index(at t: Double) -> Int {
        var lo = 0, hi = stepCount
        while lo < hi {
            let mid = (lo + hi) / 2
            if steps[mid].t1 <= t { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    func moment(at t: Double) -> PrintMoment {
        let i = index(at: t)
        guard i < stepCount else {
            let s = steps[stepCount - 1]
            return PrintMoment(band: bandCount, done: 0, ink: s.ink, head: s.x1, from: s.x1, feed: s.feed1, printing: false)
        }
        let s = steps[i]
        let u = Float(max(0, min(1, (t - s.t0) / (s.t1 - s.t0))))
        let ease = u * u * (3 - 2 * u)
        // a sweep runs at a steady speed; a move without printing, and the paper, start and stop gently
        if s.kind == .settle {
            // Once home the head runs back to the middle between the two firm knocks, and the
            // paper is run out a little and back in: those are the two bursts of shuffling.
            func over(_ a: Double, _ b: Double) -> Float {
                let v = Float(max(0, min(1, (t - s.t0 - a) / (b - a))))
                return v * v * (3 - 2 * v)
            }
            return PrintMoment(band: Int(s.band), done: s.done, ink: s.ink, head: s.x0 + (s.x1 - s.x0) * over(0.235, 0.435), from: s.x0,
                               feed: s.feed0 + PrintRoll.nudge * (over(0.66, 0.99) - over(1.08, 1.3)), printing: false)
        }
        let head = s.x0 + (s.x1 - s.x0) * (s.kind == .print ? u : ease)
        return PrintMoment(band: Int(s.band), done: s.done, ink: s.ink, head: head, from: s.x0,
                           feed: s.feed0 + (s.feed1 - s.feed0) * ease, printing: s.kind == .print)
    }

    /// How much of the band's depth takes `ink` where the head is, from 0 to 1: how many pins fire.
    @inline(__always) func pins(band: Int, ink: UInt8, at x: Float) -> Float {
        guard band >= 0, band < bandCount else { return 0 }
        let row = max(0, min(height - 1, height - 1 - Int(x * Float(ppi))))
        let c0 = Int(bandStart[band]), c1 = Int(bandStart[band + 1])
        guard c1 > c0 else { return 0 }
        var n = 0
        let p = mask + row * width
        for c in c0..<c1 where p[c] & ink != 0 { n += 1 }
        return Float(n) / Float(c1 - c0)
    }

    // MARK: ink that came off a ribbon

    /// A number from 0 to 1 that is always the same for the same two numbers.
    @inline(__always) static func chance(_ a: Int, _ b: Int) -> Float {
        var h = (UInt32(truncatingIfNeeded: a) &* 0x9E37_79B1) ^ (UInt32(truncatingIfNeeded: b) &* 0x85EB_CA77)
        h ^= h >> 15; h = h &* 0x2C1B_3C6D; h ^= h >> 12; h = h &* 0x297A_2D39; h ^= h >> 15
        return Float(h & 0xFFFF) / 65535
    }

    /// The same, changing smoothly as `t` goes up.
    @inline(__always) static func drift(_ seed: Int, _ t: Float) -> Float {
        let i = Int(t.rounded(.down)), f = t - Float(i), s = f * f * (3 - 2 * f)
        return chance(seed, i) * (1 - s) + chance(seed, i + 1) * s
    }

    /// How strongly each of the eight pins marks: no two are quite alike, which is what rules
    /// faint lines along every pass.
    static let pinMark: [Float] = [1, 0.96, 0.99, 0.93, 1, 0.97, 0.95, 0.99]

    /// How heavily the ink went down at one pixel of a band, from 0 to 1, where 1 is the ink at
    /// full strength and less lets the paper show through. A cloth ribbon never inks evenly:
    /// one pass is a little fainter than the next, the ribbon is drier in some stretches than
    /// others as the head crosses, each pin marks a little differently, and the weave leaves a
    /// grain. `x` counts from the band's first pixel, `y` across the paper the way the head goes.
    /// This is only for the picture on the screen; a real printer is still sent the pure inks.
    @inline(__always) static func weight(x: Int, y: Int, band: Int, wide: Int, ppi: Float) -> Float {
        let along = Float(y) / ppi                                      // inches into the sweep
        let pin = min(7, x * 8 / max(1, wide))
        let pass = 0.95 + 0.05 * chance(band, 11)
        let dry = 1 - 0.09 * drift(band &* 31 &+ 7, along / 0.9)
        let streak = 1 - 0.06 * drift(band &* 131 &+ pin &+ 1000, along / 0.3)
        let grain = 1 - 0.05 * chance(x &+ band &* 977, y)
        let seam: Float = x == 0 ? 0.86 : 1                             // where one pass meets the last
        return pass * dry * streak * grain * pinMark[pin] * seam
    }

    /// One band with only `inks` laid down, for the band the head is working on.
    func bandImage(_ band: Int, inks: UInt8) -> CGImage? {
        guard band >= 0, band < bandCount else { return nil }
        let c0 = Int(bandStart[band]), c1 = Int(bandStart[band + 1])
        guard c1 > c0 else { return nil }
        let w = c1 - c0
        guard let ctx = CGContext(data: nil, width: w, height: height, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<height {
            for x in 0..<w {
                let p = px + (y * w + x) * 4
                guard let ink = Ribbon.ink(mask[y * width + c0 + x] & inks) else { p[0] = 0; p[1] = 0; p[2] = 0; p[3] = 0; continue }
                let k = 255 * CGFloat(PrintRoll.weight(x: x, y: y, band: band, wide: w, ppi: Float(ppi)))
                p[0] = UInt8(ink.r * k); p[1] = UInt8(ink.g * k); p[2] = UInt8(ink.b * k); p[3] = UInt8(k)
            }
        }
        return ctx.makeImage()
    }
}
