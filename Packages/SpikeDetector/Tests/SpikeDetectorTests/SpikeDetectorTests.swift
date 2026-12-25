import Testing
@testable import SpikeDetector

/// Plays a synthetic trace into a detector, one reading every `step` seconds, and records when it prompted.
private struct Trace {
    var detector = SpikeDetector()
    var time: Double = 0
    var prompts: [Double] = []

    mutating func send(_ bpm: Double, at time: Double, motion: MotionState = .stationary, active: Bool = false) {
        let sample = HeartRateSample(timestamp: time, bpm: bpm, isActive: active)
        if let prompt = detector.ingest(sample, motion: motion) {
            prompts.append(prompt.timestamp)
        }
    }

    mutating func run(_ seconds: Double, step: Double = 5, motion: MotionState = .stationary,
                      active: Bool = false, bpm: (Double) -> Double) {
        let start = time
        while time < start + seconds {
            send(bpm(time - start), at: time, motion: motion, active: active)
            time += step
        }
    }

    mutating func hold(_ bpm: Double, for seconds: Double, motion: MotionState = .stationary, active: Bool = false) {
        run(seconds, motion: motion, active: active) { _ in bpm }
    }
}

@Test func suddenRiseAtRestPromptsOnce() {
    var trace = Trace()
    trace.hold(65, for: 400)
    trace.hold(90, for: 300)
    #expect(trace.prompts == [460])
}

@Test func riseSpreadOverHalfAMinutePrompts() {
    var trace = Trace()
    trace.hold(65, for: 400)
    trace.run(30) { 66 + $0 }
    trace.hold(95, for: 90)
    #expect(trace.prompts.count == 1)
}

@Test func exerciseStaysQuiet() {
    var trace = Trace()
    trace.hold(65, for: 400)
    trace.hold(130, for: 600, motion: .moving, active: true)
    #expect(trace.prompts.isEmpty)
}

@Test func activeReadingsStayQuietEvenWhenStill() {
    var trace = Trace()
    trace.hold(65, for: 400)
    trace.hold(95, for: 60, active: true)
    #expect(trace.prompts.isEmpty)
}

@Test func unknownMotionNeverPrompts() {
    var trace = Trace()
    trace.hold(65, for: 400, motion: .unknown)
    trace.hold(95, for: 120, motion: .unknown)
    #expect(trace.prompts.isEmpty)
}

@Test func stairsThenStandingStillStaysQuiet() {
    var trace = Trace()
    trace.hold(65, for: 400)
    trace.hold(115, for: 90, motion: .moving, active: true)
    trace.run(600) { max(65, 115 - $0 / 8) } // slow recovery, still raised when the rest gate reopens
    #expect(trace.prompts.isEmpty)
}

@Test(arguments: [1.5, 5.0, 8.0])
func driftStaysQuiet(bpmPerMinute: Double) {
    var trace = Trace()
    trace.hold(65, for: 400)
    trace.run(45 / bpmPerMinute * 60) { 65 + $0 * bpmPerMinute / 60 }
    trace.hold(110, for: 300)
    #expect(trace.prompts.isEmpty)
}

@Test func noiseStaysQuiet() {
    var trace = Trace()
    let wobble: [Double] = [0, 6, -5, 3, -6, 7, -2, 5, -7, 1, 4]
    var index = 0
    trace.run(1800) { _ in
        index += 1
        return 68 + wobble[index % wobble.count]
    }
    #expect(trace.prompts.isEmpty)
}

@Test func oneSampleGlitchStaysQuiet() {
    var trace = Trace()
    trace.hold(65, for: 400)
    trace.hold(180, for: 5)
    trace.hold(65, for: 100)
    #expect(trace.prompts.isEmpty)
}

@Test func riseAcrossASensorGapStaysQuiet() {
    var trace = Trace()
    trace.hold(65, for: 400)
    trace.time += 120
    trace.hold(95, for: 300)
    #expect(trace.prompts.isEmpty)
}

@Test func detectsAgainOnceWarmedUpAfterAGap() {
    var trace = Trace()
    trace.hold(65, for: 400)
    trace.time += 120 // resumes at 520
    trace.hold(65, for: 300)
    trace.hold(90, for: 90)
    #expect(trace.prompts == [880])
}

@Test func riseDuringWarmUpStaysQuiet() {
    var trace = Trace()
    trace.hold(65, for: 100)
    trace.hold(95, for: 300)
    #expect(trace.prompts.isEmpty)
}

@Test func repeatsWithinCooldownStayQuietThenANewSpikePrompts() {
    var trace = Trace()
    trace.hold(65, for: 400)
    trace.hold(90, for: 90)  // prompts at 460
    trace.hold(65, for: 300)
    trace.hold(90, for: 90)  // 790, inside the 900 s cooldown
    trace.hold(65, for: 600)
    trace.hold(90, for: 90)  // 1480, cooldown over
    #expect(trace.prompts == [460, 1540])
}

@Test func spikeStartedInCooldownDoesNotPromptWhenCooldownEnds() {
    var trace = Trace()
    trace.hold(65, for: 400)
    trace.hold(90, for: 90)   // prompts at 460
    trace.hold(65, for: 860)
    trace.hold(90, for: 120)  // starts at 1350, cooldown ends at 1360
    #expect(trace.prompts == [460])
}

@Test func badReadingsAreIgnored() {
    var trace = Trace()
    trace.hold(65, for: 400)
    trace.send(90, at: 400)
    for bpm in [Double.nan, .infinity, -.infinity, 0, -70, 900] { trace.send(bpm, at: 403) }
    trace.send(65, at: .nan)
    trace.send(65, at: .infinity)
    trace.send(65, at: 200)   // out of order
    trace.send(65, at: 400)   // duplicate
    trace.send(65, at: 400.2) // too close
    for time in stride(from: 410.0, through: 470, by: 10) { trace.send(90, at: time) }
    #expect(trace.prompts == [460])
}

@Test func repeatedReadingCannotConfirmItself() {
    var trace = Trace()
    trace.hold(65, for: 400)
    for _ in 0..<20 { trace.send(95, at: 400) }
    #expect(trace.prompts.isEmpty)
}

@Test func memoryStaysBounded() {
    var trace = Trace()
    trace.run(20_000, step: 0.25) { _ in 65 }
    #expect(trace.detector.bufferedSampleCount <= 301)
}

@Test func resetStartsOver() {
    var trace = Trace()
    trace.hold(65, for: 400)
    trace.detector.reset()
    #expect(trace.detector.bufferedSampleCount == 0)
    trace.hold(95, for: 100)
    #expect(trace.prompts.isEmpty)
}

@Test func printingNeverShowsAReading() {
    var trace = Trace()
    trace.hold(137, for: 20)
    let sample = HeartRateSample(timestamp: 0, bpm: 137, isActive: false)
    for value in [sample as Any, [sample], Optional(sample) as Any, trace.detector] {
        var dumped = ""
        dump(value, to: &dumped)
        #expect(!"\(value) \(String(reflecting: value)) \(dumped)".contains("137"))
    }
    #expect(!((sample as Any) is any Encodable))
}

/// The commonest false prompt in recordings of ordinary days: a rise while still (a shift of posture,
/// a reach, a laugh) that fades within a minute.
@Test(arguments: [30.0, 45, 55], [20.0, 40])
func burstThatFadesWithinAMinuteStaysQuiet(seconds: Double, size: Double) {
    var trace = Trace()
    trace.hold(65, for: 400)
    trace.hold(65 + size, for: seconds)
    trace.hold(65, for: 300)
    #expect(trace.prompts.isEmpty)
}

// The traces below are synthetic. Seeded, so identical on every platform.
private struct Seeded {
    var state: UInt64
    mutating func uniform(_ low: Double, _ high: Double) -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return low + (high - low) * Double((z ^ (z >> 31)) % 1_000_000) / 1_000_000
    }
}

/// 400 s of rest, then `extra` bpm added over the resting rate, read every 4-6 s with jitter.
private func synthetic(seed: Int, extra: (_ since: Double, _ random: Seeded) -> Double) -> [Double] {
    var random = Seeded(state: UInt64(seed))
    let rest = random.uniform(58, 85)
    let shape = random
    var trace = Trace()
    var time = 0.0
    while time < 700 {
        let since = time - 400
        let bpm = rest + (since < 0 ? 0 : extra(since, shape)) + random.uniform(-2, 2)
        trace.send(bpm.rounded(), at: time)
        time += random.uniform(4, 6)
    }
    return trace.prompts
}

@Test func syntheticSuddenRisesAtRestPrompt() {
    for seed in 0..<200 {
        let prompts = synthetic(seed: seed) { since, shape in
            var shape = shape
            let size = shape.uniform(22, 32), rise = shape.uniform(10, 45)
            return size * min(1, since / rise)
        }
        #expect(prompts.count == 1 && prompts.allSatisfy { $0 > 400 && $0 < 580 }, "seed \(seed): \(prompts)")
    }
}

@Test func syntheticStandingUpStaysQuiet() {
    for seed in 0..<200 {
        // Peaks after 8-15 s and has settled 25-30 s after standing.
        let prompts = synthetic(seed: seed) { since, shape in
            var shape = shape
            let peak = shape.uniform(18, 30), settled = shape.uniform(5, 10)
            let top = shape.uniform(8, 15), down = shape.uniform(25, 30)
            if since < top { return peak * since / top }
            return max(settled, peak - (peak - settled) * (since - top) / (down - top))
        }
        #expect(prompts.isEmpty, "seed \(seed)")
    }
}

@Test func syntheticShortArtefactStaysQuiet() {
    for seed in 0..<200 {
        let prompts = synthetic(seed: seed) { since, shape in
            var shape = shape
            return since < shape.uniform(5, 20) ? shape.uniform(20, 40) : 0
        }
        #expect(prompts.isEmpty, "seed \(seed)")
    }
}

/// The rules again, slowly: each answer is worked out afresh from every reading accepted since the last gap.
private struct SlowDetector {
    var log: [(time: Double, bpm: Double, atRest: Bool)] = []
    var lastPrompt: Double?

    private func raised(_ i: Int) -> Bool {
        let now = log[i].time
        let earlier = log[...i].filter { (30...300).contains(now - $0.time) }.map(\.bpm).sorted()
        guard now - log[0].time >= 180, !earlier.isEmpty else { return false }
        return log[i].bpm >= (earlier[(earlier.count - 1) / 2] + earlier[earlier.count / 2]) / 2 + 15
    }

    private func settled(_ i: Int) -> Bool {
        let since = log[...i].lastIndex { !$0.atRest }.map { $0 + 1 } ?? 0
        return since <= i && log[i].time - log[since].time >= 180
    }

    mutating func ingest(time: Double, bpm: Double, atRest: Bool) -> Bool {
        guard time.isFinite, bpm >= 30, bpm <= 230 else { return false }
        if let last = log.last?.time {
            if time - last < 1 { return false }
            if time - last > 60 { log = [] }
        }
        log.append((time, bpm, atRest))
        let i = log.count - 1
        guard raised(i) else { return false }
        var first = i
        while first > 0 && raised(first - 1) { first -= 1 }
        let start = log[first].time
        let low = log.filter { time - $0.time <= 90 }.map(\.bpm).min()!
        guard settled(first), log[first...].allSatisfy(\.atRest),
              lastPrompt.map({ start - $0 >= 900 }) ?? true, // cooled down when the stretch began
              lastPrompt.map({ $0 < start }) ?? true,        // one prompt a stretch
              time - start >= 60, bpm - low >= 15
        else { return false }
        lastPrompt = time
        return true
    }
}

@Test func messyReadingsMatchASlowSecondVersion() {
    var total = 0
    for seed in 0..<20 {
        var random = Seeded(state: UInt64(seed))
        var detector = SpikeDetector()
        var slow = SlowDetector()
        var time = 0.0, level = 65.0, slope = 0.0, moving = false
        for step in 0..<700 {
            if random.uniform(0, 1) < 0.03 { level = random.uniform(55, 115) }
            // Slow climbs too: the baseline lags them, so only the recent rise rules them out.
            if random.uniform(0, 1) < 0.02 { slope = random.uniform(0, 1) < 0.5 ? 0 : random.uniform(0.3, 2) }
            level = level > 150 ? 65 : level + slope
            if random.uniform(0, 1) < 0.01 { moving.toggle() }
            if moving && random.uniform(0, 1) < 0.1 { moving = false }
            time += random.uniform(0, 1) < 0.01 ? random.uniform(55, 90) : random.uniform(0.5, 9)
            var at = time, bpm = (level + random.uniform(-3, 3)).rounded()
            let odd = random.uniform(0, 1)
            if odd < 0.03 { at = time - random.uniform(0, 200) }            // late or repeated
            else if odd < 0.04 { at = [Double.nan, .infinity, -.infinity][step % 3] }
            else if odd < 0.07 { bpm = [Double.nan, .infinity, 0, -5, 29, 231, 1e9][step % 7] }
            let active = moving && step % 2 == 0, motion: MotionState = moving ? (step % 3 == 0 ? .unknown : .moving) : .stationary
            let prompted = detector.ingest(HeartRateSample(timestamp: at, bpm: bpm, isActive: active), motion: motion) != nil
            let expected = slow.ingest(time: at, bpm: bpm, atRest: motion == .stationary && !active)
            #expect(prompted == expected, "seed \(seed) step \(step)")
            if expected { total += 1 }
            if prompted != expected { return }
        }
    }
    #expect(total > 10, "\(total) prompts, too few to mean anything")
}
