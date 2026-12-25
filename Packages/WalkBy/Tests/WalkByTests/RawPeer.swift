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
    private var half = Data()
    private var peerHalfHash = Data()
    /// The engine's half, once it has shown it.
    private var peerHalf = Data()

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

    var helloFrame: Data { Data([1, 2]) + tag + publicKey }

    mutating func hello() throws {
        if !link.isCentral { deliver(helloFrame) }
        let theirs = try nextFrame()
        #expect(theirs.count == 50 && theirs.prefix(2) == Data([1, 2]))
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

    private func hashed(_ label: String, _ data: Data) -> Data {
        Data(SHA256.hash(data: Data(label.utf8) + data))
    }

    /// One whole check. Returns the value the engine opened, and ours.
    /// With `swapHalf` we pick our half again after seeing what the engine sent.
    @discardableResult
    mutating func check(yes: Bool, swapHalf: Bool = false) throws -> (theirs: Data, ours: Data) {
        secret = Key()
        half = Key().rawRepresentation
        let theirs: Data
        if link.isCentral {  // we are the peripheral
            let offer = try hear()
            #expect(offer.count == 65 && offer.first == 2)
            z = try x25519(secret, Data(offer.dropFirst().prefix(32)))
            peerHalfHash = Data(offer.suffix(32))
            try say(3, x25519(secret, base(yes: yes)) + hashed("WalkBy-half", half))
            let commit = try hear()
            #expect(commit.count == 33 && commit.first == 4)
            try say(5, z)
            let open = try hear()
            #expect(open.count == 65 && open.first == 5)
            theirs = Data(open.dropFirst().prefix(32))
            peerHalf = Data(open.suffix(32))
            #expect(commit.dropFirst() == hashed("WalkBy-commit", theirs))
            #expect(peerHalfHash == hashed("WalkBy-half", peerHalf))
            if swapHalf { half = Key().rawRepresentation }
        } else {
            try say(2, x25519(secret, base(yes: yes)) + hashed("WalkBy-half", half))
            let answer = try hear()
            #expect(answer.count == 65 && answer.first == 3)
            z = try x25519(secret, Data(answer.dropFirst().prefix(32)))
            peerHalfHash = Data(answer.suffix(32))
            try say(4, hashed("WalkBy-commit", z))
            let open = try hear()
            #expect(open.count == 33 && open.first == 5)
            theirs = Data(open.dropFirst())
            if swapHalf { half = Key().rawRepresentation }
            try say(5, z + half)
        }
        return (theirs, z)
    }

    /// The end of a check where both said yes: whichever of us is the peripheral shows its half.
    mutating func confirm() throws {
        if link.isCentral {
            try say(6, half)
        } else {
            let confirm = try hear()
            #expect(confirm.count == 33 && confirm.first == 6)
            peerHalf = Data(confirm.dropFirst())
            #expect(peerHalfHash == hashed("WalkBy-half", peerHalf))
        }
    }

    /// The sign as we work it out, after `confirm`.
    var sign: Data {
        let halves = link.isCentral ? peerHalf + half : half + peerHalf
        return Data(hashed("WalkBy-sign", z + halves).prefix(16))
    }

    /// Connect, press on the engine's side, and pass a check that says yes.
    static func matched(engineIsCentral: Bool) throws -> RawPeer {
        var peer = try RawPeer(engineIsCentral: engineIsCentral)
        peer.feed(.press)
        try peer.hello()
        let values = try peer.check(yes: true)
        #expect(values.theirs == values.ours)
        try peer.confirm()
        return peer
    }
}
