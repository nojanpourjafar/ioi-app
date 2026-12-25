import Foundation
import WalkBy
import Testing

@Test func offAtFirstLaunchAndOffAgainAfterHalfAnHour() throws {
    var phone = try Engine(saved: nil)
    #expect(!phone.isOn && phone.offAt == nil)
    _ = phone.handle(.setProfile(adult), at: t0)
    #expect(!phone.isOn)
    _ = phone.handle(.setOn(true), at: t0)
    #expect(phone.isOn && phone.offAt == t0 + 1800)
    _ = phone.handle(.tick, at: t0 + 1000)  // the tag's own timer, out of the way
    let link = LinkID(id: UUID(), isCentral: false)
    _ = phone.handle(.linkOpened(link, maxPacket: 182), at: t0 + 1790)
    _ = phone.handle(.tick, at: t0 + 1794)
    #expect(phone.isOn)
    #expect(phone.handle(.tick, at: t0 + 1800) == [.close(link, retryAfter: 2)])
    #expect(!phone.isOn && phone.offAt == nil)
    #expect(phone.handle(.press, at: t0 + 1801).refusals == [.off])
}

@Test func switchingOffClearsThePressAndDropsLinks() throws {
    let sim = try Sim()
    sim.connect(0, 1)
    sim.press(0)
    sim.send(0, .setOn(false))
    #expect(!sim.engines[0].isOn && sim.engines[0].pressUntil == nil)
    #expect(sim.effects[0].closes == [2])
}

@Test func switchingOnNeedsAnAdult() throws {
    var phone = try Engine(saved: nil)
    #expect(phone.handle(.setOn(true), at: t0) == [.refused(.notSetUp)])
    #expect(phone.handle(.press, at: t0) == [.refused(.notSetUp)])
    _ = phone.handle(.setProfile(WalkProfile(isAdult: false)), at: t0)
    #expect(phone.handle(.setOn(true), at: t0) == [.refused(.notSetUp)])
    #expect(!phone.isOn)
}

@Test func theSavedFileBringsEverythingBackButNotOnOrPressed() throws {
    let sim = try Sim()
    sim.connect(0, 1)
    sim.press(0, 1)
    sim.run(5)
    let phone = sim.engines[0]
    let again = try Engine(saved: sim.effects[0].saves.last)
    #expect(again.profile == phone.profile && again.matches == phone.matches)
    #expect(!again.isOn && again.pressUntil == nil)
}

@Test func aDamagedSavedFileThrows() throws {
    func file(version: Int = 1) -> String {
        """
        {"version":\(version),"presses":[],"matches":[]}
        """
    }
    #expect(try Engine(saved: Data(file().utf8)).matches.isEmpty)
    for bad in ["", "not json", "{}", String(file().dropLast(10)), file(version: 2)] {
        #expect(throws: (any Error).self) { try Engine(saved: Data(bad.utf8)) }
    }
}
