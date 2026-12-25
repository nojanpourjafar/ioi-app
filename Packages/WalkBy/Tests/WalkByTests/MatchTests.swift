import Foundation
import WalkBy
import Testing

private func expectMatch(_ sim: Sim, _ phone: Int, with other: Int) {
    let matches = sim.engines[phone].matches
    #expect(matches.map(\.firstName) == [names[other]])
    #expect(matches.first?.id.count == 16)
}

@Test(arguments: [[0, 1], [1, 0]])
func bothPressingShowsEachOtherOnBothPhones(order: [Int]) throws {
    let sim = try Sim()
    sim.connect(0, 1)
    sim.run(3)
    sim.press(order[0])
    sim.run(3)
    #expect(sim.shown(0).isEmpty && sim.shown(1).isEmpty)
    sim.press(order[1])
    sim.run(5)
    expectMatch(sim, 0, with: 1)
    expectMatch(sim, 1, with: 0)
    #expect(sim.shown(0) == ["Ben"] && sim.shown(1) == ["Ana"])
    #expect(!sim.effects[0].saves.isEmpty)
}

@Test func pressingBeforeThePhonesMeetStillMatches() throws {
    let sim = try Sim()
    sim.press(0, 1)
    sim.run(2)
    sim.connect(0, 1)
    sim.run(3)
    expectMatch(sim, 0, with: 1)
    expectMatch(sim, 1, with: 0)
}

@Test(arguments: [0, 1])
func oneSidedPressLooksExactlyLikeNoPress(presser: Int) throws {
    func encounter(pressing: Bool) throws -> Sim {
        let sim = try Sim()
        sim.connect(0, 1)
        sim.run(3)
        if pressing { sim.press(presser) }
        sim.run(40)
        return sim
    }
    let quiet = try encounter(pressing: false)
    let pressed = try encounter(pressing: true)
    // HELLO both ways, then a five-message check every second.
    #expect(quiet.trace.count > 80)
    #expect(pressed.trace == quiet.trace)

    let other = 1 - presser
    // The other phone does nothing but answer: no screen, nothing saved.
    #expect(pressed.effects[other].matched.isEmpty && pressed.effects[other].refusals.isEmpty)
    #expect(pressed.effects[other].saves == quiet.effects[other].saves)
    #expect(pressed.effects[other].count == quiet.effects[other].count)
    // The presser saves the press itself and nothing about the other person.
    #expect(pressed.effects[presser].matched.isEmpty)
    let saves = pressed.effects[presser].saves
    #expect(saves.count == quiet.effects[presser].saves.count + 1)
    let last = try #require(saves.last)
    let file = try #require(JSONSerialization.jsonObject(with: last) as? [String: Any])
    #expect((file["matches"] as? [Any])?.isEmpty == true)
    #expect((file["blocked"] as? [Any])?.isEmpty == true)
    #expect((file["presses"] as? [Any])?.count == 1)
}

@Test func pressesOutsideTheWindowDoNotMatch() throws {
    let sim = try Sim()
    sim.connect(0, 1)
    sim.run(3)
    sim.press(0)
    sim.run(21)
    #expect(sim.engines[0].pressUntil == nil)
    sim.press(1)
    sim.run(30)
    #expect(sim.shown(0).isEmpty && sim.shown(1).isEmpty)
}

@Test func secondPressLateInTheWindowStillMatches() throws {
    let sim = try Sim()
    sim.connect(0, 1)
    sim.run(3)
    sim.press(0)
    sim.run(17)
    sim.press(1)
    sim.run(3)
    #expect(sim.shown(0) == ["Ben"] && sim.shown(1) == ["Ana"])
}

@Test(arguments: [(-95, false), (-86, false), (-85, true)])
func onlyClosePhonesMatch(rssi: Int, matches: Bool) throws {
    let sim = try Sim()
    sim.rssi = rssi
    sim.connect(0, 1)
    sim.press(0, 1)
    sim.run(10)
    #expect(sim.shown(0).isEmpty == !matches && sim.shown(1).isEmpty == !matches)
    if !matches { #expect(sim.trace.count == 2) }  // the two HELLOs
}

@Test func anUnavailableSignalReadingIsNotNear() throws {
    let sim = try Sim()
    sim.rssi = 127
    sim.connect(0, 1)
    sim.press(0, 1)
    sim.run(10)
    #expect(sim.shown(0).isEmpty && sim.trace.count == 2)
}

@Test func fourthUnmatchedPressInAnHourIsRefused() throws {
    var phone = try engine(0)
    for seconds in [0.0, 100, 200] {
        #expect(phone.handle(.press, at: t0 + seconds).refusals.isEmpty)
    }
    #expect(phone.pressesLeft(at: t0 + 300) == 0)
    #expect(phone.handle(.press, at: t0 + 300).refusals == [.limit(until: t0 + 3600)])
    #expect(phone.pressUntil == nil)
    #expect(phone.pressesLeft(at: t0 + 3600) == 1)
    #expect(phone.handle(.press, at: t0 + 3600).refusals.isEmpty)
    #expect(phone.handle(.press, at: t0 + 3601).refusals == [.alreadyPressed])
    #expect(phone.pressUntil == t0 + 3620)
}

@Test func theLimitSurvivesARestart() throws {
    var phone = try engine(0)
    var file = Data()
    for seconds in [0.0, 100, 200] { file = phone.handle(.press, at: t0 + seconds).saves[0] }
    var again = try engine(0, saved: file)
    #expect(again.handle(.press, at: t0 + 300).refusals == [.limit(until: t0 + 3600)])
}

@Test func matchedPressesDoNotCountAgainstTheLimit() throws {
    let sim = try Sim()
    sim.connect(0, 1)
    for _ in 0..<5 {
        sim.press(0, 1)
        sim.run(30)
    }
    #expect(sim.shown(0).count == 5 && sim.effects[0].refusals.isEmpty)
    #expect(sim.engines[0].pressesLeft(at: sim.now) == 3)
}

@Test func aMatchIsGoneAfter24Hours() throws {
    let sim = try Sim()
    sim.connect(0, 1)
    sim.press(0, 1)
    sim.run(5)
    var phone = sim.engines[0]
    let at = try #require(phone.matches.first).at
    let file = try #require(sim.effects[0].saves.last)
    _ = phone.handle(.tick, at: at + 86399)
    #expect(phone.matches.count == 1)
    #expect(phone.handle(.tick, at: at + 86400).saves.count == 1)
    #expect(phone.matches.isEmpty)

    var reloaded = try Engine(saved: file)
    #expect(reloaded.matches.count == 1)
    _ = reloaded.handle(.tick, at: at + 90000)
    #expect(reloaded.matches.isEmpty)
}

@Test func aBlockedPersonNeverShowsUpAgain() throws {
    let sim = try Sim()
    sim.connect(0, 1)
    sim.press(0, 1)
    sim.run(5)
    let ben = try #require(sim.engines[0].matches.first).id
    sim.send(0, .block(ben))
    #expect(sim.engines[0].matches.isEmpty)
    let file = try #require(sim.effects[0].saves.last)
    sim.run(30)
    sim.press(0, 1)
    sim.run(10)
    #expect(sim.engines[0].matches.isEmpty)
    #expect(sim.shown(0) == ["Ben"])

    // Still blocked after a restart.
    let later = try Sim(engines: [try engine(0, saved: file), try engine(1)])
    later.connect(0, 1)
    later.press(0, 1)
    later.run(10)
    #expect(later.shown(0).isEmpty && later.engines[0].matches.isEmpty)
    // The same install on Ben's side is a new one here, so only its own match appears.
    #expect(later.shown(1).count <= 1)
}

@Test func blockingEndsThePressBoundToThatPerson() throws {
    let sim = try Sim()
    sim.connect(0, 1)
    sim.press(0, 1)
    sim.run(3)
    let ben = try #require(sim.engines[0].matches.first).id
    #expect(sim.engines[0].pressUntil != nil)
    sim.send(0, .block(ben))
    #expect(sim.engines[0].pressUntil == nil)
}

@Test func matchingAgainOnANewPressShowsTheMatchAgain() throws {
    let sim = try Sim()
    sim.connect(0, 1)
    sim.press(0, 1)
    sim.run(5)
    let first = try #require(sim.engines[0].matches.first)
    sim.run(30)
    #expect(sim.shown(0).count == 1)
    sim.press(0, 1)
    sim.run(5)
    #expect(sim.shown(0) == ["Ben", "Ben"] && sim.shown(1) == ["Ana", "Ana"])
    #expect(sim.engines[0].matches.count == 1)
    #expect(try #require(sim.engines[0].matches.first).at > first.at)
}

@Test func aPressEndsAloudOnceAndOnlyWithoutAMatch() throws {
    let lone = try Sim()
    lone.connect(0, 1)
    lone.press(0)
    lone.run(19)
    #expect(!lone.effects[0].contains(.pressEnded))
    lone.run(20)
    #expect(lone.effects[0].filter { $0 == .pressEnded }.count == 1 && !lone.engines[0].pressMatched)
    #expect(!lone.effects[1].contains(.pressEnded))

    let both = try Sim()
    both.connect(0, 1)
    both.press(0, 1)
    both.run(3)
    #expect(both.engines[0].pressUntil != nil && both.engines[0].pressMatched)
    both.run(30)
    #expect(both.engines[0].pressUntil == nil && !both.effects[0].contains(.pressEnded))
}

@Test func switchingOffDuringAPressSaysNothing() throws {
    var phone = try engine(0)
    _ = phone.handle(.press, at: t0)
    var effects = phone.handle(.setOn(false), at: t0 + 5)
    effects += phone.handle(.tick, at: t0 + 30)
    #expect(!effects.contains(.pressEnded))
}
