// The recap's tune: which notes, when, and their samples. No imports, so it can be checked anywhere.

struct RecapNote: Equatable, Sendable {
    /// Seconds into the film.
    var at, length: Double
    var hz, gain: Double
}

extension RecapScript {
    static let sampleRate = 44_100
    /// C major pentatonic from G3, so no two notes can clash.
    private static let scale = [196.0, 220, 261.63, 293.66, 329.63, 392, 440, 523.25, 587.33, 659.25, 783.99, 880]

    /// When the chord that ends the tune starts, with the end card.
    func resolveTime(reduceMotion rm: Bool = false) -> Double {
        quiet != nil ? 0.2 : pull + (rm ? 0 : 0.3)
    }

    /// A soft note as each mark lands, higher the later in the day, and a chord for an approach.
    /// A week is silent.
    func notes(reduceMotion rm: Bool = false) -> [RecapNote] {
        if week != nil { return [] }
        var notes: [RecapNote] = []
        for beat in beats {
            let at = rm ? beat.start : beat.land
            // Ten steps over the day; the chord uses the two above the last.
            let step = min(9, Int(beat.hour * 10 / 24))
            func note(_ hz: Double, _ gain: Double, _ length: Double) {
                notes.append(RecapNote(at: at, length: length, hz: hz, gain: gain))
            }
            if beat.approached {
                note(Self.scale[step] / 2, 0.20, 2.4)
                note(Self.scale[step], 0.17, 2.4)
                note(Self.scale[step + 2], 0.14, 2.4)
            } else {
                note(Self.scale[step], 0.34, 1.6)
            }
        }
        // Home, the same every day: C, G and the E above.
        let at = resolveTime(reduceMotion: rm)
        for (hz, gain) in [(130.81, 0.18), (196.0, 0.15), (329.63, 0.13)] {
            notes.append(RecapNote(at: at, length: total - at, hz: hz, gain: gain))
        }
        return notes
    }

    /// Mono 16-bit samples, as long as the video to the frame. Empty for a week.
    func soundtrack(reduceMotion rm: Bool = false) -> [Int16] {
        let notes = notes(reduceMotion: rm)
        if notes.isEmpty { return [] }
        let rate = Double(Self.sampleRate)
        var mix = [Double](repeating: 0, count: Int((total * 30).rounded()) * (Self.sampleRate / 30))
        for note in notes {
            let first = Int(note.at * rate)
            let count = min(Int(note.length * rate), mix.count - first)
            if count <= 1 { continue }
            // A sine from the recurrence y[n] = 2 cos(w) y[n-1] - y[n-2]; w is small, so the series are exact.
            let w = 2 * Double.pi * note.hz / rate, w2 = w * w
            let turn = 2 * (1 - w2 / 2 * (1 - w2 / 12 * (1 - w2 / 30)))
            var last = -w * (1 - w2 / 6 * (1 - w2 / 20 * (1 - w2 / 42))), now = 0.0
            // Fades to a fifth of itself over about half its length.
            let fade = 1 - 3 / (note.length * rate)
            var level = note.gain
            for k in 0..<count {
                // Eased in over 40 ms and out over the last 300 ms, from and to silence.
                let attack = Self.ramp(Double(k), 0.04 * rate)
                let release = Self.ramp(Double(count - 1 - k), 0.3 * rate)
                let envelope = attack * attack * (3 - 2 * attack) * release * release * (3 - 2 * release)
                // A little third harmonic for warmth.
                let wave = now + 0.12 * now * (3 - 4 * now * now)
                mix[first + k] += wave * envelope * level
                level *= fade
                (last, now) = (now, turn * now - last)
            }
        }
        // A busy hour stacks notes: turn the whole tune down instead of clipping.
        let peak = mix.reduce(0) { max($0, abs($1)) }
        let gain = 32767 * min(1, 0.6 / max(peak, 0.001))
        return mix.map { Int16(($0 * gain).rounded()) }
    }

    /// The samples as a WAV file, for the player.
    static func wav(_ samples: [Int16]) -> [UInt8] {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(44 + samples.count * 2)
        func text(_ s: String) { bytes += Array(s.utf8) }
        func number(_ value: Int, _ size: Int) {
            for i in 0..<size { bytes.append(UInt8(truncatingIfNeeded: value >> (8 * i))) }
        }
        text("RIFF"); number(36 + samples.count * 2, 4); text("WAVE")
        // PCM, one channel, two bytes a sample.
        text("fmt "); number(16, 4); number(1, 2); number(1, 2)
        number(sampleRate, 4); number(sampleRate * 2, 4); number(2, 2); number(16, 2)
        text("data"); number(samples.count * 2, 4)
        for sample in samples { number(Int(sample), 2) }
        return bytes
    }
}
