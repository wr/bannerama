// The sound of an ImageWriter II, made here and not recorded, to the notes measured from a real
// one printing graphics at 144 dots to the inch:
//   - the pins fire on a fixed clock of about 1435 columns a second, a click for each column
//     that has a dot, louder with more pins: solid ink is a hard buzz at 1435 Hz, and gaps in
//     the picture break it up and lower its pitch;
//   - the carriage motor holds one loud, steady note, 796 Hz, for as long as the head crosses
//     at print speed, and makes only a rush of noise when it dashes over blank paper;
//   - when the head runs home or makes a long dash it hums, a clean, steady 234 Hz with strong
//     overtones and almost nothing above 2500 Hz, and no noise with it;
//   - the paper feeding makes no sound of its own that can be heard over the head and the pins.
// Around them: the thump when the head stops, and the clunk of the ribbon bringing up another ink.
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
    private var headA: Ring, headB: Ring, headC: Ring, caseRing: Ring
    private let pinDecay: Float
    // the carriage
    private var motorPhase = 0.0
    private var note: Float = 0             // how much of the motor's steady note is sounding
    private var home: Float = 0             // how much of the hum of a long run is sounding
    private var thud: Float = 0, thudPhase = 0.0
    private let thudDecay: Float
    // the ribbon
    private var clunk: Float = 0, clunkPhase = 0.0
    private let clunkDecay: Float
    // the paper
    private var tickPhase = 0.0

    init(job: PrintRoll, rate: Double) {
        self.job = job; self.rate = rate
        lock.initialize(to: os_unfair_lock())
        headA = Ring(hz: 1350, q: 5, rate: rate); headB = Ring(hz: 2750, q: 7, rate: rate)
        headC = Ring(hz: 4400, q: 6, rate: rate); caseRing = Ring(hz: 390, q: 3, rate: rate)
        func decay(_ seconds: Double) -> Float { Float(exp(-1 / (rate * seconds))) }
        pinDecay = decay(0.00028); thudDecay = decay(0.03); clunkDecay = decay(0.018)
    }
    deinit { lock.deallocate() }

    /// The picture says: the print is at `time` seconds, going at `speed` times real speed (0 when
    /// stopped), as of `at` on the machine's clock, and this loud.
    func set(time: Double, speed: Double, at: Double, gain: Float) {
        os_unfair_lock_lock(lock)
        saidTime = time; saidAt = at; saidSpeed = speed; saidGain = gain
        os_unfair_lock_unlock(lock)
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
        // a printer run fast rises in pitch a little, not by the whole speed, so it still buzzes
        let pitch = speed > 0 ? pow(speed, 0.2) : 1
        let pinStep = Double(PrintRoll.pinClock) * pitch / rate
        let n = job.stepCount, steps = job.steps
        for i in 0..<count {
            var singing: Float = 0, homing: Float = 0
            if step > 0 {
                t += step
                while index < n, t >= steps[index].t1 {
                    // the head stops hard after a long run back
                    if steps[index].kind == .seek, abs(steps[index].x1 - steps[index].x0) > 1.5 { thud = 1; thudPhase = 0 }
                    index += 1
                    guard index < n else { break }
                    switch steps[index].kind {
                    case .ribbon: clunk = 1; clunkPhase = 0
                    case .print: pinPhase = 1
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
                                pinLevel = (0.3 + 0.7 * p) * (0.85 + 0.15 * noise())
                                pinClick = pinLevel
                            }
                        }
                    case .seek:
                        if abs(s.x1 - s.x0) > 1.5 { homing = 1 }
                    default: break
                    }
                }
            }
            // the pins: a burst of noise and a click for each column, through the head and the case
            let hit = 0.2 * pinLevel * noise() + pinClick
            pinClick = 0; pinLevel *= pinDecay
            let pins = 0.45 * hit + 2.3 * headA.run(hit) + 2.9 * headB.run(hit) + 1.7 * headC.run(hit) + 1.0 * caseRing.run(hit)
            // the carriage motor: one steady note while the head crosses at print speed, with its
            // octave over it, and a rush of noise with no note when the head dashes or turns
            note += (singing - note) * 0.003
            motorPhase += 796 * pitch / rate
            if motorPhase >= 1 { motorPhase -= 1 }
            let turn = Float(motorPhase * 2 * Double.pi)
            let whine = sin(turn) + 0.45 * sin(2 * turn) + 0.15 * sin(3 * turn)
            let motor = 0.14 * note * whine
            thudPhase += 140 / rate
            let stop = thud * sin(Float(thudPhase * 2 * Double.pi)) * 0.3
            thud *= thudDecay
            // the ribbon coming up
            clunkPhase += 430 / rate
            let shift = clunk * (0.3 * sin(Float(clunkPhase * 2 * Double.pi)) + 0.25 * clunk * clunk * noise())
            clunk *= clunkDecay
            // a long run of the head, as when it goes home: a steady hum at 234 Hz with the
            // overtones a real one has, coming in and out smoothly
            home += (homing - home) * 0.0015
            tickPhase += 234 * pitch / rate
            if tickPhase >= 1 { tickPhase -= 1 }
            let hum = Float(tickPhase * 2 * Double.pi)
            let whir = sin(hum) + 0.5 * sin(2 * hum) + 0.55 * sin(3 * hum) + 0.15 * sin(4 * hum) + 0.14 * sin(5 * hum) + 0.25 * sin(6 * hum)
            let paper = 0.065 * home * whir
            gain += (heardGain - gain) * 0.002
            out[i] = tanh((pins + motor + stop + shift + paper) * 0.55 * gain)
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
