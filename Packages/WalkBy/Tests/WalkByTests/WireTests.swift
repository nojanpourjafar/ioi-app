import Foundation
import WalkBy
import Testing

private let theirID = Data(repeating: 0xAB, count: 16)

private func profileBody(name: [UInt8] = Array("Zoe".utf8)) -> Data {
    Data(name)
}

// Everything the engine sends, message by message.
@Test(arguments: [true, false])
func theOnlyPersonalDataSentIsTheNameAfterBothPressed(engineIsCentral: Bool) throws {
    var peer = try RawPeer.matched(engineIsCentral: engineIsCentral)
    let id = try peer.hear()
    #expect(id.count == 17 && id.first == 6)
    #expect(!peer.hasMore)  // no name until we have identified ourselves
    try peer.say(6, theirID)
    #expect(try peer.hear() == Data([7]) + Data("Ana".utf8))
    #expect(peer.engine.matches.isEmpty)  // shown only once their name has arrived
    try peer.say(7, profileBody())
    #expect(peer.engine.matches.map(\.id) == [theirID])
    #expect(peer.engine.matches.first?.firstName == "Zoe")
    #expect(!peer.hasMore && !peer.isClosed)
}

@Test(arguments: [true, false])
func sayingNoGetsOnlyTheCheck(engineIsCentral: Bool) throws {
    var peer = try RawPeer(engineIsCentral: engineIsCentral)
    peer.feed(.press)
    try peer.hello()
    let values = try peer.check(yes: false)
    #expect(values.theirs != values.ours)
    #expect(!peer.hasMore && !peer.isClosed)
}

@Test(arguments: [true, false])
func anIdentityBeforeAMatchClosesTheLink(engineIsCentral: Bool) throws {
    var peer = try RawPeer(engineIsCentral: engineIsCentral)
    try peer.hello()
    try peer.say(6, theirID)
    #expect(peer.isClosed)
}

@Test(arguments: [true, false])
func anAllZeroKeyIsRefused(engineIsCentral: Bool) throws {
    var peer = try RawPeer(engineIsCentral: engineIsCentral)
    if engineIsCentral { _ = try peer.nextFrame() }
    peer.deliver(Data([1, 1]) + peer.tag + Data(count: 32))
    #expect(peer.isClosed && !peer.hasMore)
}

@Test func anAllZeroCheckValueIsRefused() throws {
    var peer = try RawPeer(engineIsCentral: false)
    try peer.hello()
    try peer.say(2, Data(count: 32))
    #expect(peer.isClosed && !peer.hasMore)
}

@Test func aWrongCommitmentStopsTheCentralFromOpening() throws {
    var peer = try RawPeer(engineIsCentral: true)
    peer.feed(.press)
    try peer.hello()
    _ = try peer.hear()  // OFFER
    try peer.say(3, Key().publicKey.rawRepresentation + Data(repeating: 1, count: 32))
    _ = try peer.hear()  // COMMIT
    try peer.say(5, Data(repeating: 2, count: 32))
    #expect(peer.isClosed && !peer.hasMore)
}

@Test(arguments: [true, false])
func badHellosCloseTheLink(engineIsCentral: Bool) throws {
    for frame in [Data(), Data([1, 2]) + Data(repeating: 5, count: 48), Data([1, 1]) + Data(repeating: 5, count: 47),
                  Data([1, 1]) + Data(repeating: 5, count: 49), Data([2, 1]) + Data(repeating: 5, count: 48)] {
        var peer = try RawPeer(engineIsCentral: engineIsCentral)
        peer.deliver(frame)
        #expect(peer.isClosed, "\(frame.count) bytes")
    }
}

@Test func badPacketsCloseTheLink() throws {
    for packet in [Data(), Data([2, 0]), Data([255])] {
        var peer = try RawPeer(engineIsCentral: false)
        peer.feed(.received(peer.link, packet))
        #expect(peer.isClosed)
    }
}

enum BadFrame: CaseIterable { case corrupted, truncated, replayed, short, plainHello }

@Test(arguments: BadFrame.allCases)
func aBadFrameClosesTheLink(kind: BadFrame) throws {
    var peer = try RawPeer(engineIsCentral: false)
    try peer.hello()
    var frame = try peer.seal(Data([2]) + Key().publicKey.rawRepresentation)
    switch kind {
    case .corrupted: frame[frame.startIndex + 5] ^= 1
    case .truncated: frame = frame.dropLast()
    case .replayed:
        peer.deliver(frame)
        #expect(!peer.isClosed)
    case .short: frame = Data(frame.prefix(10))
    case .plainHello: frame = peer.helloFrame
    }
    peer.deliver(frame)
    #expect(peer.isClosed)
}

@Test func anOversizedFrameClosesTheLink() throws {
    var peer = try RawPeer(engineIsCentral: false)
    try peer.hello()
    let fragment = Data([0]) + Data(repeating: 1, count: 128)
    for _ in 0..<2 { peer.feed(.received(peer.link, fragment)) }  // exactly 256 bytes
    #expect(!peer.isClosed)
    peer.feed(.received(peer.link, Data([0, 1])))
    #expect(peer.isClosed)
}

@Test func invalidNamesCloseTheLinkAndStoreNothing() throws {
    let bad: [Data] = [
        profileBody(name: []),
        profileBody(name: Array("   ".utf8)),
        profileBody(name: Array(repeating: 65, count: 97)),
        profileBody(name: [0xFF, 0xFE]),
        profileBody(name: Array("Zo\ne".utf8)),
        profileBody(name: Array("Zo\u{202E}e".utf8)),
        profileBody(name: Array("Zo\u{2028}e".utf8)),
    ]
    for body in bad {
        var peer = try RawPeer.matched(engineIsCentral: false)
        try peer.say(6, theirID)
        try peer.say(7, body)
        #expect(peer.isClosed, "\(body.count) bytes")
        #expect(peer.engine.matches.isEmpty)
    }
}

@Test func aNameBeforeTheIdentityOrTwiceClosesTheLink() throws {
    var early = try RawPeer.matched(engineIsCentral: false)
    try early.say(7, profileBody())
    #expect(early.isClosed && early.engine.matches.isEmpty)

    var twice = try RawPeer.matched(engineIsCentral: false)
    try twice.say(6, theirID)
    try twice.say(7, profileBody())
    try twice.say(7, profileBody(name: Array("Eve".utf8)))
    #expect(twice.isClosed && twice.engine.matches.map(\.firstName) == ["Zoe"])
}

@Test func aPhoneNeverMatchesItself() throws {
    var mirror = try RawPeer.matched(engineIsCentral: true)
    try mirror.say(6, mirror.hear().dropFirst())
    #expect(mirror.isClosed && !mirror.hasMore)
}

@Test func theLongestNameIsAccepted() throws {
    var peer = try RawPeer.matched(engineIsCentral: false)
    try peer.say(6, theirID)
    try peer.say(7, profileBody(name: Array(repeating: 65, count: 96)))
    #expect(peer.engine.matches.first?.firstName.count == 96)
}

// Duplicate links, with the peer's session tag chosen to be below or above ours.
@Test(arguments: [(UInt8(0x00), false), (UInt8(0xFF), true)])
func theLinkWhoseCentralHasTheLowerTagStays(tagByte: UInt8, keepsOurs: Bool) throws {
    let tag = Data(repeating: tagByte, count: 16)
    var ours = try RawPeer(engineIsCentral: true, tag: tag)
    try ours.hello()
    #expect(!ours.isClosed)
    var theirs = try RawPeer(engineIsCentral: false, engine: ours.engine, tag: tag)
    try theirs.hello()
    #expect(theirs.effects.closes == (keepsOurs ? [] : [60]))
    #expect(!theirs.isClosed)  // only the central can hang up
    if !keepsOurs { #expect(theirs.effects.contains(.close(ours.link, retryAfter: 60))) }
}

@Test func ofTwoLinksTheSameWayTheOlderStays() throws {
    var first = try RawPeer(engineIsCentral: true)
    try first.hello()
    var second = try RawPeer(engineIsCentral: true, engine: first.engine)
    try second.hello()
    #expect(second.effects.closes == [60] && second.isClosed)
}

@Test func anUnfinishedCheckTimesOut() throws {
    var peer = try RawPeer(engineIsCentral: true)
    try peer.hello()
    peer.now += 4.5
    peer.feed(.tick)
    #expect(!peer.isClosed)
    peer.now += 0.5
    peer.feed(.tick)
    #expect(peer.isClosed)
}

@Test func nothingTheUserDoesStartsACheck() throws {
    var peer = try RawPeer(engineIsCentral: true)
    try peer.hello()
    try peer.check(yes: false)
    peer.now += 3  // the next beat is due, but nothing has ticked
    let before = peer.effects.packets.count
    peer.feed(.press)
    peer.feed(.block(theirID))
    peer.feed(.setProfile(person("Ana")))
    #expect(peer.effects.packets.count == before)
    peer.feed(.rssi(peer.link, -50))
    #expect(peer.effects.packets.count == before + 1)
}

// The press takes the first phone that matches it: no to anyone else, still yes to that one after a cut link.
@Test(arguments: [true, false])
func afterAMatchThePressSaysYesOnlyToThatPhone(engineIsCentral: Bool) throws {
    let first = try RawPeer.matched(engineIsCentral: engineIsCentral)

    var other = try RawPeer(engineIsCentral: engineIsCentral, engine: first.engine, tag: Data(repeating: 1, count: 16))
    try other.hello()
    let refused = try other.check(yes: true)
    #expect(refused.theirs != refused.ours)
    #expect(!other.hasMore && !other.isClosed)

    var closed = first
    closed.feed(.linkClosed(first.link))
    var again = try RawPeer(engineIsCentral: engineIsCentral, engine: closed.engine)
    try again.hello()
    let retried = try again.check(yes: true)
    #expect(retried.theirs == retried.ours)
}
