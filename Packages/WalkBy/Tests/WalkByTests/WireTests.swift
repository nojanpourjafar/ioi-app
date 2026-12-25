#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation
import WalkBy
import Testing

// Everything the engine sends after both pressed: one confirmation with its half, and only as the peripheral.
@Test(arguments: [true, false])
func aMatchSendsNothingAboutAnyone(engineIsCentral: Bool) throws {
    var peer = try RawPeer(engineIsCentral: engineIsCentral)
    peer.feed(.press)
    try peer.hello()
    try peer.check(yes: true)
    if engineIsCentral {
        #expect(!peer.hasMore && peer.engine.matches.isEmpty)  // not before the other phone is sure
    }
    try peer.confirm()
    #expect(peer.engine.matches.map(\.id) == [peer.sign])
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
func aConfirmationBeforeAMatchClosesTheLink(engineIsCentral: Bool) throws {
    var peer = try RawPeer(engineIsCentral: engineIsCentral)
    try peer.hello()
    try peer.say(6, Data(repeating: 1, count: 32))
    #expect(peer.isClosed)
}

@Test(arguments: [true, false])
func anAllZeroKeyIsRefused(engineIsCentral: Bool) throws {
    var peer = try RawPeer(engineIsCentral: engineIsCentral)
    if engineIsCentral { _ = try peer.nextFrame() }
    peer.deliver(Data([1, 2]) + peer.tag + Data(count: 32))
    #expect(peer.isClosed && !peer.hasMore)
}

@Test func anAllZeroCheckValueIsRefused() throws {
    var peer = try RawPeer(engineIsCentral: false)
    try peer.hello()
    try peer.say(2, Data(count: 32) + Data(repeating: 1, count: 32))
    #expect(peer.isClosed && !peer.hasMore)
}

@Test func anOpeningThatDoesNotFitTheCommitmentClosesTheLink() throws {
    var peer = try RawPeer(engineIsCentral: false)
    try peer.hello()
    try peer.say(2, Key().publicKey.rawRepresentation + Data(repeating: 1, count: 32))
    _ = try peer.hear()  // ANSWER
    try peer.say(4, Data(repeating: 1, count: 32))
    _ = try peer.hear()  // OPEN
    try peer.say(5, Data(repeating: 2, count: 64))
    #expect(peer.isClosed && !peer.hasMore)
}

@Test(arguments: [true, false])
func aPeerThatPicksItsHalfAfterSeeingOursIsRefused(engineIsCentral: Bool) throws {
    var peer = try RawPeer(engineIsCentral: engineIsCentral)
    peer.feed(.press)
    try peer.hello()
    try peer.check(yes: true, swapHalf: true)
    // A central's half is in its opening, a peripheral's in its confirmation.
    if engineIsCentral { try peer.confirm() }
    #expect(peer.isClosed && !peer.hasMore && peer.engine.matches.isEmpty)
}

// A peripheral sees the sign before it confirms, so it could keep quiet until it likes one.
@Test func aCentralStopsSayingYesAfterTwoUnconfirmedChecks() throws {
    var peer = try RawPeer(engineIsCentral: true)
    peer.feed(.press)
    for attempt in 1...3 {
        try peer.hello()
        let values = try peer.check(yes: true)
        #expect((values.theirs == values.ours) == (attempt < 3), "attempt \(attempt)")
        peer.feed(.linkClosed(peer.link))
        if attempt < 3 { peer = try RawPeer(engineIsCentral: true, engine: peer.engine) }
    }
    #expect(peer.engine.matches.isEmpty)
}

@Test(arguments: [true, false])
func badHellosCloseTheLink(engineIsCentral: Bool) throws {
    // The second is the greeting of a build on the previous wire version.
    for frame in [Data(), Data([1, 1]) + Data(repeating: 5, count: 48), Data([1, 2]) + Data(repeating: 5, count: 47),
                  Data([1, 2]) + Data(repeating: 5, count: 49), Data([2, 2]) + Data(repeating: 5, count: 48)] {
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
    var frame = try peer.seal(Data([2]) + Key().publicKey.rawRepresentation + Data(repeating: 1, count: 32))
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

@Test(arguments: [true, false])
func aConfirmationNobodyAskedForClosesTheLink(engineIsCentral: Bool) throws {
    // A second one to a central, any to a peripheral.
    var peer = try RawPeer.matched(engineIsCentral: engineIsCentral)
    try peer.say(6, Data(repeating: 1, count: 32))
    #expect(peer.isClosed && peer.engine.matches.count == 1)
}

@Test func aPhoneNeverMatchesItself() throws {
    var mirror = try RawPeer(engineIsCentral: true)
    mirror.deliver(try mirror.nextFrame())  // our own HELLO, played back
    #expect(mirror.isClosed && !mirror.hasMore)
}

@Test func theSessionTagChangesOnATimerEvenWhileConnected() throws {
    var first = try RawPeer(engineIsCentral: true)
    let before = try first.nextFrame().dropFirst(2).prefix(16)
    // Our side answers, so no check of its own is left waiting to time out.
    var peer = try RawPeer(engineIsCentral: false)
    try peer.hello()
    peer.now += 899
    peer.feed(.tick)
    #expect(!peer.isClosed)
    peer.now += 1
    peer.feed(.tick)
    #expect(peer.effects.closes == [2])
    var after = try RawPeer(engineIsCentral: true, engine: peer.engine)
    #expect(try after.nextFrame().dropFirst(2).prefix(16) != before)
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
    peer.feed(.setProfile(adult))
    #expect(peer.effects.packets.count == before)
    peer.feed(.rssi(peer.link, -50))
    #expect(peer.effects.packets.count == before + 1)
}

// The press takes the first phone that says yes to it: no to anyone else, still yes to that one if the link
// is cut before it confirmed.
@Test func aPressThatSaidYesSaysItAgainOnlyToThatPhone() throws {
    var first = try RawPeer(engineIsCentral: true)
    first.feed(.press)
    try first.hello()
    try first.check(yes: true)

    var other = try RawPeer(engineIsCentral: true, engine: first.engine, tag: Data(repeating: 1, count: 16))
    try other.hello()
    let refused = try other.check(yes: true)
    #expect(refused.theirs != refused.ours)
    #expect(!other.hasMore && !other.isClosed)

    var closed = first
    closed.feed(.linkClosed(first.link))
    var again = try RawPeer(engineIsCentral: true, engine: closed.engine)
    try again.hello()
    let retried = try again.check(yes: true)
    #expect(retried.theirs == retried.ours)
}
