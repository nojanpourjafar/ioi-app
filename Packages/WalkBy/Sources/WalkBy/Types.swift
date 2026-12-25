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

/// The one thing that must be true before this phone can look for a match. Nothing in it is sent.
public struct WalkProfile: Codable, Equatable, Sendable {
    public var isAdult: Bool
    public init(isAdult: Bool) {
        self.isAdult = isAdult
    }
}

/// A match says nothing about who the other person is. Both phones show the same colour and word,
/// for the two people to compare.
public struct Match: Codable, Equatable, Identifiable, Sendable {
    public static let colours = ["Red", "Orange", "Yellow", "Green", "Blue", "Purple"]
    static let words = [
        "Anchor", "Apple", "Bell", "Boat", "Bridge", "Brush", "Cactus", "Candle",
        "Cloud", "Comet", "Drum", "Feather", "Fox", "Guitar", "Hammer", "Kite",
        "Ladder", "Lamp", "Leaf", "Lemon", "Moon", "Otter", "Owl", "Pencil",
        "Piano", "Rocket", "Shell", "Spoon", "Teapot", "Tiger", "Umbrella", "Wheel",
    ]

    /// 16 bytes that only the two phones of that check can make, new for every match and chosen by neither.
    public var id: Data
    public var at: Date
    public var isPractice: Bool
    public init(id: Data, at: Date, isPractice: Bool) {
        self.id = id
        self.at = at
        self.isPractice = isPractice
    }

    public var colour: String { Self.colours[Int(id.first ?? 0) % Self.colours.count] }
    public var word: String { Self.words[Int(id.last ?? 0) % Self.words.count] }
}

public enum Refusal: Equatable, Sendable {
    case notSetUp
    case off
    case alreadyPressed
    case limit(until: Date)
}
