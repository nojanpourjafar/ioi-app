// No imports, not even Foundation: times are seconds since 1970 held in a `Double`.

/// One heart-rate reading. Not `Codable`, and printing it does not show the reading.
public struct HeartRateSample: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let timestamp: Double
    public let bpm: Double
    public let isActive: Bool

    public init(timestamp: Double, bpm: Double, isActive: Bool) {
        self.timestamp = timestamp
        self.bpm = bpm
        self.isActive = isActive
    }

    public var description: String { "HeartRateSample(redacted)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}

public enum MotionState: Sendable {
    case stationary, moving, unknown
}

public struct SpikePrompt: Sendable, Equatable {
    public let timestamp: Double
}

/// Decides when a sudden heart-rate rise at rest is worth asking the user about.
public struct SpikeDetector: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// Times are in seconds. Checked against public recordings, not yet against an Apple Watch wrist.
    public struct Configuration: Sendable {
        /// The baseline is the median from `baselineWindow` ago up to `baselineExclusion` ago.
        public var baselineWindow: Double = 300
        public var baselineExclusion: Double = 30
        public var warmUp: Double = 180
        /// bpm above the baseline, which must also have been gained within `riseWindow`.
        public var riseThreshold: Double = 15
        public var riseWindow: Double = 90
        /// How long the reading must stay raised before prompting. In public recordings of ordinary
        /// days most still-moment rises fade within a minute, so a shorter wait mostly asks about nothing.
        public var confirmationDelay: Double = 60
        public var stationaryRequired: Double = 180
        public var cooldown: Double = 900
        /// A longer silence than this starts warm-up again.
        public var maximumGap: Double = 60
        /// Closer readings are ignored, which also bounds memory.
        public var minimumSampleInterval: Double = 1
        public var plausibleBPM: ClosedRange<Double> = 30...230

        public init() {}
    }

    private let configuration: Configuration
    private var history: [HeartRateSample] = []
    private var startedAt: Double?
    private var stationarySince: Double?
    /// The current stretch of raised readings. Only one that began at rest may prompt.
    private var raised: (since: Double, mayPrompt: Bool)?
    private var lastPrompt: Double?

    public init(configuration: Configuration = Configuration()) {
        self.configuration = configuration
    }

    /// Feed readings in time order; late, repeated and implausible ones are ignored.
    public mutating func ingest(_ sample: HeartRateSample, motion: MotionState) -> SpikePrompt? {
        let now = sample.timestamp
        // `contains` is also false for a NaN or infinite reading.
        guard now.isFinite, configuration.plausibleBPM.contains(sample.bpm) else { return nil }

        if let last = history.last?.timestamp {
            guard now - last >= configuration.minimumSampleInterval else { return nil }
            if now - last > configuration.maximumGap {
                history = []
                startedAt = nil
                stationarySince = nil
                raised = nil
            }
        }

        let start = startedAt ?? now
        startedAt = start
        history.append(sample)
        let keep = max(configuration.baselineWindow, configuration.riseWindow)
        history.removeFirst(history.prefix { now - $0.timestamp > keep }.count)

        let atRest = motion == .stationary && !sample.isActive
        stationarySince = atRest ? stationarySince ?? now : nil

        guard now - start >= configuration.warmUp,
              let baseline = baseline(at: now),
              sample.bpm >= baseline + configuration.riseThreshold
        else {
            raised = nil
            return nil
        }

        let settled = stationarySince.map { now - $0 >= configuration.stationaryRequired } ?? false
        let cooledDown = lastPrompt.map { now - $0 >= configuration.cooldown } ?? true
        var run = raised ?? (since: now, mayPrompt: settled && cooledDown)
        run.mayPrompt = run.mayPrompt && atRest
        raised = run

        let recentLow = history
            .filter { now - $0.timestamp <= configuration.riseWindow }
            .map(\.bpm).min() ?? sample.bpm
        guard run.mayPrompt,
              now - run.since >= configuration.confirmationDelay,
              sample.bpm - recentLow >= configuration.riseThreshold
        else { return nil }

        raised?.mayPrompt = false
        lastPrompt = now
        return SpikePrompt(timestamp: now)
    }

    /// Forgets everything, including the cooldown.
    public mutating func reset() {
        self = SpikeDetector(configuration: configuration)
    }

    private func baseline(at now: Double) -> Double? {
        let values = history
            .filter { now - $0.timestamp >= configuration.baselineExclusion
                && now - $0.timestamp <= configuration.baselineWindow }
            .map(\.bpm).sorted()
        guard !values.isEmpty else { return nil }
        return (values[(values.count - 1) / 2] + values[values.count / 2]) / 2
    }

    public var description: String { "SpikeDetector(redacted)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }

    var bufferedSampleCount: Int { history.count }
}
