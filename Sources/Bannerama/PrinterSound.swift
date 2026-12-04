// The sound of an ImageWriter II, made here and not recorded, to what was measured from a real
// one printing a test page with each of its noises by itself (notes: bannerama/sound-test):
//   - the pins fire on a fixed clock of about 1435 columns a second, a click for each column
//     that has a dot. They are by far the loudest thing and bright, with as much sound from
//     4000 to 16000 Hz as below. One pin is a good third as loud as all eight, and four are
//     nearly as loud as eight;
//   - the carriage motor holds one steady, nearly pure note, 797 Hz, for as long as the head
//     crosses at print speed, much quieter than the pins;
//   - every move of the head starts and stops with a knock, low and short. A dash over blank
//     paper or back to the start of a line is those two knocks with a faint hiss between;
//   - only when the printer runs the head home, at the start, does it hum: 233 Hz, with its
//     octave at 466 the strongest part, slowly, and then three knocks and a second of shuffling;
//   - a line feed is one soft knock. Paper running through, and the shuffle after homing, is a
//     quiet ratchet: small ticks, a couple of hundred a second and not quite even, with no note;
//   - the ribbon bringing up another ink makes no sound that could be picked out, so it has none.
import AVFoundation
import Foundation
import os

/// A ringing filter: what a knock on one part of the printer sounds like.
struct Ring {
    var b0: Float, a1: Float, a2: Float
    var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0
    init(hz: Double, q: Double, rate: Double) {
        let w = 2 * Double.pi * hz / rate, alpha = sin(w) / (2 * q), a0 = 1 + alpha
        b0 = Float(alpha / a0); a1 = Float(-2 * cos(w) / a0); a2 = Float((1 - alpha) / a0)
    }
    @inline(__always) mutating func run(_ x: Float) -> Float {
        let y = b0 * (x - x2) - a1 * y1 - a2 * y2
        x2 = x1; x1 = x; y2 = y1; y1 = y
        return y
    }
}

/// Turns a print job into sound, a buffer at a time. It follows the picture's clock: the picture
/// says what time it is in the print and how fast it is going, and the sound keeps to that.
final class PrinterVoice {
    let job: PrintRoll
    let rate: Double                        // samples a second
    private let lock = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
    // what the picture last said, under the lock
    private var saidTime = 0.0, saidAt = 0.0, saidSpeed = 0.0, saidGain: Float = 0
    // the sound's own copy, and where it has got to
    private var heardTime = 0.0, heardAt = 0.0, heardSpeed = 0.0, heardGain: Float = 0
    private var t = 0.0, index = 0
    private var gain: Float = 0
    private var seed: UInt32 = 0x2545F491
    // the pins
    private var pinPhase = 0.0, pinLevel: Float = 0, pinClick: Float = 0
    private var headA: Ring, headB: Ring, headC: Ring, headD: Ring, caseRing: Ring
    private let pinDecay: Float
    // the carriage
    private var motorPhase = 0.0, underPhase = 0.0
    // the motor is never steady: its strength swells and its note wanders, at random
    private var swell: Float = 0, wander: Float = 0, whoosh: Ring
    private let swellRate: Float, swellGain: Float, wanderRate: Float, wanderGain: Float
    private var note: Float = 0             // how much of the motor's steady note is sounding
    private var busy: Float = 0             // how much the pins are firing just now
    private var home: Float = 0             // how much of the hum of a long run is sounding
    private var knock: Float = 0            // a knock, as the head starts or stops or the paper steps
    private var knockA: Ring, knockB: Ring, knockC: Ring
    private let knockDecay: Float
    private var settled = 0                 // the knocks made so far as the printer settles after homing
    private var rap: Float = 0              // the knock coming on, so that it has no hard edge
    // the ratchet of paper running through, and the faint hiss of a dash
    private var rustle: Float = 0, hiss: Float = 0, softer: Float = 0
    private var ratchetPhase = 0.0, ratchetStep = 230.0, tick: Float = 0
    private var tickA: Ring, tickB: Ring
    // the shuffle after homing: a quick, uneven rattle with a ring near 1900 Hz
    private var shuffle: Float = 0, scuffPhase = 0.0, scuffStep = 400.0, scuff: Float = 0
    private var scuffA: Ring, scuffB: Ring, scuffC: Ring
    // the motor's slow unsteadiness
    private var wobblePhase = 0.0, flutterPhase = 0.0, drift: Float = 0
    // the paper
    private var tickPhase = 0.0

    init(job: PrintRoll, rate: Double) {
        self.job = job; self.rate = rate
        lock.initialize(to: os_unfair_lock())
        headA = Ring(hz: 1350, q: 5, rate: rate); headB = Ring(hz: 2750, q: 7, rate: rate)
        headC = Ring(hz: 5000, q: 2.5, rate: rate); headD = Ring(hz: 8200, q: 2, rate: rate); caseRing = Ring(hz: 390, q: 3, rate: rate)
        tickA = Ring(hz: 700, q: 1.4, rate: rate); tickB = Ring(hz: 3000, q: 1.2, rate: rate)
        scuffA = Ring(hz: 1880, q: 5, rate: rate); scuffB = Ring(hz: 520, q: 1.1, rate: rate); scuffC = Ring(hz: 4600, q: 1.3, rate: rate)
        knockA = Ring(hz: 330, q: 1.6, rate: rate); knockB = Ring(hz: 600, q: 1.8, rate: rate); knockC = Ring(hz: 1500, q: 1.2, rate: rate)
        whoosh = Ring(hz: 1900, q: 1.1, rate: rate)
        // noise smoothed to change only so many times a second, brought back up to full size
        func slow(_ hz: Double) -> (Float, Float) { let a = 2 * Double.pi * hz / rate; return (Float(a), Float((3 * (2 - a) / a).squareRoot())) }
        (swellRate, swellGain) = slow(4); (wanderRate, wanderGain) = slow(12)
        func decay(_ seconds: Double) -> Float { Float(exp(-1 / (rate * seconds))) }
        pinDecay = decay(0.00028); knockDecay = decay(0.03)
    }
    deinit { lock.deallocate() }

    /// The picture says: the print is at `time` seconds, going at `speed` times real speed (0 when
    /// stopped), as of `at` on the machine's clock, and this loud.
    func set(time: Double, speed: Double, at: Double, gain: Float) {
        os_unfair_lock_lock(lock)
        saidTime = time; saidAt = at; saidSpeed = speed; saidGain = gain
        os_unfair_lock_unlock(lock)
    }

    /// How hard the printer knocks as it finishes a step, from 0 to 1.
    static func knock(leaving s: PrintStep) -> Float {
        switch s.kind {
        case .print: return 0.8
        case .seek: return abs(s.x1 - s.x0) > 0.3 ? min(1, 0.45 + abs(s.x1 - s.x0) / 6) : 0
        case .home: return 0.3          // the hum just stops; the knocks come a moment later
        case .settle: return 0.6
        case .feed: return s.t1 - s.t0 > 0.3 ? 0.6 : 0
        default: return 0
        }
    }

    /// The knocks after homing: seconds after the hum stops, and how hard.
    static let settleKnocks: [(at: Double, hard: Float)] = [(0.16, 0.4), (0.235, 0.8), (0.435, 0.8)]

    /// And as it begins one. A line feed is a single soft knock.
    static func knock(entering s: PrintStep) -> Float {
        switch s.kind {
        case .print: return 0.7
        case .seek: return abs(s.x1 - s.x0) > 0.3 ? min(1, 0.45 + abs(s.x1 - s.x0) / 6) : 0
        case .home: return 0.9
        case .feed: return 0.5
        default: return 0
        }
    }

    /// Where the sound has got to in the print, for checking it against the picture.
    var position: Double { t }

    /// Goes straight to `time` in the print.
    func jump(to time: Double) { t = time; index = job.index(at: time) }

    @inline(__always) private func noise() -> Float {
        seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
        return Float(Int32(bitPattern: seed)) / 2147483648
    }

    /// Fills `out` with the next `count` samples. `at` is when they will be heard, on the
    /// machine's clock; with none, the sound runs on by itself at the last speed it was told.
    func render(_ out: UnsafeMutablePointer<Float>, _ count: Int, at: Double?) {
        if os_unfair_lock_trylock(lock) {
            heardTime = saidTime; heardAt = saidAt; heardSpeed = saidSpeed; heardGain = saidGain
            os_unfair_lock_unlock(lock)
        }
        var speed = heardSpeed
        var step = speed / rate                         // print seconds to a sample
        if let at {
            let ahead = at - heardAt
            if ahead > 0.3 { speed = 0; step = 0 }      // the picture has stopped drawing: fall quiet
            if speed > 0 {
                let off = heardTime + ahead * speed - t
                if abs(off) > 0.12 * speed {            // skipped, started again or fell behind: go there
                    t = heardTime + ahead * speed
                    index = job.index(at: t)
                } else {                                // a little out: catch up or hang back gently
                    step = (speed + max(-0.3 * speed, min(0.3 * speed, off * 4))) / rate
                }
            }
        }
        // run fast, the printer keeps its own notes: the pins and motors sound as they do at 1×
        // and only the rhythm quickens. The knocks would run together into a buzz, so they fade.
        let pitch = 1.0
        let knocks = Float(min(1, 1.5 / max(1, speed)))
        let pinStep = Double(PrintRoll.pinClock) * pitch / rate
        let n = job.stepCount, steps = job.steps
        for i in 0..<count {
            var singing: Float = 0, homing: Float = 0, running: Float = 0, dashing: Float = 0, shuffling: Float = 0
            if step > 0 {
                t += step
                while index < n, t >= steps[index].t1 {
                    knock = max(knock, knocks * PrinterVoice.knock(leaving: steps[index]))
                    index += 1
                    guard index < n else { break }
                    knock = max(knock, knocks * PrinterVoice.knock(entering: steps[index]))
                    switch steps[index].kind {
                    case .print: pinPhase = 1
                    case .settle: settled = 0
                    default: break
                    }
                }
                if index < n {
                    let s = steps[index]
                    let u = Float(max(0, min(1, (t - s.t0) / (s.t1 - s.t0))))
                    switch s.kind {
                    case .print:
                        singing = 1
                        pinPhase += pinStep
                        if pinPhase >= 1 {
                            pinPhase -= 1
                            let p = job.pins(band: Int(s.band), ink: s.ink, at: s.x0 + (s.x1 - s.x0) * u)
                            if p > 0 {
                                pinLevel = pow(p, 0.45) * (0.85 + 0.15 * noise())
                                pinClick = pinLevel
                            }
                        }
                    case .seek:
                        if abs(s.x1 - s.x0) > 0.3 { dashing = 1 }
                    case .home:
                        homing = 1
                    case .settle:
                        // as the real one does it: a light knock and two firm ones, then two
                        // bursts of shuffling with a breath between, and a last knock as it ends
                        let into = t - s.t0
                        if settled < 3, into >= PrinterVoice.settleKnocks[settled].at {
                            knock = max(knock, PrinterVoice.settleKnocks[settled].hard * knocks); settled += 1
                        }
                        if (into > 0.66 && into < 0.99) || (into > 1.08 && into < 1.3) { shuffling = 1 }
                    case .feed:
                        if s.t1 - s.t0 > 0.3 { running = 1 }
                    default: break
                    }
                }
            }
            // the pins: a burst of noise and a click for each column, through the head and the case
            let hit = 0.2 * pinLevel * noise() + pinClick
            pinClick = 0; pinLevel *= pinDecay
            // (quieter and duller than the real pins, which are accurate but hard on the ears: Wells's choice)
            let pins = 0.85 * (0.6 * hit + 2.1 * headA.run(hit) + 1.9 * headB.run(hit) + 2.2 * headC.run(hit) + 1.7 * headD.run(hit) + 0.55 * caseRing.run(hit))
            // the carriage motor: one steady note while the head crosses at print speed, with a
            // little of its octave over it. It is a machine, so it is never quite steady: the
            // note wavers a hair in pitch and in strength.
            note += (singing - note) * 0.003
            wobblePhase += 5.3 / rate; if wobblePhase >= 1 { wobblePhase -= 1 }
            flutterPhase += 23 / rate; if flutterPhase >= 1 { flutterPhase -= 1 }
            drift += (noise() - drift) * 0.0004
            let waver = sin(Float(wobblePhase * 2 * Double.pi)), flutter = sin(Float(flutterPhase * 2 * Double.pi))
            // Measured on the real one: the note wanders about half a percent, a few to twenty
            // times a second; its strength swings by a third, a few times a second; the octave is
            // 9 dB under it and the note an octave below 19 dB under; and the mechanism rushes
            // along with it, a band of noise around 2000 Hz some 10 dB under the note.
            swell += (noise() - swell) * swellRate
            wander += (noise() - wander) * wanderRate
            let step = 797 * pitch * Double(1 + 0.004 * wanderGain * wander + 0.001 * waver) / rate
            motorPhase += step; if motorPhase >= 1 { motorPhase -= 1 }
            underPhase += step / 2; if underPhase >= 1 { underPhase -= 1 }
            let turn = Float(motorPhase * 2 * Double.pi)
            // (the real one is fainter while the pins are firing than when the head crosses alone;
            // it came down with the pins when they were softened, or it whistles over them)
            busy += ((pinLevel > 0.02 ? 1 : 0) - busy) * 0.002
            let strength = max(0.25, 1 + 0.3 * swellGain * swell + 0.03 * flutter + 0.6 * drift)
            let motor = 0.026 * note * (1 - 0.6 * busy) * strength
                * (sin(turn) + 0.35 * sin(2 * turn) + 0.11 * sin(Float(underPhase * 2 * Double.pi)) + 0.85 * whoosh.run(noise()))
            // a knock: a soft burst of noise through low, dull rings
            rap += (knock - rap) * 0.006
            knock *= knockDecay
            let thump = rap * noise()
            let stop = 0.55 * knockA.run(thump) + 0.33 * knockB.run(thump) + 0.03 * knockC.run(thump)
            // the head run home: a steady hum at 233 Hz with the overtones a real one has, the
            // octave strongest, coming in and out smoothly
            home += (homing - home) * 0.0015
            tickPhase += 233 * pitch / rate
            if tickPhase >= 1 { tickPhase -= 1 }
            let hum = Float(tickPhase * 2 * Double.pi)
            let whir = 0.4 * sin(hum) + sin(2 * hum) + 0.08 * sin(3 * hum) + 0.22 * sin(4 * hum) + 0.11 * sin(5 * hum)
                + 0.22 * sin(6 * hum) + 0.08 * sin(7 * hum) + 0.12 * sin(8 * hum)
            let paper = 0.12 * home * whir
            // paper running through, and the faint, thin hiss of the head dashing
            rustle += (running - rustle) * 0.002
            hiss += (dashing - hiss) * 0.004
            // the ratchet: a small tick a couple of hundred times a second, no two quite alike
            ratchetPhase += ratchetStep / rate
            if ratchetPhase >= 1 {
                ratchetPhase -= 1
                ratchetStep = 230 * Double(1 + 0.22 * noise())
                tick = rustle * (0.55 + 0.45 * abs(noise()))
            }
            let ticking = 0.75 * tickA.run(tick) + 1.2 * tickB.run(tick)
            tick = 0
            shuffle += (shuffling - shuffle) * 0.004
            scuffPhase += scuffStep / rate
            if scuffPhase >= 1 {
                scuffPhase -= 1
                scuffStep = 400 * Double(1 + 0.5 * noise())
                scuff = shuffle * (0.3 + 0.7 * abs(noise()))
            }
            let scuffing = 1.45 * scuffA.run(scuff) + 1.75 * scuffB.run(scuff) + 0.25 * scuffC.run(scuff)
            scuff = 0
            let grit = noise()
            softer += (grit - softer) * 0.12
            let air = ticking + scuffing + 0.05 * hiss * (grit - softer)
            gain += (heardGain - gain) * 0.002
            out[i] = tanh((pins + motor + stop + paper + air) * 0.55 * gain)
        }
    }
}

/// Plays a print job's sound through the speaker while it is switched on.
final class PrinterSound {
    private let job: PrintRoll
    private var engine: AVAudioEngine?
    private var voice: PrinterVoice?
    private var watcher: NSObjectProtocol?
    /// Quieter for the scrolling preview, where the printer is only in the background.
    var volume: Float = 1
    private var last = (time: 0.0, speed: 0.0)

    init(job: PrintRoll) { self.job = job }
    deinit { stop() }

    /// Every sound that is playing, so that closing a preview can stop it at once, before the
    /// preview has finished fading from the window.
    @MainActor private static let playing = NSHashTable<PrinterSound>.weakObjects()
    @MainActor static func silence() { for s in playing.allObjects { s.stop() } }

    var isOn: Bool { engine?.isRunning ?? false }
    var position: Double? { voice?.position }

    static var now: Double { seconds(mach_absolute_time()) }
    static func seconds(_ ticks: UInt64) -> Double {
        Double(ticks) * Double(timebase.numer) / Double(timebase.denom) / 1e9
    }
    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t(); mach_timebase_info(&info); return info
    }()

    func start() {
        guard engine == nil else { return }
        #if os(iOS)
        // With whatever else is playing. It sounds even when the phone is set to silent: the sound
        // is the point of this preview, and its own speaker button turns it off.
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        let engine = AVAudioEngine()
        var rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        if rate < 8000 { rate = 44100 }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return }
        let voice = PrinterVoice(job: job, rate: rate)
        voice.set(time: last.time, speed: last.speed, at: PrinterSound.now, gain: volume)
        let node = AVAudioSourceNode(format: format) { _, stamp, frames, buffers in
            let list = UnsafeMutableAudioBufferListPointer(buffers)
            guard let data = list.first?.mData else { return noErr }
            let hostValid = stamp.pointee.mFlags.contains(.hostTimeValid)
            voice.render(data.assumingMemoryBound(to: Float.self), Int(frames),
                         at: hostValid ? PrinterSound.seconds(stamp.pointee.mHostTime) : PrinterSound.now)
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        #if os(iOS)
        engine.mainMixerNode.outputVolume = 0.35     // a phone's speaker is close and bright: well under the Mac's level
        #else
        engine.mainMixerNode.outputVolume = 0.8
        #endif
        do { try engine.start() } catch { return }
        self.engine = engine; self.voice = voice
        MainActor.assumeIsolated { PrinterSound.playing.add(self) }
        // headphones went in or out: the engine stops itself, so start it again
        watcher = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self, self.engine != nil else { return }
            self.stop(); self.start()
        }
    }

    func stop() {
        if let watcher { NotificationCenter.default.removeObserver(watcher) }
        watcher = nil
        guard let engine else { return }
        engine.stop()
        self.engine = nil; voice = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    /// Called as each frame of the picture is drawn: where the print is and how fast it is going.
    func set(time: Double, speed: Double) {
        last = (time, speed)
        voice?.set(time: time, speed: speed, at: PrinterSound.now, gain: volume)
    }

    /// The sound of `seconds` of the job at `speed`, without playing it: for checking it by eye.
    static func samples(of job: PrintRoll, from start: Double, seconds: Double, speed: Double, rate: Double = 44100) -> [Float] {
        let voice = PrinterVoice(job: job, rate: rate)
        voice.set(time: start, speed: speed, at: 0, gain: 1)
        var out = [Float](repeating: 0, count: Int(seconds * rate))
        out.withUnsafeMutableBufferPointer { buffer in
            // start where asked, then run free
            voice.render(buffer.baseAddress!, 0, at: nil)
            voice.jump(to: start)
            var done = 0
            while done < buffer.count {
                let n = min(512, buffer.count - done)
                voice.render(buffer.baseAddress! + done, n, at: nil)
                done += n
            }
        }
        return out
    }
}
