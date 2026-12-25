import Foundation

/// A pretend nearby phone for trying walk-by with one device. It is a second `Engine`
/// that always says yes and talks to yours over an in-memory link, so yours treats it like any peer.
public struct Practice {
    /// Identity of the practice person, so screens can label it.
    public static let identity = Data("practice-person!".utf8)
    public static let link = LinkID(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, isCentral: true)
    public static let firstName = "Practice person"

    /// The same link seen from the practice side.
    private static let ownLink = LinkID(id: link.id, isCentral: false)
    private static let maxPacket = 182

    private var engine: Engine
    private var isLinked = false
    private var relinkAt = Date.distantPast
    private var rssiAt = Date.distantPast

    public init() throws {
        var saved = Saved(identity: Self.identity)
        saved.profile = WalkProfile(isAdult: true, firstName: Self.firstName)
        var tuning = Tuning()
        tuning.pressesPerHour = .max
        tuning.autoOff = 1e9
        engine = try Engine(saved: saved.encoded(), tuning: tuning)
    }

    /// Pass every batch of effects from your engine (empty on a tick). Feed the returned events back into it.
    /// Effects for other links are ignored.
    public mutating func respond(to effects: [Engine.Effect], at now: Date, isOn: Bool) -> [Engine.Event] {
        guard isOn else {
            guard isLinked else { return [] }
            isLinked = false
            _ = engine.handle(.setOn(false), at: now)
            return [.linkClosed(Self.link)]
        }
        var events: [Engine.Event] = []
        var replies: [Engine.Effect] = []
        if !isLinked, now >= relinkAt {
            isLinked = true
            rssiAt = .distantPast
            replies += engine.handle(.setOn(true), at: now)
            replies += engine.handle(.linkOpened(Self.ownLink, maxPacket: Self.maxPacket), at: now)
            events.append(.linkOpened(Self.link, maxPacket: Self.maxPacket))
        }
        replies += engine.handle(.tick, at: now)
        if engine.pressUntil == nil { replies += engine.handle(.press, at: now) }
        for effect in effects where isLinked {
            switch effect {
            case .send(Self.link, let packet):
                replies += engine.handle(.received(Self.ownLink, packet), at: now)
            case .close(Self.link, let retryAfter):
                isLinked = false
                relinkAt = now.addingTimeInterval(retryAfter)
                replies += engine.handle(.linkClosed(Self.ownLink), at: now)
            default: break
            }
        }
        if isLinked, now.timeIntervalSince(rssiAt) >= 1 {
            rssiAt = now
            events.append(.rssi(Self.link, -50))
        }
        for case .send(Self.ownLink, let packet) in replies { events.append(.received(Self.link, packet)) }
        return events
    }
}
