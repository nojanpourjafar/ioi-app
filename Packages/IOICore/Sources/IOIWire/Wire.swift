// The only types that can be uploaded. None has a field for contacts,
// the got-contact answer, the entry source or heart data.

/// A lowercase UUID string, encoded as a bare string.
public struct IOIID: Hashable, Codable, Sendable {
    public let raw: String
    public init(raw: String) { self.raw = raw }
    public init(from decoder: any Decoder) throws {
        raw = try decoder.singleValueContainer().decode(String.self)
    }
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }
}

/// A lowercase UUID string, encoded as a bare string.
public struct UserID: Hashable, Codable, Sendable {
    public let raw: String
    public init(raw: String) { self.raw = raw }
    public init(from decoder: any Decoder) throws {
        raw = try decoder.singleValueContainer().decode(String.self)
    }
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }
}

/// Times are epoch seconds; `utcOffset` is in seconds.
public struct SharedIOI: Codable, Equatable, Sendable {
    public let id: IOIID
    public let occurredAt, loggedAt, utcOffset: Int
    public let approached: Bool
    public let posted: Bool
    public init(id: IOIID, occurredAt: Int, loggedAt: Int, utcOffset: Int, approached: Bool, posted: Bool) {
        self.id = id
        self.occurredAt = occurredAt
        self.loggedAt = loggedAt
        self.utcOffset = utcOffset
        self.approached = approached
        self.posted = posted
    }
}

public struct Profile: Codable, Equatable, Sendable {
    public let id: UserID
    public let name: String
    public init(id: UserID, name: String) {
        self.id = id
        self.name = name
    }
}

public struct FriendStats: Codable, Equatable, Sendable {
    public let user: Profile
    public let iois, approaches: Int
    public let days, approachDays: [Int]
    public init(user: Profile, iois: Int, approaches: Int, days: [Int], approachDays: [Int]) {
        self.user = user
        self.iois = iois
        self.approaches = approaches
        self.days = days
        self.approachDays = approachDays
    }
}

public enum Reaction: String, Codable, CaseIterable, Sendable {
    case clap, fire, respect, strong
}

public enum ReportReason: String, Codable, CaseIterable, Sendable {
    case harassment, fakeAge, spam, other
}
