import Foundation
import WalkBy
import Testing

private func exchangeProfiles(_ peer: inout RawPeer, id: UInt8, name: String) throws {
    _ = try peer.hear()  // the engine's ID
    try peer.say(6, Data(repeating: id, count: 16))
    guard peer.hasMore else { return }  // it refused us
    _ = try peer.hear()  // the engine's PROFILE
    try peer.say(7, Data(name.utf8))
}

@Test func onePressCannotCollectTwoPeople() throws {
    var peer = try RawPeer.matched(engineIsCentral: false)
    try exchangeProfiles(&peer, id: 1, name: "Ben")
    #expect(peer.engine.matches.map(\.firstName) == ["Ben"])
    try peer.check(yes: true)
    try exchangeProfiles(&peer, id: 2, name: "Fake")
    #expect(peer.engine.matches.map(\.firstName) == ["Ben"])
    #expect(peer.isClosed)
}

@Test func aThirdPhoneCopyingTheMatchedTagGetsNoProfile() throws {
    var ben = try RawPeer.matched(engineIsCentral: true)
    try exchangeProfiles(&ben, id: 1, name: "Ben")
    var copy = try RawPeer(engineIsCentral: false, engine: ben.engine, tag: ben.tag)
    try copy.hello()
    try copy.check(yes: true)
    _ = try copy.hear()  // the engine's ID
    try copy.say(6, Data(repeating: 3, count: 16))
    #expect(!copy.hasMore, "sent our name")
    #expect(copy.isClosed)
    #expect(copy.engine.matches.map(\.firstName) == ["Ben"])
}

@Test func movingTheClockBackEndsThePressAndChecksGoOn() throws {
    var peer = try RawPeer(engineIsCentral: true)
    try peer.hello()
    try peer.check(yes: false)
    peer.now += 3
    peer.feed(.press)
    peer.now -= 3600
    peer.feed(.rssi(peer.link, -50))
    #expect(peer.engine.pressUntil == nil)
    #expect(peer.hasMore, "no new check")
}
