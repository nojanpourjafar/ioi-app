import Foundation

/// All of walk-by's logic. No clock, timers or I/O of its own: the caller passes the time in
/// and carries out the returned effects, in order. Call it from one isolation domain (the app uses the main actor).
public struct Engine {
    public enum Event: Sendable {
        case setProfile(WalkProfile)
        case setOn(Bool)
        case press
        case block(Data)  // Match.id
        /// Central: after subscribing to the characteristic. Peripheral: when a central subscribes.
        case linkOpened(LinkID, maxPacket: Int)
        case received(LinkID, Data)
        case rssi(LinkID, Int)  // central links only
        case linkClosed(LinkID)
        case tick
    }

    public enum Effect: Equatable, Sendable {
        /// Queue per link, first in first out. Each packet already fits `maxPacket`.
        case send(LinkID, Data)
        /// Central links: disconnect and do not reconnect to that phone for `retryAfter` seconds.
        /// Peripheral links: nothing to do.
        case close(LinkID, retryAfter: TimeInterval)
        case matched(Match)
        /// The press ran its time with nothing to show. The same whether nobody was near, they didn't press or you
        /// blocked them.
        case pressEnded
        case refused(Refusal)
        /// Write atomically over the saved file.
        case save(Data)
    }

    public let tuning: Tuning
    public var profile: WalkProfile? { saved.profile }
    /// Advertise and scan exactly while this is true. False at every launch.
    public var isOn: Bool { offAt != nil }
    public private(set) var offAt: Date?
    /// Non-nil while a press is live.
    public private(set) var pressUntil: Date?
    /// The latest press found someone: a match takes it off the hourly count.
    public var pressMatched: Bool { press.map { !saved.presses.contains($0.start) } ?? false }
    /// Newest first.
    public var matches: [Match] { saved.matches }

    /// While on, a press is only for the practice person: real iPhones get a no.
    public var practiceOn = false

    private var random: any RandomNumberGenerator & Sendable

    var saved: Saved
    var links: [Link] = []  // oldest first
    /// The latest press. Kept after it ends, so a check still in flight knows whom it was bound to.
    var press: Press?
    var tag = Data()
    private var tagAt = Date.distantPast
    /// What the current `handle` call will return.
    var effects: [Effect] = []
    var dirty = false

    /// `saved` is the file's contents, nil on first use. Throws if it cannot be read.
    public init(
        saved: Data?,
        tuning: Tuning = Tuning(),
        random: any RandomNumberGenerator & Sendable = SystemRandomNumberGenerator()
    ) throws {
        self.tuning = tuning
        var random = random
        self.saved = if let saved { try Saved(data: saved) } else { Saved(identity: random.bytes(16)) }
        self.random = random
    }

    public mutating func handle(_ event: Event, at now: Date) -> [Effect] {
        effects = []
        dirty = false
        expire(at: now)
        // Rounds and link timeouts move only on radio and timer events, never on something the user did,
        // so a press cannot shift when anything is sent.
        switch event {
        case .setProfile(let profile): setProfile(profile)
        case .setOn(let on): if on { switchOn(at: now) } else { switchOff() }
        case .press: startPress(at: now)
        case .block(let identity): block(identity)
        case .linkOpened(let link, let maxPacket):
            if isOn {
                if links.isEmpty, now.timeIntervalSince(tagAt) >= tuning.tagLife { newTag(at: now) }
                openLink(link, maxPacket: maxPacket, at: now)
            }
        case .received(let link, let packet):
            receive(packet, on: link, at: now)
            pump(at: now)
        case .rssi(let link, let dbm):
            noteRSSI(dbm, on: link, at: now)
            pump(at: now)
        case .linkClosed(let link): links.removeAll { $0.id == link }
        case .tick: pump(at: now)
        }
        if dirty, let data = try? saved.encoded() { effects.append(.save(data)) }
        return effects
    }

    public func pressesLeft(at now: Date) -> Int {
        max(0, tuning.pressesPerHour - pressesInLastHour(at: now).count)
    }

    mutating func privateKey() throws -> PrivateKey {
        try PrivateKey(rawRepresentation: random.bytes(32))
    }

    private mutating func expire(at now: Date) {
        // Also over when it lies further ahead than it can: the clock was moved back. Twice the span leaves room
        // for the small corrections phones make all the time.
        func isOver(_ end: Date, _ span: TimeInterval) -> Bool {
            now >= end || end.timeIntervalSince(now) > 2 * span
        }
        if let offAt, isOver(offAt, tuning.autoOff) { switchOff() }
        if let pressUntil, isOver(pressUntil, tuning.pressWindow) {
            self.pressUntil = nil
            if !pressMatched { effects.append(.pressEnded) }
        }
        let count = saved.matches.count, life = tuning.matchLife
        saved.matches.removeAll { now.timeIntervalSince($0.at) >= life }
        if saved.matches.count != count { dirty = true }
    }

    // MARK: Setup, on and off, block

    private mutating func setProfile(_ profile: WalkProfile) {
        guard let profile = profile.cleaned else { return effects.append(.refused(.badProfile)) }
        saved.profile = profile
        dirty = true
    }

    private var isSetUp: Bool { saved.profile?.cleaned?.isAdult == true }

    private mutating func switchOn(at now: Date) {
        guard isSetUp else { return effects.append(.refused(.notSetUp)) }
        guard !isOn else { return }
        offAt = now.addingTimeInterval(tuning.autoOff)
        newTag(at: now)
    }

    private mutating func newTag(at now: Date) {
        tag = random.bytes(16)
        tagAt = now
    }

    private mutating func switchOff() {
        for link in links { effects.append(.close(link.id, retryAfter: tuning.reconnectDelay)) }
        links = []
        offAt = nil
        pressUntil = nil
    }

    private mutating func block(_ identity: Data) {
        if !saved.blocked.contains(identity) { saved.blocked.append(identity) }
        saved.matches.removeAll { $0.id == identity }
        if press?.peerID == identity { pressUntil = nil }
        dirty = true
    }

    // MARK: Press

    private func pressesInLastHour(at now: Date) -> [Date] {
        // abs: the clock may have been moved back since.
        saved.presses.filter { abs(now.timeIntervalSince($0)) < 3600 }
    }

    private mutating func startPress(at now: Date) {
        let recent = pressesInLastHour(at: now)
        let refusal: Refusal? =
            if !isSetUp { .notSetUp }
            else if !isOn { .off }
            else if pressUntil != nil { .alreadyPressed }
            else if recent.count >= tuning.pressesPerHour {
                // Allowed again when enough of the old ones are an hour old.
                .limit(until: (recent.sorted().suffix(tuning.pressesPerHour).first ?? now).addingTimeInterval(3600))
            } else { nil }
        if let refusal { return effects.append(.refused(refusal)) }
        press = Press(start: now, isPractice: practiceOn)
        pressUntil = now.addingTimeInterval(tuning.pressWindow)
        saved.presses = recent + [now]
        dirty = true
    }
}

struct Press {
    let start: Date
    /// Fixed when pressed, so that switching practice off can't turn a pretend press into a real one.
    let isPractice: Bool
    /// Session tag and identity of the first phone that matched it.
    var peerTag: Data?
    var peerID: Data?
}

extension RandomNumberGenerator {
    mutating func bytes(_ count: Int) -> Data {
        var data = Data()
        while data.count < count {
            withUnsafeBytes(of: next()) { data.append(contentsOf: $0) }
        }
        return Data(data.prefix(count))
    }
}

extension WalkProfile {
    /// Characters nobody can see that move or split the text around them.
    static func isHostile(_ character: Unicode.Scalar) -> Bool {
        [.control, .lineSeparator, .paragraphSeparator].contains(character.properties.generalCategory)
            || (0x202A...0x202E).contains(character.value) || (0x2066...0x2069).contains(character.value)
    }

    /// Trimmed, or nil if out of bounds. Used on our own name and on received ones, which can come from
    /// a changed app: control characters and text-direction overrides are refused.
    static func cleaned(_ name: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let hostile = name.unicodeScalars.contains(where: isHostile)
        return (1...maxNameBytes).contains(name.utf8.count) && !hostile ? name : nil
    }

    /// Name trimmed, or nil if it is out of bounds.
    var cleaned: WalkProfile? {
        Self.cleaned(firstName).map { WalkProfile(isAdult: isAdult, firstName: $0) }
    }
}

extension Saved {
    struct Damaged: Error {}

    init(data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        self = try decoder.decode(Saved.self, from: data)
        guard version == 1, identity.count == 16 else { throw Damaged() }
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(self)
    }
}
