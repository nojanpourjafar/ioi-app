import Foundation
import WalkBy
import Testing

/// Packets in a clean encounter up to the moment both phones have shown the match.
private func packetsInAMatch() throws -> Int {
    let sim = try Sim()
    sim.connect(0, 1)
    sim.press(0, 1)
    sim.run(3)
    #expect(sim.matched(0, 1))
    return sim.trace.count
}

private func encounter(tamper: @escaping (Int, Data) -> [Data]?) throws -> Sim {
    let sim = try Sim()
    sim.tamper = tamper
    sim.connect(0, 1)
    sim.press(0, 1)
    sim.run(19)
    return sim
}

/// Phone 0 is the central, which shows a sign only once phone 1 has: never one of its own.
private func expectOnlyTrueMatches(_ sim: Sim) {
    #expect(Set(sim.shown(0)).isSubset(of: Set(sim.shown(1))))
}

@Test func aCutAtAnyPointOfTheCheckIsRetried() throws {
    let total = try packetsInAMatch()
    #expect(total == 8)  // two hellos, one check of five, one confirmation
    for cutAt in 0..<(total - 1) {
        let sim = try encounter { number, data in number == cutAt ? nil : [data] }
        #expect(sim.matched(0, 1), "cut at packet \(cutAt)")
    }
    // Only the confirmation is lost for good: the peripheral has matched and says no from then on.
    let sim = try encounter { number, data in number == total - 1 ? nil : [data] }
    #expect(sim.shown(0).isEmpty && sim.shown(1).count == 1)
}

enum Damage: CaseIterable {
    case lost, flippedFlag, flippedByte, truncated, replayed

    func apply(to data: Data) -> [Data] {
        var bytes = [UInt8](data)
        switch self {
        case .lost: return []
        case .flippedFlag: bytes[0] ^= 0x81
        case .flippedByte: bytes[bytes.count - 1] ^= 0x01
        case .truncated: bytes.removeLast(bytes.count / 2 + 1)
        case .replayed: return [data, data]
        }
        return [Data(bytes)]
    }
}

@Test(arguments: Damage.allCases)
func aDamagedPacketNeverShowsWrongDataAndTheNextPressWorks(damage: Damage) throws {
    for hit in 0..<(try packetsInAMatch()) {
        let sim = try encounter { number, data in number == hit ? damage.apply(to: data) : [data] }
        expectOnlyTrueMatches(sim)
        sim.run(20)
        let before = (sim.shown(0).count, sim.shown(1).count)
        sim.press(0, 1)
        sim.run(19)
        expectOnlyTrueMatches(sim)
        #expect(sim.shown(0).last == sim.shown(1).last, "\(damage) at packet \(hit)")
        #expect(sim.shown(0).count == before.0 + 1, "\(damage) at packet \(hit)")
        #expect(sim.shown(1).count == before.1 + 1, "\(damage) at packet \(hit)")
    }
}

@Test func randomNoiseClosesTheLinkAndNothingElse() throws {
    var random = Seeded(state: 99)
    for _ in 0..<200 {
        let sim = try encounter { number, data in
            guard random.next() % 7 == 0 else { return [data] }
            return [Data((0..<Int(random.next() % 64)).map { _ in UInt8(truncatingIfNeeded: random.next()) })]
        }
        expectOnlyTrueMatches(sim)
    }
}

@Test func connectingBothWaysAtOnceLeavesOneLinkAndOneMatch() throws {
    let sim = try Sim()
    sim.connect(0, 1)
    sim.connect(1, 0)
    sim.run(5)
    let closes = sim.effects[0].closes + sim.effects[1].closes
    #expect(closes == [60])  // the duplicate delay, once, from one side
    sim.press(0, 1)
    sim.run(10)
    #expect(sim.matched(0, 1))
    #expect(sim.effects[0].closes.count + sim.effects[1].closes.count == 1)
}

@Test func pressedBeforeConnectingBothWaysStillOneMatchEach() throws {
    let sim = try Sim()
    sim.press(0, 1)
    sim.connect(0, 1)
    sim.connect(1, 0)
    sim.run(19)
    #expect(sim.matched(0, 1))
}

/// Who connected to whom: phone 0 as central, as peripheral, and one of each.
private let topologies = [[(0, 1), (0, 2)], [(1, 0), (2, 0)], [(0, 1), (2, 0)], [(1, 0), (0, 2)]]

@Test(arguments: topologies.indices)
func withThreePhonesTheFirstMatchTakesThePress(topology: Int) throws {
    let sim = try Sim(3)
    for (central, peripheral) in topologies[topology] { sim.connect(central, peripheral) }
    sim.press(0, 1, 2)
    sim.run(19)
    #expect(sim.shown(0).count == 1)
    let partner = sim.shown(1) == sim.shown(0) ? 1 : 2
    #expect(sim.matched(0, partner))
    #expect(sim.shown(3 - partner).isEmpty)
    #expect(sim.engines[3 - partner].matches.isEmpty)
}

@Test(arguments: topologies.indices)
func someonePressingAfterTheMatchGetsNothing(topology: Int) throws {
    let sim = try Sim(3)
    for (central, peripheral) in topologies[topology] { sim.connect(central, peripheral) }
    sim.press(0, 1)
    sim.run(4)
    #expect(sim.matched(0, 1))
    sim.press(2)
    sim.run(15)
    #expect(sim.matched(0, 1) && sim.shown(2).isEmpty)
}

@Test func aLinkWithoutHelloTimesOut() throws {
    for isCentral in [true, false] {
        var phone = try engine(0)
        let link = LinkID(id: UUID(), isCentral: isCentral)
        _ = phone.handle(.linkOpened(link, maxPacket: 182), at: t0)
        #expect(phone.handle(.tick, at: t0 + 4.5).closes.isEmpty)
        #expect(phone.handle(.tick, at: t0 + 5) == [.close(link, retryAfter: 2)])
    }
}

@Test func theSixthLinkIsTurnedAway() throws {
    var phone = try engine(0)
    for _ in 0..<5 {
        #expect(phone.handle(.linkOpened(LinkID(id: UUID(), isCentral: false), maxPacket: 182), at: t0).isEmpty)
    }
    let sixth = LinkID(id: UUID(), isCentral: false)
    #expect(phone.handle(.linkOpened(sixth, maxPacket: 182), at: t0) == [.close(sixth, retryAfter: 2)])
}

@Test func unknownAndOffLinksAreIgnored() throws {
    var phone = try Engine(saved: nil)
    let link = LinkID(id: UUID(), isCentral: true)
    #expect(phone.handle(.linkOpened(link, maxPacket: 182), at: t0).isEmpty)
    #expect(phone.handle(.received(link, Data([1, 2, 3])), at: t0).isEmpty)
    #expect(phone.handle(.rssi(link, -40), at: t0).isEmpty)
    #expect(phone.handle(.linkClosed(link), at: t0).isEmpty)
}
