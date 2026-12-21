import AppKit
import Foundation

/// Simulated bird calls, synthesised on the fly (no audio files to ship).
/// Each call is a list of notes: a pitch glide with a few harmonics, optional
/// vibrato, and optional rasp (noise-modulated amplitude) for the harsh birds.
enum BirdCall {
    struct Note {
        var f0: Double, f1: Double
        var dur: Double
        var gap: Double = 0.04
        var harm: [Double] = [1]
        var vib: (rate: Double, depth: Double) = (0, 0)
        var rasp: Double = 0          // 0 = clean tone, 1 = very harsh
        var amp: Double = 1
        var peak: Double = 0.5        // where in the note a glide bends back (f0→f1→f0-ish when < 1)
    }

    private static let rate = 44_100.0
    private static var cache: [String: NSSound] = [:]
    private static var playing: NSSound?

    /// Play the call for a bird id from `birdRoster`.
    /// Sound level picked in the 🐦 menu, saved between launches.
    enum Level: String, CaseIterable {
        case off = "Off", whisper = "Whisper", soft = "Soft", normal = "Normal"
        var gain: Float { [.off: 0, .whisper: 0.08, .soft: 0.18, .normal: 0.4][self]! }
    }
    private static let defaults = UserDefaults(suiteName: "com.agentbirds") ?? .standard
    static var level: Level {
        get { Level(rawValue: defaults.string(forKey: "soundLevel") ?? "") ?? .soft }
        set { defaults.set(newValue.rawValue, forKey: "soundLevel") }
    }

    /// `volume` is relative (1 = a pet that needs you); the menu level scales it.
    @MainActor static func play(_ birdId: String, volume: Float = 1) {
        let gain = volume * level.gain
        guard gain > 0 else { return }
        let sound: NSSound
        if let s = cache[birdId] { sound = s } else {
            guard let s = NSSound(data: wav(render(notes(for: birdId)))) else { return }
            cache[birdId] = s
            sound = s
        }
        sound.stop()
        sound.volume = gain
        sound.play()
        playing = sound
    }

    // MARK: - Calls

    static func notes(for id: String) -> [Note] {
        func seq(_ n: Int, _ make: (Int) -> Note) -> [Note] { (0..<n).map(make) }
        switch id {
        case "laughing-kookaburra":   // kook-kook… then the rising cackle, falling away
            return seq(5) { i in Note(f0: 520, f1: 760, dur: 0.07, gap: 0.09 - Double(i) * 0.01,
                                      harm: [1, 0.7, 0.5, 0.3], rasp: 0.55, amp: 0.6) }
                + seq(12) { i in Note(f0: 1000 + Double(i) * 25, f1: 1500 + Double(i) * 20, dur: 0.075, gap: 0.03,
                                      harm: [1, 0.6, 0.4, 0.25], rasp: 0.5, amp: 0.8 + Double(i) * 0.02, peak: 0.45) }
                + seq(6) { i in Note(f0: 1100 - Double(i) * 70, f1: 800 - Double(i) * 50, dur: 0.08, gap: 0.05,
                                     harm: [1, 0.6, 0.4], rasp: 0.5, amp: 0.8 - Double(i) * 0.1) }
        case "australian-magpie":     // liquid warbling carol
            return [Note(f0: 1150, f1: 1650, dur: 0.18, harm: [1, 0.25, 0.1], vib: (28, 40)),
                    Note(f0: 1650, f1: 900, dur: 0.14, harm: [1, 0.25, 0.1]),
                    Note(f0: 1000, f1: 1050, dur: 0.22, harm: [1, 0.3, 0.1], vib: (32, 70)),
                    Note(f0: 1850, f1: 1300, dur: 0.15, harm: [1, 0.2]),
                    Note(f0: 700, f1: 1150, dur: 0.24, harm: [1, 0.3, 0.1], vib: (25, 50))]
        case "sulphur-crested-cockatoo":  // ear-splitting screech
            return [Note(f0: 1300, f1: 1900, dur: 0.65, gap: 0.12, harm: [1, 0.9, 0.8, 0.7, 0.6, 0.5], rasp: 0.95, peak: 0.3),
                    Note(f0: 1500, f1: 1800, dur: 0.3, harm: [1, 0.9, 0.8, 0.7, 0.6], rasp: 0.95, amp: 0.8, peak: 0.4)]
        case "galah":                 // shrill "chet chet"
            return seq(3) { _ in Note(f0: 2200, f1: 2700, dur: 0.1, gap: 0.09, harm: [1, 0.6, 0.4], rasp: 0.55, peak: 0.6) }
        case "rainbow-lorikeet":      // rapid screechy chatter
            return seq(14) { i in Note(f0: 3000 + Double((i * 7) % 5) * 250, f1: 3600 + Double((i * 3) % 4) * 200,
                                       dur: 0.045, gap: 0.02, harm: [1, 0.5, 0.3], rasp: 0.65, amp: 0.8) }
        case "superb-lyrebird":       // the mimic: a whistle, camera clicks, a laser, a magpie, a kookaburra
            return [Note(f0: 2000, f1: 2600, dur: 0.16, harm: [1, 0.1])]
                + seq(3) { _ in Note(f0: 4000, f1: 4000, dur: 0.012, gap: 0.06, harm: [1], rasp: 1, amp: 0.7) }
                + [Note(f0: 3200, f1: 700, dur: 0.22, gap: 0.08, harm: [1, 0.3], peak: 1),
                   Note(f0: 1150, f1: 1600, dur: 0.16, harm: [1, 0.25], vib: (30, 50))]
                + seq(4) { _ in Note(f0: 1100, f1: 1500, dur: 0.07, gap: 0.03, harm: [1, 0.6, 0.4], rasp: 0.5, peak: 0.45) }
        case "willie-wagtail":        // "sweet-pretty-creature"
            return [Note(f0: 3000, f1: 3400, dur: 0.1, harm: [1, 0.15]),
                    Note(f0: 2600, f1: 3200, dur: 0.08, harm: [1, 0.15]),
                    Note(f0: 3200, f1: 2700, dur: 0.08, harm: [1, 0.15]),
                    Note(f0: 2800, f1: 3600, dur: 0.15, harm: [1, 0.15], peak: 0.7)]
        case "superb-fairy-wren":     // high, fast descending reel
            return seq(22) { i in Note(f0: 5400 - Double(i) * 50 + (i % 2 == 0 ? 250 : 0), f1: 5000 - Double(i) * 50,
                                       dur: 0.03, gap: 0.012, harm: [1, 0.2], amp: 0.6) }
        case "tawny-frogmouth":       // low "oom-oom-oom"
            return seq(6) { _ in Note(f0: 290, f1: 260, dur: 0.17, gap: 0.2, harm: [1, 0.45, 0.15], amp: 0.9) }
        case "australian-white-ibis": // hoarse grunting croak
            return [Note(f0: 230, f1: 180, dur: 0.28, gap: 0.12, harm: [1, 0.9, 0.8, 0.7, 0.6, 0.5, 0.4], rasp: 0.9),
                    Note(f0: 210, f1: 170, dur: 0.22, harm: [1, 0.9, 0.8, 0.7, 0.6, 0.5], rasp: 0.9, amp: 0.8)]
        case "black-swan":            // soft bugling whoop
            return [Note(f0: 560, f1: 820, dur: 0.32, gap: 0.08, harm: [1, 0.7, 0.5, 0.35, 0.2], rasp: 0.15, peak: 0.8),
                    Note(f0: 720, f1: 640, dur: 0.26, harm: [1, 0.7, 0.5, 0.3], rasp: 0.15)]
        case "crimson-rosella":       // bell-like piping whistles
            return [Note(f0: 2200, f1: 3000, dur: 0.13, harm: [1, 0.08], vib: (18, 30)),
                    Note(f0: 3000, f1: 2400, dur: 0.13, harm: [1, 0.08]),
                    Note(f0: 2600, f1: 3300, dur: 0.17, harm: [1, 0.08], vib: (18, 30))]
        case "noisy-miner":           // persistent "pwee pwee pwee"
            return seq(5) { _ in Note(f0: 2500, f1: 3200, dur: 0.07, gap: 0.06, harm: [1, 0.3], rasp: 0.3) }
        case "masked-lapwing":        // strident "kekekekek"
            return seq(8) { _ in Note(f0: 2700, f1: 2450, dur: 0.06, gap: 0.03, harm: [1, 0.7, 0.5], rasp: 0.4) }
        case "crested-pigeon":        // soft "whoo"
            return seq(2) { _ in Note(f0: 520, f1: 450, dur: 0.35, gap: 0.15, harm: [1, 0.3], amp: 0.9, peak: 0.3) }
        case "pied-butcherbird":      // pure fluted phrase
            return [Note(f0: 900, f1: 900, dur: 0.25, harm: [1, 0.08], vib: (5, 6)),
                    Note(f0: 1200, f1: 1200, dur: 0.22, harm: [1, 0.08], vib: (5, 6)),
                    Note(f0: 1050, f1: 1000, dur: 0.2, harm: [1, 0.08]),
                    Note(f0: 1500, f1: 1350, dur: 0.32, harm: [1, 0.08], vib: (5, 8))]
        case "sacred-kingfisher":     // "ki-ki-ki-ki"
            return seq(6) { _ in Note(f0: 3600, f1: 3500, dur: 0.05, gap: 0.07, harm: [1, 0.3]) }
        case "eastern-rosella":       // higher, quicker piping
            return [Note(f0: 2600, f1: 3400, dur: 0.1, harm: [1, 0.08]),
                    Note(f0: 3400, f1: 2800, dur: 0.1, harm: [1, 0.08]),
                    Note(f0: 2900, f1: 3600, dur: 0.14, harm: [1, 0.08])]
        default:
            return [Note(f0: 2000, f1: 2600, dur: 0.15, harm: [1, 0.2])]
        }
    }

    // MARK: - Synthesis

    /// Everything is rendered "distant and soft" so a call never startles you:
    /// high notes are pulled down, overtones and rasp are tamed, attacks are slow,
    /// a low-pass filter takes the edge off, and long calls fade out by 1.2 s.
    static let maxLength = 1.2

    static func soften(_ f: Double) -> Double { f <= 1500 ? f : 1500 * pow(f / 1500, 0.45) }

    static func render(_ notes: [Note]) -> [Float] {
        var out: [Float] = []
        var rng = SystemRandomNumberGenerator()
        for n in notes {
            let count = Int(n.dur * rate)
            var phase = 0.0
            var noise = 0.0
            for i in 0..<count {
                let x = Double(i) / Double(count)
                // Glide f0 -> f1, bending back after `peak` when peak < 1.
                let g = n.peak >= 1 ? x : (x < n.peak ? x / n.peak : 1 - 0.5 * (x - n.peak) / (1 - n.peak))
                var f = soften(n.f0 + (n.f1 - n.f0) * g)
                if n.vib.depth > 0 { f += n.vib.depth * sin(2 * .pi * n.vib.rate * Double(i) / rate) }
                phase += 2 * .pi * f / rate
                var s = 0.0
                for (k, a) in n.harm.enumerated() { s += a * pow(0.3, Double(k)) * sin(Double(k + 1) * phase) }
                let rasp = n.rasp * 0.3
                if rasp > 0 {
                    // Low-passed noise as amplitude modulation = a raspy, harsh voice.
                    noise += 0.35 * (Double.random(in: -1...1, using: &rng) - noise)
                    s *= 1 - rasp + rasp * (0.4 + 2.2 * abs(noise))
                }
                let attack = min(1, x * n.dur / 0.025), release = min(1, (1 - x) * n.dur / 0.05)
                out.append(Float(s * n.amp * attack * release))
            }
            out += [Float](repeating: 0, count: Int(n.gap * rate))
        }
        // Cap the length with a gentle fade.
        let cap = Int(maxLength * rate), fade = Int(0.25 * rate)
        if out.count > cap {
            out = Array(out.prefix(cap))
            for i in 0..<fade { out[cap - fade + i] *= Float(1 - Double(i) / Double(fade)) }
        }
        // Two-pole low-pass around 2.2 kHz.
        let a = Float(1 - exp(-2 * Double.pi * 2200 / rate))
        var y1: Float = 0, y2: Float = 0
        for i in out.indices { y1 += a * (out[i] - y1); y2 += a * (y1 - y2); out[i] = y2 }
        let peak = out.map(abs).max() ?? 1
        return peak > 0 ? out.map { $0 / peak * 0.8 } : out
    }

    /// 16-bit mono WAV.
    static func wav(_ samples: [Float]) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + bytes)
        d.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(1)
        u32(UInt32(rate)); u32(UInt32(rate) * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(bytes)
        for s in samples { u16(UInt16(bitPattern: Int16(max(-1, min(1, s)) * 32767))) }
        return d
    }
}
