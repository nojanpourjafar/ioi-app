import Foundation

/// GATT identifiers: one service with one characteristic, write-without-response and notify.
public enum BLE {
    public static let peerService = "40F5476A-4EBE-41AE-8930-3C9CCA6AF93C"
    public static let peerCharacteristic = "F43511CE-D36B-489E-9735-44E4EAEBE66F"
}

/// One Bluetooth connection. The same remote phone can be linked twice, once in each role.
public struct LinkID: Hashable, Sendable {
    public var id: UUID
    /// True when this phone is the central (it opened the connection).
    public var isCentral: Bool
    public init(id: UUID, isCentral: Bool) {
        self.id = id
        self.isCentral = isCentral
    }
}

/// What this phone tells a match, and the one thing that must be true before it can look for one.
public struct WalkProfile: Codable, Equatable, Sendable {
    /// Room for a 24-character display name at four bytes a character.
    public static let maxNameBytes = 96
    public var isAdult: Bool
    public var firstName: String
    public init(isAdult: Bool, firstName: String) {
        self.isAdult = isAdult
        self.firstName = firstName
    }
}

public struct Match: Codable, Equatable, Identifiable, Sendable {
    /// The other install's random 16-byte identity.
    public var id: Data
    public var firstName: String
    public var at: Date
    public init(id: Data, firstName: String, at: Date) {
        self.id = id
        self.firstName = firstName
        self.at = at
    }
}

public enum Refusal: Equatable, Sendable {
    case notSetUp
    case badProfile
    case off
    case alreadyPressed
    case limit(until: Date)
}
