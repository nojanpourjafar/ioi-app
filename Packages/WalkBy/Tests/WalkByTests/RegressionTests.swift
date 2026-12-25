import Foundation
import WalkBy
import Testing

/// The app's loop for phone 0, which has a real phone near and "Practice person" on.
private struct PracticeNearARealPhone {
    let sim: Sim
    var practice: Practice
    var seen = 0

    init() throws {
        sim = try Sim()
        practice = try Practice()
        sim.engines[0].practiceOn = true
        sim.connect(0, 1)
        run(3)
    }

    mutating func run(_ seconds: TimeInterval) {
        for _ in 0..<Int(seconds * 2) {
            sim.run(0.5)
            var events: [Engine.Event] = []
            repeat {
                for event in events { sim.send(0, event) }
                let new = Array(sim.effects[0].dropFirst(seen))
                seen = sim.effects[0].count
                events = practice.respond(to: new, at: sim.now, isOn: sim.engines[0].practiceOn)
            } while !events.isEmpty
        }
    }
}

@Test func aPressWithPracticeOnReachesOnlyThePracticePerson() throws {
    var near = try PracticeNearARealPhone()
    near.sim.press(0, 1)
    near.run(19)
    #expect(near.sim.effects[0].matched.map(\.isPractice) == [true] && near.sim.shown(1).isEmpty)
    // Off again: the next press is a real one.
    near.sim.engines[0].practiceOn = false
    near.run(3)
    near.sim.press(0, 1)
    near.run(5)
    #expect(near.sim.effects[0].matched.map(\.isPractice) == [true, false])
    #expect(near.sim.shown(1).count == 1 && near.sim.shown(1).first == near.sim.shown(0).last)
}

@Test(arguments: [true, false])
func switchingPracticeDuringAPressMakesItReachNobodyReal(startsOn: Bool) throws {
    var near = try PracticeNearARealPhone()
    near.sim.engines[0].practiceOn = startsOn
    near.run(1)
    near.sim.send(0, .press)
    near.sim.engines[0].practiceOn = !startsOn
    near.run(1)
    near.sim.send(1, .press)
    near.run(15)
    #expect(near.sim.shown(0).isEmpty && near.sim.shown(1).isEmpty)
}

@Test func afterTheClockIsSetBackTheLimitStillEndsWithinAnHour() throws {
    var phone = try engine(0)
    _ = phone.handle(.setOn(true), at: t0 + 86400)  // clock a day ahead
    for seconds in [0.0, 100, 200] { _ = phone.handle(.press, at: t0 + 86400 + seconds) }
    _ = phone.handle(.tick, at: t0 + 3600)
    #expect(!phone.isOn, "would have stayed on for a day")
    _ = phone.handle(.setOn(true), at: t0 + 3600)
    #expect(phone.handle(.press, at: t0 + 3601).refusals.isEmpty, "clock set back a day: still locked out")
}

@Test func afterTheClockIsSetBackTheSamePersonCanStillBeMatched() throws {
    let sim = try Sim(engines: [engine(0, autoOff: longOn), engine(1, autoOff: longOn)])
    sim.connect(0, 1)
    sim.press(0, 1)
    sim.run(30)
    let back = sim.now - 3600
    sim.now = back
    sim.press(0, 1)
    sim.run(10)
    #expect(sim.shown(0).count == 2 && sim.shown(1).count == 2)
}

@Test func aSmallClockCorrectionDoesNotEndAPress() throws {
    var phone = try engine(0)
    _ = phone.handle(.press, at: t0 + 10)
    _ = phone.handle(.tick, at: t0 + 9)
    #expect(phone.pressUntil != nil)
}
