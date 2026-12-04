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
        let line = size.width - 2.05 * inch                          // where the pins strike
        let top = (size.height - paper.width * inch) / 2, deep = paper.width * inch
        let feed = CGFloat(m.feed)
        func x(_ along: CGFloat) -> CGFloat { line - (feed - along) * inch }    // inches along the banner
        func gray(_ w: Double) -> Color { Color(white: w) }
        func across(_ r: CGRect, _ shades: [Double]) -> GraphicsContext.Shading {
            .linearGradient(Gradient(colors: shades.map(gray)), startPoint: CGPoint(x: r.minX, y: 0), endPoint: CGPoint(x: r.maxX, y: 0))
        }

        // the well the carriage runs in, between the cheeks and under the clear cover: dark inside
        let well = CGRect(x: line - 0.6 * inch, y: top - 0.6 * inch, width: 2.0 * inch, height: deep + 1.2 * inch)
        ctx.fill(Path(well), with: .linearGradient(Gradient(colors: [gray(0.1), gray(0.16), gray(0.08)]),
                                                   startPoint: CGPoint(x: well.minX, y: 0), endPoint: CGPoint(x: well.maxX, y: 0)))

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
            ctx.fill(Path(roundedRect: wheel, cornerRadius: 0.03 * inch), with: across(wheel, [0.05, 0.2, 0.13, 0.04]))
            // the teeth on the side that faces up catch the light, and close up toward each edge
            for k in 0..<teeth {
                let a = turned + Double(k) * 2 * .pi / Double(teeth)
                let facing = cos(a)
                guard facing > 0.08 else { continue }
                let gap = reach * 0.2 * facing
                let r = CGRect(x: line - reach * sin(a) - gap / 2, y: wheel.minY, width: gap, height: wheel.height)
                ctx.fill(Path(r.intersection(wheel)), with: .color(.white.opacity(0.06 + 0.24 * facing)))
            }
            ctx.stroke(Path(roundedRect: wheel, cornerRadius: 0.03 * inch), with: .color(.black.opacity(0.6)), lineWidth: max(0.5, 0.01 * inch))
        }
        ctx.fill(Path(roundedRect: roller, cornerRadius: 0.05 * inch), with: across(roller, [0.08, 0.3, 0.2, 0.06]))

        // the paper, from its leading edge to just past the head
        let lead = x(-paper.start)
        let left = max(lead, -4), right = min(x(paper.length - paper.start), line + 0.42 * inch)    // it goes round the roller, out of sight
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

        // the paper darkens as it turns away round the roller
        if right > line {
            let bend = CGRect(x: line, y: top, width: right - line, height: deep)
            ctx.fill(Path(bend), with: .linearGradient(Gradient(colors: [.black.opacity(0), .black.opacity(0.07), .black.opacity(0.3)]),
                                                       startPoint: CGPoint(x: line, y: 0), endPoint: CGPoint(x: line + 0.42 * inch, y: 0)))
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
                let a = inkDeep / inch - CGFloat(max(m.from, m.head)), z = inkDeep / inch - CGFloat(min(m.from, m.head))
                var c = ctx
                c.clip(to: Path(CGRect(x: r.minX, y: inkTop + a * inch, width: r.width, height: (z - a) * inch)))
                c.draw(Image(decorative: laying, scale: 1).interpolation(sharp ? .none : .medium), in: r)
            }
        }

        // the steel rod the carriage slides on, and the toothed belt that pulls it along
        let headY = inkTop + inkDeep - CGFloat(m.head) * inch       // home is at the printer's left: the bottom here
        let rod = CGRect(x: line + 0.56 * inch, y: top - 0.5 * inch, width: 0.14 * inch, height: deep + inch)
        ctx.fill(Path(rod), with: across(rod, [0.2, 0.62, 0.36, 0.16]))
        let belt = CGRect(x: line + 0.95 * inch, y: top - 0.5 * inch, width: 0.17 * inch, height: deep + inch)
        ctx.fill(Path(belt), with: .color(gray(0.24)))
        var teeth = Path()
        teeth.move(to: CGPoint(x: belt.midX, y: belt.minY)); teeth.addLine(to: CGPoint(x: belt.midX, y: belt.maxY))
        ctx.stroke(teeth, with: .color(gray(0.1)), style: StrokeStyle(lineWidth: belt.width, dash: [0.03 * inch, 0.035 * inch],
                                                                     dashPhase: -(headY - belt.minY).truncatingRemainder(dividingBy: 0.065 * inch)))

        // The carriage, seen from above as on an ImageWriter II. The ribbon cartridge is black
        // and nearly square, with most of it out of sight under the lid. What shows is its two
        // arms, which lean in from the box's shoulders to end a little apart at the paper. The
        // ribbon crosses the gap between their tips, between the pins and the paper. The head
        // stands in the window between the arms: a can with flat faces, dark blue and glossy,
        // with a pale band around its base.
        func at(_ u: CGFloat, _ v: CGFloat) -> CGPoint { CGPoint(x: line + v * inch, y: headY + u * inch) }  // u along the rail, v back from the paper
        func box(_ u0: CGFloat, _ u1: CGFloat, _ v0: CGFloat, _ v1: CGFloat) -> CGRect {
            CGRect(x: line + v0 * inch, y: headY + u0 * inch, width: (v1 - v0) * inch, height: (u1 - u0) * inch)
        }
        func rounded(_ points: [(CGFloat, CGFloat)], _ radius: CGFloat) -> Path {
            let points = points.map { at($0.0, $0.1) }
            var p = Path()
            let n = points.count
            p.move(to: CGPoint(x: (points[n - 1].x + points[0].x) / 2, y: (points[n - 1].y + points[0].y) / 2))
            for i in 0..<n { p.addArc(tangent1End: points[i], tangent2End: points[(i + 1) % n], radius: radius) }
            p.closeSubpath()
            return p
        }
        func down(_ r: CGRect, _ colors: [Color]) -> GraphicsContext.Shading {     // shaded from one side of the head to the other
            .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: 0, y: r.minY), endPoint: CGPoint(x: 0, y: r.maxY))
        }
        let hair = max(0.5, 0.01 * inch)
        // The two arms are not alike: one leans out further and has the wider shoulder.
        let outer = rounded([(-0.29, 0.06), (-0.59, 0.3), (-1.31, 1.62), (-1.31, 1.9), (1.52, 1.9), (1.52, 1.62), (0.94, 0.37), (0.33, 0.06),
                             (0.24, 0.06), (0.8, 0.67), (0.8, 1.7), (-0.59, 1.7), (-0.59, 0.67), (-0.24, 0.06)], 0.035 * inch)
        let opening = rounded([(-0.24, 0.06), (-0.59, 0.67), (-0.59, 1.7), (0.8, 1.7), (0.8, 0.67), (0.24, 0.06)], 0.035 * inch)

        // what shows between the legs: the carriage under the head
        ctx.fill(outer.offsetBy(dx: -0.02 * inch, dy: 0.05 * inch), with: .color(.black.opacity(0.3)))
        ctx.fill(opening, with: .color(gray(0.27)))
        let sled = box(-0.45, 0.6, 1.0, 1.5)
        ctx.fill(Path(roundedRect: sled, cornerRadius: 0.05 * inch), with: .color(gray(0.36)))

        // the head: copper windings, one coil for each pin, under a black plastic cover. The
        // copper shows around the base and in the gaps between the cover's faces.
        let copper = Color(red: 0.78, green: 0.47, blue: 0.2), dull = Color(red: 0.5, green: 0.27, blue: 0.1)
        var base = Path()
        base.move(to: at(-0.4, 0.84)); base.addQuadCurve(to: at(0.4, 0.84), control: at(0, 1.2)); base.closeSubpath()
        ctx.fill(base, with: .color(gray(0.07)))
        var band = Path()
        band.move(to: at(-0.39, 0.87)); band.addQuadCurve(to: at(0.39, 0.87), control: at(0, 1.1))
        ctx.stroke(band, with: .color(copper), style: StrokeStyle(lineWidth: 0.05 * inch, lineCap: .round))
        let can = rounded([(-0.4, 0.5), (-0.4, 0.9), (0.4, 0.9), (0.4, 0.5), (0.24, 0.42), (-0.24, 0.42)], 0.05 * inch)
        ctx.drawLayer { c in
            c.clip(to: can)
            let whole = box(-0.4, 0.4, 0.4, 0.92)
            c.fill(Path(whole), with: down(whole, [dull, copper, dull, copper, dull, copper, dull]))
            // the turns of wire, as fine lines across each coil
            var turns = Path()
            var v: CGFloat = 0.44
            while v < 0.92 { turns.move(to: at(-0.4, v)); turns.addLine(to: at(0.4, v)); v += 0.028 }
            c.stroke(turns, with: .color(.black.opacity(0.3)), lineWidth: max(0.5, 0.009 * inch))
            // the cover: a flat face in the middle and one turned away to each side
            for (u0, u1) in [(-0.4, -0.235), (-0.165, 0.165), (0.235, 0.4)] as [(CGFloat, CGFloat)] {
                let face = box(u0, u1, 0.4, 0.865)
                c.fill(Path(roundedRect: face, cornerRadius: 0.025 * inch), with: down(face, [gray(0.2), gray(0.07), gray(0.05), gray(0.14)]))
                c.fill(Path(box(u0 + 0.03, u0 + 0.06, 0.5, 0.82)), with: .color(.white.opacity(0.13)))     // a gleam down the plastic
            }
            c.fill(Path(box(-0.4, 0.4, 0.4, 0.5)), with: .color(gray(0.06)))                              // the cover's lip at the paper end
        }
        ctx.stroke(can, with: .color(.black.opacity(0.7)), lineWidth: hair)
        // at the paper end: a metal bracket, and the pale guide the pins run through
        let bracket = box(-0.2, 0.2, 0.3, 0.42)
        ctx.fill(Path(roundedRect: bracket, cornerRadius: 0.02 * inch), with: down(bracket, [gray(0.7), gray(0.4), gray(0.62)]))
        let guide = box(-0.04, 0.12, 0.18, 0.36)
        ctx.fill(Path(roundedRect: guide, cornerRadius: 0.035 * inch), with: down(guide, [Color(red: 0.97, green: 0.96, blue: 0.9), Color(red: 0.74, green: 0.72, blue: 0.65)]))
        ctx.stroke(Path(roundedRect: guide, cornerRadius: 0.035 * inch), with: .color(.black.opacity(0.4)), lineWidth: hair)

        // the cartridge around it, a little lighter along each leg's outer edge
        ctx.fill(outer, with: .color(gray(0.1)))
        ctx.drawLayer { c in
            c.clip(to: outer)
            for (side, line) in [(-1, [(-0.29, 0.06), (-0.59, 0.3), (-1.31, 1.62)]), (1, [(0.33, 0.06), (0.94, 0.37), (1.52, 1.62)])] as [(Int, [(CGFloat, CGFloat)])] {
                var edge = Path()
                edge.addLines(line.map { at($0.0, $0.1) })
                c.stroke(edge, with: .color(.white.opacity(side < 0 ? 0.13 : 0.06)), lineWidth: 0.16 * inch)
            }
        }
        ctx.stroke(outer, with: .color(.white.opacity(0.12)), lineWidth: 1)

        // the ribbon from one arm's tip to the other's, in the ink that is in front of the pins
        let ink = Ribbon.ink(m.ink) ?? .black
        let ribbon = box(-0.3, 0.3, 0.03, 0.1)
        ctx.fill(Path(ribbon), with: .color(Color(red: ink.r, green: ink.g, blue: ink.b)))
        ctx.stroke(Path(ribbon), with: .color(.black.opacity(0.4)), lineWidth: hair)

        // The clear plastic cover, from just past where the paper is printed to the lid, and
        // from one gear to the other. It curves over the roller and lies flat over the carriage,
        // so the curved part has a bright streak down it and the flat part an even sheen.
        let bar = CGRect(x: line - 0.6 * inch, y: top - 0.46 * inch, width: 1.83 * inch, height: deep + 0.92 * inch)
        let clear = Path(roundedRect: bar, cornerRadius: 0.06 * inch)
        let crease = line + 0.46 * inch
        ctx.drawLayer { c in
            c.clip(to: clear)
            let curved = CGRect(x: bar.minX, y: bar.minY, width: crease - bar.minX, height: bar.height)
            c.fill(Path(curved), with: .linearGradient(Gradient(stops: [
                .init(color: .white.opacity(0.34), location: 0), .init(color: .white.opacity(0.14), location: 0.12),
                .init(color: .white.opacity(0.16), location: 0.24), .init(color: .white.opacity(0.4), location: 0.33),
                .init(color: .white.opacity(0.16), location: 0.42), .init(color: .white.opacity(0.12), location: 0.7),
                .init(color: .black.opacity(0.1), location: 1)]),
                startPoint: CGPoint(x: curved.minX, y: 0), endPoint: CGPoint(x: curved.maxX, y: 0)))
            let flat = CGRect(x: crease, y: bar.minY, width: bar.maxX - crease, height: bar.height)
            c.fill(Path(flat), with: .color(.white.opacity(0.13)))
            c.fill(Path(flat), with: .linearGradient(Gradient(colors: [.white.opacity(0.1), .white.opacity(0), .white.opacity(0.07)]),
                                                     startPoint: CGPoint(x: flat.minX, y: flat.minY), endPoint: CGPoint(x: flat.maxX, y: flat.maxY)))
            // where the curve meets the flat
            c.fill(Path(CGRect(x: crease - 0.012 * inch, y: bar.minY, width: 0.024 * inch, height: bar.height)), with: .color(.white.opacity(0.45)))
        }
        ctx.stroke(clear, with: .color(.white.opacity(0.75)), lineWidth: max(0.5, 0.014 * inch))
        ctx.stroke(Path(roundedRect: bar.insetBy(dx: 0.05 * inch, dy: 0.05 * inch), cornerRadius: 0.04 * inch), with: .color(.black.opacity(0.1)), lineWidth: max(0.5, 0.01 * inch))
        var ribs = Path()
        var ry = top + 0.6 * inch
        while ry < top + deep - 0.3 * inch {
            ribs.move(to: CGPoint(x: bar.minX + 0.05 * inch, y: ry)); ribs.addLine(to: CGPoint(x: crease, y: ry))
            ry += 1.6 * inch
        }
        ctx.stroke(ribs, with: .color(.white.opacity(0.5)), lineWidth: max(0.5, 0.02 * inch))

        // the case: a lid over everything past the head and a cheek at each end of the roller
        let lid = CGRect(x: line + 1.3 * inch, y: top - 1.08 * inch, width: size.width - line, height: deep + 2.16 * inch)
        var shell = Path(roundedRect: lid, cornerRadius: 0.16 * inch)
        for y in [lid.minY, lid.maxY - 0.62 * inch] {
            shell.addRoundedRect(in: CGRect(x: line - 0.72 * inch, y: y, width: 2.3 * inch, height: 0.62 * inch),
                                 cornerSize: CGSize(width: 0.16 * inch, height: 0.16 * inch))
        }
        ctx.fill(shell.offsetBy(dx: -0.04 * inch, dy: 0), with: .color(.black.opacity(0.22)))
        ctx.fill(shell, with: .color(caseColor))
        // the dark foam strip along the lid's edge
        ctx.fill(Path(CGRect(x: lid.minX - 0.07 * inch, y: lid.minY + 0.62 * inch, width: 0.07 * inch, height: lid.height - 1.24 * inch)), with: .color(gray(0.13)))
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
