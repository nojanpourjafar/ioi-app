import Foundation
import WalkBy
import Testing

/// Long enough that a test can move the clock by an hour without walk-by switching itself off.
let longOn: TimeInterval = 3 * 3600
let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

/// SplitMix64, so that every run draws the same keys.
struct Seeded: RandomNumberGenerator, Sendable {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

let adult = WalkProfile(isAdult: true)

/// Set up and switched on at `t0`.
func engine(_ index: Int, saved: Data? = nil, autoOff: TimeInterval = Tuning().autoOff) throws -> Engine {
    var tuning = Tuning()
    tuning.autoOff = autoOff
    var engine = try Engine(saved: saved, tuning: tuning, random: Seeded(state: UInt64(index + 1)))
    _ = engine.handle(.setProfile(adult), at: t0)
    _ = engine.handle(.setOn(true), at: t0)
    return engine
}

extension [Engine.Effect] {
    var matched: [Match] { compactMap { if case .matched(let match) = $0 { match } else { nil } } }
    var closes: [TimeInterval] { compactMap { if case .close(_, let retry) = $0 { retry } else { nil } } }
    var saves: [Data] { compactMap { if case .save(let data) = $0 { data } else { nil } } }
    var packets: [Data] { compactMap { if case .send(_, let data) = $0 { data } else { nil } } }
    var refusals: [Refusal] { compactMap { if case .refused(let reason) = $0 { reason } else { nil } } }
}

struct Sent: Equatable {
    var time: TimeInterval
    var from: Int
    var size: Int
}

/// Phones and the Bluetooth between them. Delivery is in order; a connection can be cut and then comes back.
final class Sim {
    private struct Connection {
        let central: Int, peripheral: Int
        let id = UUID()
        var isUp = false
        var reconnectAt: Date?
        var centralEnd: LinkID { LinkID(id: id, isCentral: true) }
        var peripheralEnd: LinkID { LinkID(id: id, isCentral: false) }
    }
    private struct Packet {
        let connection: Int, from: Int, to: Int, link: LinkID, data: Data
    }

    var engines: [Engine]
    var now = t0
    var rssi = -50
    /// Packets wait in the air while this is true.
    var stalled = false
    var effects: [[Engine.Effect]]
    var trace: [Sent] = []
    /// What actually arrives for packet number `n`: itself, nothing, something else, or nil to cut the connection.
    var tamper: (Int, Data) -> [Data]? = { [$1] }
    private var connections: [Connection] = []
    private var queue: [Packet] = []

    init(_ count: Int = 2, engines: [Engine]? = nil) throws {
        self.engines = try engines ?? (0..<count).map { try engine($0) }
        effects = Array(repeating: [], count: self.engines.count)
    }

    func connect(_ central: Int, _ peripheral: Int) {
        connections.append(Connection(central: central, peripheral: peripheral))
        open(connections.count - 1)
        drain()
    }

    func send(_ phone: Int, _ event: Engine.Event) {
        let results = engines[phone].handle(event, at: now)
        effects[phone] += results
        for effect in results {
            switch effect {
            case .send(let link, let data):
                guard let c = connection(of: phone, link), connections[c].isUp else { continue }
                let other = link.isCentral ? connections[c].peripheral : connections[c].central
                let end = link.isCentral ? connections[c].peripheralEnd : connections[c].centralEnd
                queue.append(Packet(connection: c, from: phone, to: other, link: end, data: data))
            case .close(let link, let retryAfter):
                guard link.isCentral, let c = connection(of: phone, link), connections[c].isUp else { continue }
                connections[c].isUp = false
                connections[c].reconnectAt = now + retryAfter
                queue.removeAll { $0.connection == c }
                self.send(connections[c].peripheral, .linkClosed(connections[c].peripheralEnd))
            default: break
            }
        }
    }

    func press(_ phones: Int...) {
        for phone in phones { send(phone, .press) }
        drain()
    }

    /// Half-second steps, with a signal reading once a second.
    func run(_ seconds: TimeInterval) {
        for _ in 0..<Int(seconds * 2) {
            now += 0.5
            for c in connections.indices where !connections[c].isUp {
                if let at = connections[c].reconnectAt, now >= at { open(c) }
            }
            drain()
            if now.timeIntervalSince(t0).truncatingRemainder(dividingBy: 1) == 0 {
                for c in connections where c.isUp { send(c.central, .rssi(c.centralEnd, rssi)) }
            }
            for phone in engines.indices { send(phone, .tick) }
            drain()
        }
    }

    /// The signs on a phone's match screens, one entry per time it went off.
    func shown(_ phone: Int) -> [Data] { effects[phone].matched.map(\.id) }

    /// Both phones went off `times` times, with the same signs.
    func matched(_ a: Int, _ b: Int, times: Int = 1) -> Bool { shown(a).count == times && shown(a) == shown(b) }

    private func connection(of phone: Int, _ link: LinkID) -> Int? {
        connections.firstIndex { $0.id == link.id && (link.isCentral ? $0.central : $0.peripheral) == phone }
    }

    private func open(_ c: Int) {
        connections[c].isUp = true
        connections[c].reconnectAt = nil
        send(connections[c].peripheral, .linkOpened(connections[c].peripheralEnd, maxPacket: 182))
        send(connections[c].central, .linkOpened(connections[c].centralEnd, maxPacket: 182))
    }

    private func cut(_ c: Int) {
        connections[c].isUp = false
        connections[c].reconnectAt = now + 2
        queue.removeAll { $0.connection == c }
        send(connections[c].central, .linkClosed(connections[c].centralEnd))
        send(connections[c].peripheral, .linkClosed(connections[c].peripheralEnd))
    }

    private func drain() {
        while !stalled && !queue.isEmpty {
            let packet = queue.removeFirst()
            let number = trace.count
            trace.append(Sent(time: now.timeIntervalSince(t0), from: packet.from, size: packet.data.count))
            guard let arrived = tamper(number, packet.data) else {
                cut(packet.connection)
                continue
            }
            for data in arrived where connections[packet.connection].isUp {
                send(packet.to, .received(packet.link, data))
            }
        }
    }
}
