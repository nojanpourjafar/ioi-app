import Foundation
import WalkBy
import Testing

@Test func offAtFirstLaunchAndOffAgainAfterThreeHours() throws {
    var phone = try Engine(saved: nil)
    #expect(!phone.isOn && phone.offAt == nil)
    _ = phone.handle(.setProfile(person("Ana")), at: t0)
    #expect(!phone.isOn)
    _ = phone.handle(.setOn(true), at: t0)
    #expect(phone.isOn && phone.offAt == t0 + 10800)
    let link = LinkID(id: UUID(), isCentral: false)
    _ = phone.handle(.linkOpened(link, maxPacket: 182), at: t0 + 10790)
    _ = phone.handle(.tick, at: t0 + 10794)
    #expect(phone.isOn)
    #expect(phone.handle(.tick, at: t0 + 10800) == [.close(link, retryAfter: 2)])
    #expect(!phone.isOn && phone.offAt == nil)
    #expect(phone.handle(.press, at: t0 + 10801).refusals == [.off])
}

@Test func switchingOffClearsThePressAndDropsLinks() throws {
    let sim = try Sim()
    sim.connect(0, 1)
    sim.press(0)
    sim.send(0, .setOn(false))
    #expect(!sim.engines[0].isOn && sim.engines[0].pressUntil == nil)
    #expect(sim.effects[0].closes == [2])
}

@Test func switchingOnNeedsAnAdultWithAName() throws {
    var phone = try Engine(saved: nil)
    #expect(phone.handle(.setOn(true), at: t0) == [.refused(.notSetUp)])
    #expect(phone.handle(.press, at: t0) == [.refused(.notSetUp)])
    var minor = person("Ana")
    minor.isAdult = false
    _ = phone.handle(.setProfile(minor), at: t0)
    #expect(phone.handle(.setOn(true), at: t0) == [.refused(.notSetUp)])
    #expect(!phone.isOn)
}

@Test func profilesAreCheckedAndTheNameTrimmed() throws {
    var phone = try Engine(saved: nil)
    for name in ["", "  \n", String(repeating: "a", count: 97), "A\u{0}na"] {
        #expect(phone.handle(.setProfile(WalkProfile(isAdult: true, firstName: name)), at: t0) == [.refused(.badProfile)])
    }
    #expect(phone.profile == nil)
    // 24 of the widest characters, the longest display name an account can have.
    let longest = String(repeating: "\u{1F600}", count: 24)
    #expect(phone.handle(.setProfile(WalkProfile(isAdult: true, firstName: " \(longest) ")), at: t0).saves.count == 1)
    #expect(phone.profile?.firstName == longest)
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
    let identity = Data(count: 16).base64EncodedString()
    func file(version: Int = 1, identity: String) -> String {
        """
        {"version":\(version),"identity":"\(identity)","presses":[],"matches":[],"blocked":[]}
        """
    }
    let good = file(identity: identity)
    #expect(try Engine(saved: Data(good.utf8)).matches.isEmpty)
    for bad in ["", "not json", "{}", String(good.dropLast(10)), file(version: 2, identity: identity),
                file(identity: Data(count: 15).base64EncodedString())] {
        #expect(throws: (any Error).self) { try Engine(saved: Data(bad.utf8)) }
    }
}
