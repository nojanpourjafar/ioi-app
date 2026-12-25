import Foundation

/// The saved file: JSON, dates as seconds since 1970, data as base64.
struct Saved: Codable {
    var version = 1
    var identity: Data  // 16 random bytes, made on first use
    var profile: WalkProfile?
    var presses: [Date] = []  // last hour only
    var matches: [Match] = []
    var blocked: [Data] = []
}
