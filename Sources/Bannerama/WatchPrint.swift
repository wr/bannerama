// Watch It Print: the banner coming out of a dot matrix printer, with the noise. The head sweeps
// across the paper a band at a time, once for each ink, and the fanfold paper steps through.
// In a wide window the paper runs out to the left so the words read as they appear; in a tall
// one the whole picture is turned so the paper runs up.
import SwiftUI

/// One showing of a print: where it has got to, and whether it is going.
final class PrintRun: ObservableObject {
    @Published var job: PrintRoll?
    @Published var playing = false
    @Published var finished = false
    @Published var drawn = 0                // bumped to draw again while stopped
    var time = 0.0                          // seconds into the print, at real speed
    var speed = 1.0
    var soundOn = true
    private var last: Date?
    private var sound: PrinterSound?
    private var bands: (band: Int, images: [UInt8: CGImage]) = (-1, [:])
    private var frames = (count: 0, since: Date())

    func load(_ job: PrintRoll) {
        self.job = job
        sound = PrinterSound(job: job)
        time = 0; finished = false
        play()
    }

    func play() {
        guard let job else { return }
        if finished || time >= job.total { time = 0; finished = false }
        last = nil
        playing = true
        if soundOn { sound?.start() }
        sound?.set(time: time, speed: speed)
    }

    func pause() {
        playing = false
        sound?.set(time: time, speed: 0)
        drawn += 1
        rest()
    }

    func skip() {
        guard let job else { return }
        time = job.total
        finish()
    }

    private func finish() {
        finished = true; playing = false
        sound?.set(time: time, speed: 0)
        drawn += 1
        rest()
    }

    /// Once the last sound has rung out, nothing needs to be listening.
    private func rest() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, !self.playing else { return }
            self.sound?.stop()
        }
    }

    func setSound(_ on: Bool) {
        soundOn = on
        if !on { sound?.stop() } else if playing { sound?.start() }
    }

    func close() {
        playing = false
        sound?.stop()
        if env["BANNERAMA_FPS"] != nil { print("CLOSED, sound \(sound?.isOn == true ? "on" : "off")"); fflush(stdout) }
        sound = nil
    }

    /// Moves the print on to `date`, a frame at a time, and tells the sound where it is.
    func tick(_ date: Date) -> Double {
        guard let job, playing else { return time }
        let step = min(0.1, date.timeIntervalSince(last ?? date))    // a stall is a pause, not a jump
        last = date
        time = min(job.total, time + step * speed)
        sound?.set(time: time, speed: speed)
        if time >= job.total { DispatchQueue.main.async { if self.playing { self.finish() } } }
        if env["BANNERAMA_FPS"] != nil {
            frames.count += 1
            let d = date.timeIntervalSince(frames.since)
            if d >= 2 {
                // how far the sound is from the picture, in milliseconds as heard
                let apart = sound?.position.map { String(format: ", %+.0f ms apart", ($0 - time) / speed * 1000) } ?? ""
                print(String(format: "FPS %.1f at %.0f of %.0f s, sound %@%@", Double(frames.count) / d, time, job.total, sound?.isOn == true ? "on" : "off", apart))
                fflush(stdout)
                frames = (0, date)
            }
        }
        return time
    }

    /// The band under the head with only `inks` down. Kept until the head moves to the next band.
    func band(_ band: Int, _ inks: UInt8) -> CGImage? {
        guard let job, inks != 0 else { return nil }
        if bands.band != band { bands = (band, [:]) }
        if let image = bands.images[inks] { return image }
        let image = job.bandImage(band, inks: inks)
        bands.images[inks] = image
        return image
    }
}

struct WatchPrint: View {
    let banner: Banner
    let close: () -> Void
    @StateObject private var run = PrintRun()
    @State private var printed = 0                      // goes up when the banner changes, to print the new one
    @AppStorage("printSound") private var soundOn = true
    @AppStorage("printSpeed") private var speed = 1.0
    @Environment(\.displayScale) private var displayScale

    static let speeds: [Double] = [1, 4, 16, 64]

    var body: some View {
        ZStack {
            if let job = run.job {
                TimelineView(.animation(paused: !run.playing)) { frame in
                    let m = job.moment(at: run.tick(frame.date))
                    let laid = run.band(m.band, m.done)
                    let laying = m.printing ? run.band(m.band, m.done | m.ink) : nil
                    let scale = displayScale
                    let _ = run.drawn
                    Canvas { ctx, size in
                        PrinterPicture.draw(&ctx, size: size, job: job, m: m, laid: laid, laying: laying, displayScale: scale)
                    }
                }
                .accessibilityLabel(run.finished ? "The printed banner" : "The banner being printed")
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom) { controls.padding(.horizontal, 8).padding(.bottom, 10) }
        .background(Desk().ignoresSafeArea())
        .task(id: printed) {
            run.close()
            run.soundOn = soundOn
            run.speed = env["BANNERAMA_SPEED"].flatMap { Double($0) } ?? speed
            let banner = banner
            let job = await Task.detached(priority: .userInitiated) { PrintRoll(Layout(banner)) }.value
            guard !Task.isCancelled else { return }
            if let path = env["BANNERAMA_SOUND"] { writeSoundCheck(job, to: path, speed: run.speed) }
            run.load(job)
        }
        .onChange(of: banner) { printed += 1 }           // Surprise Me or a ready-made banner: start again
        .onChange(of: speed) { run.speed = speed }
        .onChange(of: soundOn) { run.setSound(soundOn) }
        .onDisappear { run.close() }
    }

    // MARK: the buttons

    var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                playButton
                speedPicker
                progress.frame(width: 220)
                skipButton
                soundButton
                closeButton
            }
            VStack(spacing: 10) {
                progress
                HStack(spacing: 10) {
                    playButton
                    speedPicker
                    Spacer(minLength: 0)
                    skipButton
                    soundButton
                    closeButton
                }
            }
            .frame(maxWidth: 420)
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    var playButton: some View {
        Button { run.playing ? run.pause() : run.play() } label: {
            Image(systemName: run.finished ? "arrow.counterclockwise" : run.playing ? "pause.fill" : "play.fill")
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.borderless)
        .keyboardShortcut(.space, modifiers: [])
        .disabled(run.job == nil)
        .help(run.finished ? "Print it again" : run.playing ? "Pause" : "Play")
        .accessibilityLabel(run.finished ? "Print Again" : run.playing ? "Pause" : "Play")
    }

    var speedPicker: some View {
        Picker("Speed", selection: $speed) {
            ForEach(WatchPrint.speeds, id: \.self) { s in Text("\(Int(s))×").tag(s) }
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
        .help("How fast it prints. 1× is as slow as a real printer.")
    }

    /// How far along the print is, and how long is left at this speed.
    var progress: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let total = run.job?.total ?? 1
            VStack(alignment: .leading, spacing: 3) {
                ProgressView(value: min(1, run.time / total))
                Text(WatchPrint.timeLeft((total - run.time) / max(1, run.speed), finished: run.finished))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    var skipButton: some View {
        Button { run.skip() } label: { Image(systemName: "forward.end.fill").frame(width: 22, height: 22) }
            .buttonStyle(.borderless)
            .disabled(run.job == nil || run.finished)
            .help("Skip to the end")
            .accessibilityLabel("Skip to the End")
    }

    var soundButton: some View {
        Button { soundOn.toggle() } label: {
            Image(systemName: soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill").frame(width: 22, height: 22)
        }
        .buttonStyle(.borderless)
        .help(soundOn ? "Turn the printer sound off" : "Turn the printer sound on")
        .accessibilityLabel("Sound")
        .accessibilityValue(soundOn ? "On" : "Off")
    }

    var closeButton: some View {
        Button("Close") { run.close(); close() }      // the sound stops now, not when the preview has faded
            .keyboardShortcut(.cancelAction)
            .help("Go back to the banner")
    }

    static func timeLeft(_ seconds: Double, finished: Bool) -> String {
        if finished || seconds <= 0 { return "Finished" }
        if seconds < 50 { return "Less than a minute left" }
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "About \(minutes) \(minutes == 1 ? "minute" : "minutes") left" }
        let hours = minutes / 60, rest = minutes % 60
        return "About \(hours) hr\(rest == 0 ? "" : " \(rest) min") left"
    }
}

// MARK: the picture

/// The printer and the paper going through it, drawn as if the paper ran out to the left: the
/// head's line is near the right edge and the head moves up and down it. In a tall window the
/// whole picture is turned a quarter turn, so the paper runs up and the head goes side to side.
enum PrinterPicture {
    static let paperColor = Color(cgColor: Ink.paper)
    static let caseColor = Color(red: 0.87, green: 0.86, blue: 0.82)

    static func draw(_ ctx: inout GraphicsContext, size: CGSize, job: PrintRoll, m: PrintMoment,
                     laid: CGImage?, laying: CGImage?, displayScale: CGFloat) {
        var size = size
        if size.height > size.width {
            ctx.translateBy(x: size.width, y: 0)
            ctx.rotate(by: .degrees(90))
            size = CGSize(width: size.height, height: size.width)
        }
        let paper = job.paper
        let inch = min(size.height / 11.8, size.width / 8)          // points to the inch
        let line = size.width - 2.5 * inch                          // where the pins strike
        let top = (size.height - paper.width * inch) / 2, deep = paper.width * inch
        let feed = CGFloat(m.feed)
        func x(_ along: CGFloat) -> CGFloat { line - (feed - along) * inch }    // inches along the banner
        func gray(_ w: Double) -> Color { Color(white: w) }
        func across(_ r: CGRect, _ shades: [Double]) -> GraphicsContext.Shading {
            .linearGradient(Gradient(colors: shades.map(gray)), startPoint: CGPoint(x: r.minX, y: 0), endPoint: CGPoint(x: r.maxX, y: 0))
        }

        // the platen: the roller the paper wraps around. A gear on the shaft at each end joins it
        // to the case, and turns as the paper goes through.
        let roller = CGRect(x: line - 0.42 * inch, y: top - 0.14 * inch, width: 0.84 * inch, height: deep + 0.28 * inch)
        let turned = Double(feed) / 0.42                            // radians: the paper goes at the roller's own speed
        for out in [CGFloat(-1), 1] {
            let end = out < 0 ? roller.minY : roller.maxY
            let shaft = CGRect(x: line - 0.1 * inch, y: min(end, end + out * 0.5 * inch), width: 0.2 * inch, height: 0.5 * inch)
            ctx.fill(Path(shaft), with: across(shaft, [0.4, 0.85, 0.6, 0.35]))
            let reach = 0.5 * inch, teeth = 14
            let wheel = CGRect(x: line - reach, y: min(end + out * 0.04 * inch, end + out * 0.3 * inch), width: 2 * reach, height: 0.26 * inch)
            ctx.fill(Path(roundedRect: wheel.offsetBy(dx: -0.03 * inch, dy: 0), cornerRadius: 0.03 * inch), with: .color(.black.opacity(0.2)))
            ctx.fill(Path(roundedRect: wheel, cornerRadius: 0.03 * inch), with: across(wheel, [0.5, 0.9, 0.8, 0.45]))
            // the gaps between the teeth on the side that faces up, closing up toward each edge
            for k in 0..<teeth {
                let a = turned + Double(k) * 2 * .pi / Double(teeth)
                let facing = cos(a)
                guard facing > 0.08 else { continue }
                let gap = reach * 0.2 * facing
                let r = CGRect(x: line - reach * sin(a) - gap / 2, y: wheel.minY, width: gap, height: wheel.height)
                ctx.fill(Path(r.intersection(wheel)), with: .color(.black.opacity(0.18 + 0.3 * facing)))
            }
            ctx.stroke(Path(roundedRect: wheel, cornerRadius: 0.03 * inch), with: .color(.black.opacity(0.35)), lineWidth: max(0.5, 0.01 * inch))
        }
        ctx.fill(Path(roundedRect: roller, cornerRadius: 0.05 * inch), with: across(roller, [0.08, 0.3, 0.2, 0.06]))

        // the paper, from its leading edge to just past the head
        let lead = x(-paper.start)
        let left = max(lead, -4), right = min(x(paper.length - paper.start), line + 0.3 * inch)
        if right > left {
            let sheet = CGRect(x: left, y: top, width: right - left, height: deep)
            ctx.fill(Path(sheet.insetBy(dx: -1.5, dy: -1.5)), with: .color(.black.opacity(0.16)))
            ctx.drawLayer { p in
                p.fill(Path(sheet), with: .color(paperColor))
                let a0 = (left - lead) / inch, a1 = (right - lead) / inch       // inches of paper in view
                // every other sheet a touch darker, so the sheets can be counted
                for k in Int(a0 / Fanfold.sheet)...Int(a1 / Fanfold.sheet) where k % 2 == 1 {
                    let r = CGRect(x: lead + CGFloat(k) * Fanfold.sheet * inch, y: top, width: Fanfold.sheet * inch, height: deep)
                    p.fill(Path(r.intersection(sheet)), with: .color(.black.opacity(0.022)))
                }
                // perforations along the strips and at each fold, which move with the paper
                let dash: [CGFloat] = [0.05 * inch, 0.035 * inch]
                var strips = Path()
                for y in [top + Fanfold.strip * inch, top + deep - Fanfold.strip * inch] {
                    strips.move(to: CGPoint(x: left, y: y)); strips.addLine(to: CGPoint(x: right, y: y))
                }
                p.stroke(strips, with: .color(gray(0.55).opacity(0.55)),
                         style: StrokeStyle(lineWidth: max(0.5, 0.012 * inch), dash: dash, dashPhase: (left - lead).truncatingRemainder(dividingBy: 0.085 * inch)))
                var folds = Path()
                var k = max(1, Int((a0 / Fanfold.sheet).rounded(.up)))
                while CGFloat(k) * Fanfold.sheet <= a1, CGFloat(k) * Fanfold.sheet < paper.length {
                    let fx = lead + CGFloat(k) * Fanfold.sheet * inch
                    folds.move(to: CGPoint(x: fx, y: top)); folds.addLine(to: CGPoint(x: fx, y: top + deep))
                    k += 1
                }
                p.stroke(folds, with: .color(gray(0.45).opacity(0.6)), style: StrokeStyle(lineWidth: max(0.5, 0.012 * inch), dash: dash))
                // tractor holes, which show what is under the paper
                var holes = Path()
                var n = max(0, Int((a0 - 0.25) / 0.5))
                while 0.25 + CGFloat(n) * 0.5 < a1 + 0.1 {
                    let hx = lead + (0.25 + CGFloat(n) * 0.5) * inch
                    for y in [top + Fanfold.strip / 2 * inch, top + deep - Fanfold.strip / 2 * inch] {
                        holes.addEllipse(in: CGRect(x: hx - 0.078 * inch, y: y - 0.078 * inch, width: 0.156 * inch, height: 0.156 * inch))
                    }
                    n += 1
                }
                p.blendMode = .clear
                p.fill(holes, with: .color(.black))
                p.blendMode = .normal
                p.stroke(holes, with: .color(.black.opacity(0.14)), lineWidth: max(0.5, 0.01 * inch))
            }
        }

        // the banner so far: every finished band, a piece at a time, then the band under the head
        let ppi = job.ppi
        let inkTop = top + paper.top * inch, inkDeep = job.layout.height * inch
        let sharp = inch * displayScale / ppi >= 2
        let finished = Int(job.bandStart[min(max(0, m.band), job.bandCount)])
        let edge = x(CGFloat(finished) / ppi)
        if finished > 0, edge > 0 {
            var c = ctx
            c.clip(to: Path(CGRect(x: -4, y: inkTop, width: edge + 4, height: inkDeep)))
            let first = max(0, Int(((feed - line / inch) * ppi / CGFloat(PrintRoll.tile)).rounded(.down)))
            let last = min(job.tiles.count - 1, (finished - 1) / PrintRoll.tile)
            if first <= last {
                for k in first...last {
                    let piece = job.tiles[k]
                    let r = CGRect(x: x(CGFloat(k * PrintRoll.tile) / ppi), y: inkTop, width: CGFloat(piece.width) / ppi * inch, height: inkDeep)
                    c.draw(Image(decorative: piece, scale: 1).interpolation(sharp ? .none : .medium), in: r)
                }
            }
        }
        if m.band >= 0, m.band < job.bandCount {
            let c0 = CGFloat(job.bandStart[m.band]) / ppi, c1 = CGFloat(job.bandStart[m.band + 1]) / ppi
            let r = CGRect(x: x(c0), y: inkTop, width: (c1 - c0) * inch, height: inkDeep)
            if let laid { ctx.draw(Image(decorative: laid, scale: 1).interpolation(sharp ? .none : .medium), in: r) }
            if let laying {
                // the ink going down now, as far as the head has got
                let a = CGFloat(min(m.from, m.head)), z = CGFloat(max(m.from, m.head))
                var c = ctx
                c.clip(to: Path(CGRect(x: r.minX, y: inkTop + a * inch, width: r.width, height: (z - a) * inch)))
                c.draw(Image(decorative: laying, scale: 1).interpolation(sharp ? .none : .medium), in: r)
            }
        }

        // the two rails the carriage rides on
        for v in [0.84, 1.36] {
            let rail = CGRect(x: line + v * inch, y: top - 0.5 * inch, width: 0.13 * inch, height: deep + inch)
            ctx.fill(Path(rail), with: across(rail, [0.5, 0.9, 0.62, 0.4]))
        }

        // The carriage, seen from above as on an ImageWriter II. The ribbon cartridge is a wide
        // black box that rides along with the head. An arm at each end reaches forward to the
        // paper, and the ribbon runs from one arm's tip to the other's, between the pins and
        // the paper. The head sits in a notch in the middle of the box.
        let headY = inkTop + CGFloat(m.head) * inch
        func at(_ u: CGFloat, _ v: CGFloat) -> CGPoint { CGPoint(x: line + v * inch, y: headY + u * inch) }  // u along the rail, v back from the paper
        func box(_ u0: CGFloat, _ u1: CGFloat, _ v0: CGFloat, _ v1: CGFloat) -> CGRect {
            CGRect(x: line + v0 * inch, y: headY + u0 * inch, width: (v1 - v0) * inch, height: (u1 - u0) * inch)
        }
        func rounded(_ points: [CGPoint], _ radius: CGFloat) -> Path {
            var p = Path()
            let n = points.count
            p.move(to: CGPoint(x: (points[n - 1].x + points[0].x) / 2, y: (points[n - 1].y + points[0].y) / 2))
            for i in 0..<n { p.addArc(tangent1End: points[i], tangent2End: points[(i + 1) % n], radius: radius) }
            p.closeSubpath()
            return p
        }
        let hair = max(0.5, 0.01 * inch)

        // the ribbon across the gap, in the ink that is in front of the pins
        let ink = Ribbon.ink(m.ink) ?? .black
        let ribbon = box(-1.96, 1.96, 0.06, 0.125)
        ctx.fill(Path(ribbon), with: .color(Color(red: ink.r, green: ink.g, blue: ink.b)))
        ctx.stroke(Path(ribbon), with: .color(.black.opacity(0.4)), lineWidth: hair)

        // the head: the nose where the pins are, and the finned block behind it that sheds heat
        let nose = box(-0.1, 0.1, 0.13, 0.44)
        ctx.fill(Path(roundedRect: nose, cornerRadius: 0.03 * inch), with: .linearGradient(
            Gradient(colors: [gray(0.85), gray(0.5)]), startPoint: CGPoint(x: 0, y: nose.minY), endPoint: CGPoint(x: 0, y: nose.maxY)))
        let block = box(-0.36, 0.36, 0.42, 1.04)
        ctx.fill(Path(roundedRect: block, cornerRadius: 0.04 * inch), with: .linearGradient(
            Gradient(colors: [gray(0.78), gray(0.5)]), startPoint: CGPoint(x: 0, y: block.minY), endPoint: CGPoint(x: 0, y: block.maxY)))
        var fins = Path()
        for k in 1...6 {
            let fx = block.minX + block.width * CGFloat(k) / 7
            fins.move(to: CGPoint(x: fx, y: block.minY + 0.03 * inch)); fins.addLine(to: CGPoint(x: fx, y: block.maxY - 0.03 * inch))
        }
        ctx.stroke(fins, with: .color(.black.opacity(0.3)), lineWidth: max(0.5, 0.02 * inch))

        // the cartridge
        let outline: [(CGFloat, CGFloat)] = [
            (-2.2, 1.68), (-2.2, 0.3), (-2.1, 0.1), (-1.9, 0.1), (-1.7, 0.62), (-0.46, 0.62), (-0.46, 1.1),
            (0.46, 1.1), (0.46, 0.62), (1.7, 0.62), (1.9, 0.1), (2.1, 0.1), (2.2, 0.3), (2.2, 1.68),
        ]
        let cartridge = rounded(outline.map { at($0.0, $0.1) }, 0.05 * inch)
        let whole = box(-2.2, 2.2, 0.1, 1.68)
        ctx.fill(cartridge.offsetBy(dx: -0.02 * inch, dy: 0.05 * inch), with: .color(.black.opacity(0.28)))
        ctx.fill(cartridge, with: across(whole, [0.25, 0.2, 0.15, 0.11]))
        ctx.stroke(cartridge, with: .color(.white.opacity(0.14)), lineWidth: 1)
        // the raised lid of the box, where the ribbon is packed, and the seam around it
        let packed = rounded([(-2.08, 1.58), (-2.08, 0.74), (-0.58, 0.74), (-0.58, 1.22), (0.58, 1.22), (0.58, 0.74), (2.08, 0.74), (2.08, 1.58)]
            .map { at($0.0, $0.1) }, 0.06 * inch)
        ctx.fill(packed, with: .color(.white.opacity(0.045)))
        ctx.stroke(packed, with: .color(.black.opacity(0.5)), lineWidth: hair)
        ctx.stroke(packed.offsetBy(dx: 0.012 * inch, dy: 0.012 * inch), with: .color(.white.opacity(0.07)), lineWidth: hair)
        // the knob that winds the ribbon on, which the carriage turns as it goes
        let hub = at(-1.5, 1.16), knob = 0.2 * inch
        ctx.fill(Path(ellipseIn: CGRect(x: hub.x - knob, y: hub.y - knob + 0.03 * inch, width: 2 * knob, height: 2 * knob)), with: .color(.black.opacity(0.4)))
        ctx.fill(Path(ellipseIn: CGRect(x: hub.x - knob, y: hub.y - knob, width: 2 * knob, height: 2 * knob)), with: .radialGradient(
            Gradient(colors: [gray(0.34), gray(0.16)]), center: CGPoint(x: hub.x - 0.05 * inch, y: hub.y - 0.05 * inch), startRadius: 0, endRadius: knob))
        var grip = Path()
        let wound = Double(m.head) * 2.2
        for k in 0..<20 {
            let a = wound + Double(k) * .pi / 10
            grip.move(to: CGPoint(x: hub.x + knob * 0.78 * cos(a), y: hub.y + knob * 0.78 * sin(a)))
            grip.addLine(to: CGPoint(x: hub.x + knob * cos(a), y: hub.y + knob * sin(a)))
        }
        ctx.stroke(grip, with: .color(.black.opacity(0.55)), lineWidth: max(0.5, 0.018 * inch))
        var mark = Path()
        mark.move(to: CGPoint(x: hub.x + knob * 0.15 * cos(wound), y: hub.y + knob * 0.15 * sin(wound)))
        mark.addLine(to: CGPoint(x: hub.x + knob * 0.62 * cos(wound), y: hub.y + knob * 0.62 * sin(wound)))
        ctx.stroke(mark, with: .color(.white.opacity(0.75)), style: StrokeStyle(lineWidth: max(1, 0.03 * inch), lineCap: .round))
        // its label, left blank
        let label = box(0.86, 1.86, 0.94, 1.4)
        ctx.fill(Path(roundedRect: label, cornerRadius: 0.03 * inch), with: .color(gray(0.8)))
        var rules = Path()
        for v in [1.08, 1.2] { rules.move(to: at(1.0, v)); rules.addLine(to: at(1.72, v)) }
        ctx.stroke(rules, with: .color(.black.opacity(0.25)), lineWidth: hair)

        // the case: a lid over everything past the head and a cheek at each end of the roller
        let lid = CGRect(x: line + 1.78 * inch, y: top - 1.08 * inch, width: size.width - line, height: deep + 2.16 * inch)
        var shell = Path(roundedRect: lid, cornerRadius: 0.16 * inch)
        for y in [lid.minY, lid.maxY - 0.62 * inch] {
            shell.addRoundedRect(in: CGRect(x: line - 0.72 * inch, y: y, width: 2.7 * inch, height: 0.62 * inch),
                                 cornerSize: CGSize(width: 0.16 * inch, height: 0.16 * inch))
        }
        ctx.fill(shell.offsetBy(dx: -0.04 * inch, dy: 0), with: .color(.black.opacity(0.22)))
        ctx.fill(shell, with: .color(caseColor))
        // the grooves down the lid
        var grooves = Path()
        var gx = lid.minX + 0.3 * inch
        while gx < size.width {
            grooves.move(to: CGPoint(x: gx, y: lid.minY + 0.62 * inch)); grooves.addLine(to: CGPoint(x: gx, y: lid.maxY - 0.62 * inch))
            gx += 0.11 * inch
        }
        ctx.stroke(grooves, with: .color(.black.opacity(0.16)), lineWidth: max(0.5, 0.02 * inch))
        ctx.fill(Path(CGRect(x: lid.minX, y: lid.minY + 0.62 * inch, width: 0.05 * inch, height: lid.height - 1.24 * inch)), with: .color(.white.opacity(0.5)))
        // the power light
        let light = CGRect(x: line + 0.2 * inch, y: lid.maxY - 0.4 * inch, width: 0.3 * inch, height: 0.12 * inch)
        ctx.fill(Path(roundedRect: light, cornerRadius: 0.06 * inch), with: .color(Color(red: 0.25, green: 0.8, blue: 0.35)))
    }
}

// MARK: checking the sound without ears

/// Writes a minute of a job's sound to a WAV file at `path`, and says how loud it is.
func writeSoundCheck(_ job: PrintRoll, to path: String, speed: Double) {
    let rate = 44100.0
    let from = env["BANNERAMA_SOUND_FROM"].flatMap { Double($0) } ?? 0
    let seconds = min(60, (job.total - from) / speed + 1)
    let samples = PrinterSound.samples(of: job, from: from, seconds: seconds, speed: speed, rate: rate)
    var data = Data()
    func put<T>(_ v: T) { withUnsafeBytes(of: v) { data.append(contentsOf: $0) } }
    let bytes = UInt32(samples.count * 2)
    data.append(contentsOf: Array("RIFF".utf8)); put(36 + bytes); data.append(contentsOf: Array("WAVEfmt ".utf8))
    put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
    data.append(contentsOf: Array("data".utf8)); put(bytes)
    var peak: Float = 0, sum: Float = 0
    for s in samples { peak = max(peak, abs(s)); sum += s * s; put(Int16(max(-1, min(1, s)) * 32767)) }
    try? data.write(to: URL(fileURLWithPath: path))
    print(String(format: "SOUND %.1f s at %.0f×, peak %.3f, rms %.3f, %d steps, %.0f s of printing", seconds, speed, peak,
                 (sum / Float(max(1, samples.count))).squareRoot(), job.stepCount, job.total))
    fflush(stdout)
}
