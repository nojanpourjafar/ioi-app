import Foundation
import WalkBy
import Testing

@Test func onePressCannotCollectTwoPeople() throws {
    var peer = try RawPeer.matched(engineIsCentral: false)
    let second = try peer.check(yes: true)
    #expect(second.theirs != second.ours)
    #expect(peer.engine.matches.count == 1)
}

@Test func aThirdPhoneCopyingTheMatchedTagGetsANo() throws {
    let ben = try RawPeer.matched(engineIsCentral: true)
    var copy = try RawPeer(engineIsCentral: false, engine: ben.engine, tag: ben.tag)
    try copy.hello()
    let values = try copy.check(yes: true)
    #expect(values.theirs != values.ours)
    #expect(!copy.hasMore && copy.engine.matches == ben.engine.matches)
}

@Test func movingTheClockBackEndsThePressAndChecksGoOn() throws {
    var peer = try RawPeer(engineIsCentral: true, engine: engine(0, autoOff: longOn))
    try peer.hello()
    try peer.check(yes: false)
    peer.now += 3
    peer.feed(.press)
    peer.now -= 3600
    peer.feed(.rssi(peer.link, -50))
    #expect(peer.engine.pressUntil == nil)
    #expect(peer.hasMore, "no new check")
}
