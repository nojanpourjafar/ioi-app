#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

typealias PrivateKey = Curve25519.KeyAgreement.PrivateKey
typealias PublicKey = Curve25519.KeyAgreement.PublicKey

/// Byte formats and the cryptography of one link.
enum Wire {
    struct Bad: Error {}

    /// The longest frame is well under this.
    static let maxFrame = 256
    static let version: UInt8 = 2
    enum Kind {
        static let hello: UInt8 = 1, offer: UInt8 = 2, answer: UInt8 = 3, commit: UInt8 = 4
        static let open: UInt8 = 5, confirm: UInt8 = 6
    }

    /// Each packet is a flag (1 = last) and a fragment of the frame.
    static func packets(_ frame: Data, maxPacket: Int) -> [Data] {
        let size = maxPacket - 1
        return stride(from: 0, to: frame.count, by: size).map { start in
            let fragment = frame.dropFirst(start).prefix(size)
            return Data([start + size >= frame.count ? 1 : 0]) + fragment
        }
    }

    static func x25519(_ secret: PrivateKey, _ point: Data) throws -> Data {
        let shared = try secret.sharedSecretFromKeyAgreement(with: PublicKey(rawRepresentation: point))
        let bytes = shared.withUnsafeBytes { Data($0) }
        guard bytes.contains(where: { $0 != 0 }) else { throw Bad() }
        return bytes
    }

    static func commitment(_ z: Data) -> Data {
        Data(SHA256.hash(data: Data("WalkBy-commit".utf8) + z))
    }

    static func halfHash(_ half: Data) -> Data {
        Data(SHA256.hash(data: Data("WalkBy-half".utf8) + half))
    }

    /// What a match is made of: the value both phones opened, which a listener never sees, and a half from each.
    static func sign(_ z: Data, central: Data, peripheral: Data) -> Data {
        Data(SHA256.hash(data: Data("WalkBy-sign".utf8) + z + central + peripheral).prefix(16))
    }
}

/// The encrypted channel that exists once both HELLOs have crossed.
struct Channel {
    let peerTag: Data
    /// The base both phones use for "yes" on this link.
    let yesBase: Data
    private let sendKey: SymmetricKey
    private let receiveKey: SymmetricKey
    private var sent: UInt64 = 0
    private var received: UInt64 = 0

    init(own: PrivateKey, peerKey: Data, peerTag: Data, isCentral: Bool) throws {
        let shared = try own.sharedSecretFromKeyAgreement(with: PublicKey(rawRepresentation: peerKey))
        guard shared.withUnsafeBytes({ $0.contains { $0 != 0 } }) else { throw Wire.Bad() }
        let mine = own.publicKey.rawRepresentation
        let keys = isCentral ? mine + peerKey : peerKey + mine
        func derive(_ info: String) -> SymmetricKey {
            shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: keys, sharedInfo: Data(info.utf8), outputByteCount: 32)
        }
        let toPeripheral = derive("WalkBy c2p"), toCentral = derive("WalkBy p2c")
        sendKey = isCentral ? toPeripheral : toCentral
        receiveKey = isCentral ? toCentral : toPeripheral
        self.peerTag = peerTag
        let scalar = Data(SHA256.hash(data: Data("WalkBy-yes".utf8) + keys))
        yesBase = try PrivateKey(rawRepresentation: scalar).publicKey.rawRepresentation
    }

    mutating func seal(_ plain: Data) throws -> Data {
        let box = try ChaChaPoly.seal(plain, using: sendKey, nonce: Self.nonce(sent))
        sent += 1
        return box.ciphertext + box.tag
    }

    /// Fails on anything altered, out of order or sent twice.
    mutating func open(_ frame: Data) throws -> Data {
        guard frame.count > 16 else { throw Wire.Bad() }
        let box = try ChaChaPoly.SealedBox(
            nonce: Self.nonce(received), ciphertext: frame.dropLast(16), tag: frame.suffix(16))
        let plain = try ChaChaPoly.open(box, using: receiveKey)
        received += 1
        return plain
    }

    private static func nonce(_ counter: UInt64) throws -> ChaChaPoly.Nonce {
        try ChaChaPoly.Nonce(data: Data(count: 4) + withUnsafeBytes(of: counter.bigEndian) { Data($0) })
    }
}
