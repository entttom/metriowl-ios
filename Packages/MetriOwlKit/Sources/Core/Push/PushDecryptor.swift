import CryptoKit
import Foundation

/// Decrypts a notification the instance encrypted for this device (RFC 8291, content coding aes128gcm, one record).
/// The relay and Apple only ever see the encrypted body; it arrives base64url-encoded in the field `e`.
public struct PushDecryptor: Sendable {
    public enum Failure: Error, Equatable {
        case malformed
        case unreadable
    }

    let privateKey: P256.KeyAgreement.PrivateKey
    let authSecret: Data

    public init(privateKey: P256.KeyAgreement.PrivateKey, authSecret: Data) {
        self.privateKey = privateKey
        self.authSecret = authSecret
    }

    public init(keys: PushKeys) throws {
        self.init(privateKey: try keys.privateKey(), authSecret: keys.authSecret)
    }

    /// The plaintext JSON of the message.
    public func decrypt(_ body: Data) throws(Failure) -> Data {
        // Header: salt (16) | record size (4) | key id length (1) | key id = sender's ephemeral public key (65).
        guard body.count > 21 else { throw .malformed }
        let bytes = [UInt8](body)
        let salt = Data(bytes[0..<16])
        let idLength = Int(bytes[20])
        guard idLength == 65, bytes.count > 21 + idLength + 16 else { throw .malformed }
        let senderPublic = Data(bytes[21..<(21 + idLength)])
        let ciphertext = Data(bytes[(21 + idLength)...])
        do {
            let sender = try P256.KeyAgreement.PublicKey(x963Representation: senderPublic)
            let shared = try privateKey.sharedSecretFromKeyAgreement(with: sender)
            let ecdh = shared.withUnsafeBytes { Data($0) }
            let devicePublic = privateKey.publicKey.x963Representation
            let keyInfo = Data("WebPush: info".utf8) + Data([0]) + devicePublic + senderPublic
            let prkKey = HKDF<SHA256>.extract(inputKeyMaterial: SymmetricKey(data: ecdh), salt: authSecret)
            let ikm = HKDF<SHA256>.expand(pseudoRandomKey: prkKey, info: keyInfo, outputByteCount: 32)
            let prk = HKDF<SHA256>.extract(inputKeyMaterial: ikm, salt: salt)
            let cek = HKDF<SHA256>.expand(
                pseudoRandomKey: prk, info: Data("Content-Encoding: aes128gcm".utf8) + Data([0]), outputByteCount: 16)
            let nonce = HKDF<SHA256>.expand(
                pseudoRandomKey: prk, info: Data("Content-Encoding: nonce".utf8) + Data([0]), outputByteCount: 12)
            let nonceBytes = nonce.withUnsafeBytes { Data($0) }
            let sealed = try AES.GCM.SealedBox(
                nonce: AES.GCM.Nonce(data: nonceBytes), ciphertext: ciphertext.dropLast(16), tag: ciphertext.suffix(16))
            let padded = try AES.GCM.open(sealed, using: cek)
            return try Self.removePadding(padded)
        } catch let failure as Failure {
            throw failure
        } catch {
            throw .unreadable
        }
    }

    /// Strips trailing zero bytes and the delimiter 0x02 of the last (only) record.
    static func removePadding(_ data: Data) throws(Failure) -> Data {
        var end = data.endIndex
        while end > data.startIndex, data[data.index(before: end)] == 0 { end = data.index(before: end) }
        guard end > data.startIndex, data[data.index(before: end)] == 2 else { throw .malformed }
        return data[data.startIndex..<data.index(before: end)]
    }
}

/// The device's key pair and auth secret for notifications. Created once per sign-in, kept in the shared keychain.
public struct PushKeys: Codable, Equatable, Sendable {
    public var privateKeyRaw: Data
    public var authSecret: Data

    public init(privateKeyRaw: Data, authSecret: Data) {
        self.privateKeyRaw = privateKeyRaw
        self.authSecret = authSecret
    }

    public static func generate() -> PushKeys {
        var secret = [UInt8](repeating: 0, count: 16)
        for index in secret.indices { secret[index] = UInt8.random(in: .min ... .max) }
        return PushKeys(privateKeyRaw: P256.KeyAgreement.PrivateKey().rawRepresentation, authSecret: Data(secret))
    }

    public func privateKey() throws -> P256.KeyAgreement.PrivateKey {
        try P256.KeyAgreement.PrivateKey(rawRepresentation: privateKeyRaw)
    }

    /// Uncompressed public point, base64url (`p256dh` of the push target).
    public var publicKeyBase64URL: String {
        get throws { Base64URL.encode(try privateKey().publicKey.x963Representation) }
    }

    public var authSecretBase64URL: String { Base64URL.encode(authSecret) }
}
