import Foundation
import WalkBy
import Testing

// Someone holding both ends of a lone phone's own two links, passing its bytes across with the tag changed.
@Test func aPhoneHeardThroughARelayNeverMatchesItself() throws {
    var phone = try engine(0)
    let out = LinkID(id: UUID(), isCentral: true), back = LinkID(id: UUID(), isCentral: false)
    var queue = phone.handle(.press, at: t0)
    queue += phone.handle(.linkOpened(back, maxPacket: 182), at: t0)
    queue += phone.handle(.linkOpened(out, maxPacket: 182), at: t0)
    queue += phone.handle(.rssi(out, -50), at: t0)
    var all = queue
    var greetings = 0
    while !queue.isEmpty {
        guard case .send(let link, var packet) = queue.removeFirst() else { continue }
        if greetings < 2 {  // flag, type, version, then the tag
            packet.replaceSubrange(3..<19, with: Data(repeating: 0xFF, count: 16))
            greetings += 1
        }
        let results = phone.handle(.received(link == out ? back : out, packet), at: t0)
        queue += results
        all += results
    }
    #expect(all.matched.isEmpty && phone.matches.isEmpty)
    #expect(all.contains(.close(back, retryAfter: 2)))
}

@Test func ourOwnSealedFrameSentBackClosesTheLink() throws {
    var peer = try RawPeer(engineIsCentral: true)
    try peer.hello()
    peer.deliver(try peer.nextFrame())  // the OFFER
    #expect(peer.isClosed && !peer.hasMore)
}

@Test(arguments: [true, false])
func silenceInTheMiddleOfACheckClosesTheLink(engineIsCentral: Bool) throws {
    var peer = try RawPeer(engineIsCentral: engineIsCentral)
    try peer.hello()
    let start = Key().publicKey.rawRepresentation + Data(repeating: 1, count: 32)
    try peer.say(engineIsCentral ? 3 : 2, start)  // ANSWER or OFFER, then nothing
    peer.now += 4.5
    peer.feed(.tick)
    #expect(!peer.isClosed)
    peer.now += 0.5
    peer.feed(.tick)
    #expect(peer.isClosed && peer.engine.matches.isEmpty)
}

// A peripheral that said yes could sit on its confirmation and spring the match later.
@Test(arguments: [(24.0, true), (26.0, false), (600.0, false)])
func aLateConfirmationShowsNothing(after: TimeInterval, shows: Bool) throws {
    var peer = try RawPeer(engineIsCentral: true)
    peer.feed(.press)
    try peer.hello()
    try peer.check(yes: true)
    peer.now += after
    peer.feed(.tick)
    try peer.confirm()
    #expect(peer.engine.matches.isEmpty != shows)
    #expect(peer.isClosed != shows)
}

@Test func silentLinksGiveUpTheirPlaceToANewPhone() throws {
    var phone = try engine(0)
    var links: [LinkID] = []
    for n in 0..<5 {
        var peer = try RawPeer(engineIsCentral: false, engine: phone, tag: Data(repeating: UInt8(n), count: 16))
        try peer.hello()
        phone = peer.engine
        links.append(peer.link)
    }
    let sixth = LinkID(id: UUID(), isCentral: false)
    var early = phone
    #expect(early.handle(.linkOpened(sixth, maxPacket: 182), at: t0 + 24) == [.close(sixth, retryAfter: 2)])
    #expect(phone.handle(.linkOpened(sixth, maxPacket: 182), at: t0 + 25) == [.close(links[0], retryAfter: 2)])
}
