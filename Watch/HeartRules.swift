#if HEART_CATCH
import SpikeDetector

/// One user-started session: when to ask, how long the question stays, and when it ends.
struct HeartRules {
    static let promptLifetime = 120.0
    static let sessionLimit = 90.0 * 60

    let startedAt: Double
    private var detector = SpikeDetector()
    /// When the unanswered spike happened.
    private(set) var promptAt: Double?

    init(startedAt: Double) {
        self.startedAt = startedAt
    }

    /// True when a new question should be put to the user.
    mutating func ingest(bpm: Double, at: Double, motion: MotionState, now: Double) -> Bool {
        guard !isOver(now: now),
              let prompt = detector.ingest(HeartRateSample(timestamp: at, bpm: bpm, isActive: motion == .moving),
                                           motion: motion),
              now - prompt.timestamp < Self.promptLifetime else { return false }
        promptAt = prompt.timestamp
        return true
    }

    /// The user said yes: the spike time, or nil if the question has expired.
    mutating func confirm(now: Double) -> Double? {
        expire(now: now)
        defer { promptAt = nil }
        return promptAt
    }

    mutating func dismiss() {
        promptAt = nil
    }

    mutating func expire(now: Double) {
        if let at = promptAt, now - at >= Self.promptLifetime { promptAt = nil }
    }

    func isOver(now: Double) -> Bool {
        now - startedAt >= Self.sessionLimit
    }

    #if DEBUG || WATCH_CHECKS
    /// Five minutes at rest with a jump just over a minute ago, which prompts once. For UI tests.
    static func testSeries(until now: Double) -> [(bpm: Double, at: Double)] {
        stride(from: now - 300, through: now, by: 5).map { (bpm: $0 < now - 65 ? 65 : 95, at: $0) }
    }
    #endif
}
#endif
