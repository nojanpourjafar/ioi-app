import IOIWire

public enum Source: String, Codable, Sendable { case watch, phone, heartRate }
public enum Answer: String, Codable, Sendable { case unanswered, yes, no }

/// One logged entry as stored on the device and sent from watch to phone.
public struct Entry: Codable, Equatable, Sendable {
    public let id: IOIID
    /// `utcOffset` is the local offset in force at `occurredAt`, not at `loggedAt`:
    /// they differ for an entry backdated across a daylight-saving change.
    public let occurredAt, loggedAt, utcOffset: Int
    public let source: Source
    public var approached, gotContact: Answer
    public var selfieFile: String?
    public var selfieAt: Int?
    public var posted, deleted: Bool

    public init(id: IOIID, occurredAt: Int, loggedAt: Int, utcOffset: Int, source: Source,
                approached: Answer = .unanswered, gotContact: Answer = .unanswered,
                selfieFile: String? = nil, selfieAt: Int? = nil,
                posted: Bool = false, deleted: Bool = false) {
        self.id = id
        self.occurredAt = occurredAt
        self.loggedAt = loggedAt
        self.utcOffset = utcOffset
        self.source = source
        self.approached = approached
        self.gotContact = gotContact
        self.selfieFile = selfieFile
        self.selfieAt = selfieAt
        self.posted = posted
        self.deleted = deleted
    }

    /// The uploadable part, or nil once deleted.
    public var shared: SharedIOI? {
        deleted ? nil : SharedIOI(id: id, occurredAt: occurredAt, loggedAt: loggedAt,
                                  utcOffset: utcOffset, approached: approached == .yes, posted: posted)
    }
}
