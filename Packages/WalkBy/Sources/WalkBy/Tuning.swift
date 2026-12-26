import Foundation

/// Every threshold and timing. Times are in seconds.
public struct Tuning: Sendable {
    // Press
    public var pressWindow: TimeInterval = 20
    /// Presses that did not end in a match.
    public var pressesPerHour = 3
    // Radio
    /// Between checks while near. People pass within seconds, so every second here loses matches.
    public var beat: TimeInterval = 1
    public var helloTimeout: TimeInterval = 5
    public var roundTimeout: TimeInterval = 5
    /// Median of the last 1 to 3 readings (dBm) must be at least this. iPhones held in hand read about -49 to -60
    /// at 1 m (github.com/mitll/MIT-Matrix-Data) and nothing is published beyond 5 m, so tune on real phones.
    public var nearRSSI = -85
    /// An RSSI reading older than this no longer counts.
    public var rssiLife: TimeInterval = 4
    public var maxLinks = 5
    /// Connections this phone opens. One over `maxLinks`, so that a newcomer still reaches the engine and can
    /// take a silent link's place when every place is one this phone opened.
    public var maxOutgoing: Int { maxLinks + 1 }
    public var tagLife: TimeInterval = 900
    // Lifetimes
    public var autoOff: TimeInterval = 30 * 60
    public var matchLife: TimeInterval = 24 * 3600
    // Used by the app
    public var tickInterval: TimeInterval = 0.5
    /// A little under the tick, so that a tick a moment early still reads it.
    public var rssiInterval: TimeInterval = 0.4
    public var connectTimeout: TimeInterval = 8
    public var reconnectDelay: TimeInterval = 2
    /// The other link to the same phone is doing the work, so stay away longer.
    public var duplicateDelay: TimeInterval = 60

    public init() {}
}
