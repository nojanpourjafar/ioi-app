#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation
import WalkBy
import Testing

typealias Key = Curve25519.KeyAgreement.PrivateKey

/// The other end of a link, written from the wire format alone, so the tests can read every
/// message the engine sends and say anything back.
struct RawPeer {
    var engine: Engine
    var now = t0
    let link: LinkID
    var tag = Data(repeating: 0, count: 16)
    let key = Key()
    var effects: [Engine.Effect] = []
    private var engineKey = Data()
    private var sendKey = SymmetricKey(size: .bits256)
    private var receiveKey = SymmetricKey(size: .bits256)
    private var sent: UInt64 = 0
    private var received: UInt64 = 0
    private var read = 0
    private var secret = Key()
    private var z = Data()
    private var peerCommit = Data()

    /// `engineIsCentral` is the engine's role; we take the other one.
    init(engineIsCentral: Bool, engine phone: Engine? = nil, tag: Data? = nil) throws {
        engine = try phone ?? WalkByTests.engine(0)
        link = LinkID(id: UUID(), isCentral: engineIsCentral)
        if let tag { self.tag = tag }
        feed(.linkOpened(link, maxPacket: 182))
        if engineIsCentral { feed(.rssi(link, -50)) }
    }

    var isClosed: Bool { effects.contains { if case .close(link, _) = $0 { true } else { false } } }

    mutating func feed(_ event: Engine.Event) {
        effects += engine.handle(event, at: now)
    }

    /// One frame in one packet.
    mutating func deliver(_ frame: Data) {
        feed(.received(link, Data([1]) + frame))
    }

    /// The next whole frame the engine sent on this link.
    mutating func nextFrame() throws -> Data {
        var frame = Data()
        let packets = effects.compactMap { if case .send(link, let data) = $0 { data } else { nil } }
        while true {
            let packet = try #require(read < packets.count ? packets[read] : nil, "the engine sent nothing more")
            #expect(packet.count <= 182)
            read += 1
            frame += packet.dropFirst()
            if packet.first == 1 { return frame }
        }
    }

    var hasMore: Bool { effects.compactMap { if case .send(link, let data) = $0 { data } else { nil } }.count > read }

    private var publicKey: Data { key.publicKey.rawRepresentation }
    private var centralKey: Data { link.isCentral ? engineKey : publicKey }
    private var peripheralKey: Data { link.isCentral ? publicKey : engineKey }

    var helloFrame: Data { Data([1, 1]) + tag + publicKey }

    mutating func hello() throws {
        if !link.isCentral { deliver(helloFrame) }
        let theirs = try nextFrame()
        #expect(theirs.count == 50 && theirs.prefix(2) == Data([1, 1]))
        engineKey = Data(theirs.suffix(32))
        let shared = try key.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: engineKey))
        let salt = centralKey + peripheralKey
        func derive(_ info: String) -> SymmetricKey {
            shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: salt, sharedInfo: Data(info.utf8), outputByteCount: 32)
        }
        sendKey = derive(link.isCentral ? "WalkBy p2c" : "WalkBy c2p")
        receiveKey = derive(link.isCentral ? "WalkBy c2p" : "WalkBy p2c")
        if link.isCentral { deliver(helloFrame) }
    }

    private func nonce(_ counter: UInt64) throws -> ChaChaPoly.Nonce {
        try ChaChaPoly.Nonce(data: Data(count: 4) + withUnsafeBytes(of: counter.bigEndian) { Data($0) })
    }

    mutating func seal(_ plain: Data) throws -> Data {
        let box = try ChaChaPoly.seal(plain, using: sendKey, nonce: nonce(sent))
        sent += 1
        return box.ciphertext + box.tag
    }

    mutating func say(_ type: UInt8, _ body: Data) throws {
        deliver(try seal(Data([type]) + body))
    }

    mutating func hear() throws -> Data {
        let frame = try nextFrame()
        let box = try ChaChaPoly.SealedBox(
            nonce: nonce(received), ciphertext: frame.dropLast(16), tag: frame.suffix(16))
        received += 1
        return try ChaChaPoly.open(box, using: receiveKey)
    }

    private func x25519(_ secret: Key, _ point: Data) throws -> Data {
        try secret.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: point)).withUnsafeBytes { Data($0) }
    }

    private func base(yes: Bool) throws -> Data {
        guard yes else { return Key().publicKey.rawRepresentation }
        let scalar = Data(SHA256.hash(data: Data("WalkBy-yes".utf8) + centralKey + peripheralKey))
        return try Key(rawRepresentation: scalar).publicKey.rawRepresentation
    }

    private func commitment(role: UInt8, _ z: Data) -> Data {
        Data(SHA256.hash(data: Data("WalkBy-commit".utf8) + Data([role]) + z))
    }

    /// One whole check. Returns the value the engine opened, and ours.
    @discardableResult
    mutating func check(yes: Bool) throws -> (theirs: Data, ours: Data) {
        secret = Key()
        let theirs: Data
        if link.isCentral {  // we are the peripheral
            let offer = try hear()
            #expect(offer.count == 33 && offer.first == 2)
            z = try x25519(secret, Data(offer.dropFirst()))
            try say(3, x25519(secret, base(yes: yes)) + commitment(role: 1, z))
            let commit = try hear()
            #expect(commit.count == 33 && commit.first == 4)
            try say(5, z)
            let open = try hear()
            #expect(open.count == 33 && open.first == 5)
            theirs = Data(open.dropFirst())
            #expect(commit.dropFirst() == commitment(role: 0, theirs))
        } else {
            try say(2, x25519(secret, base(yes: yes)))
            let answer = try hear()
            #expect(answer.count == 65 && answer.first == 3)
            z = try x25519(secret, Data(answer.dropFirst().prefix(32)))
            try say(4, commitment(role: 0, z))
            let open = try hear()
            #expect(open.count == 33 && open.first == 5)
            theirs = Data(open.dropFirst())
            #expect(answer.suffix(32) == commitment(role: 1, theirs))
            try say(5, z)
        }
        return (theirs, z)
    }

    /// Connect, press on the engine's side, and pass a check that says yes.
    static func matched(engineIsCentral: Bool) throws -> RawPeer {
        var peer = try RawPeer(engineIsCentral: engineIsCentral)
        peer.feed(.press)
        try peer.hello()
        let values = try peer.check(yes: true)
        #expect(values.theirs == values.ours)
        // Whichever of us is the peripheral confirms.
        if engineIsCentral { try peer.say(6, Data()) } else { #expect(try peer.hear() == Data([6])) }
        return peer
    }
}
