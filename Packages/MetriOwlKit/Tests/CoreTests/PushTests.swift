@testable import Core
import CryptoKit
import Foundation
import Testing

/// Task 10.3: the decryption against every vector the server generated (Contract/push-vectors.json).
@Suite struct PushVectorTests {
    struct File: Decodable {
        struct Device: Decodable { let privateKey: String; let authSecret: String; let publicKey: String }
        struct Vector: Decodable { let name: String; let type: String; let urgency: String; let body: String; let plaintext: String }
        struct Unreadable: Decodable { let name: String; let body: String }
        let device: Device
        let vectors: [Vector]
        let unreadable: [Unreadable]
    }

    func load() throws -> (File, PushDecryptor) {
        let file = try JSONDecoder().decode(File.self, from: Repo.data("Contract/push-vectors.json"))
        let key = try P256.KeyAgreement.PrivateKey(rawRepresentation: #require(Base64URL.decode(file.device.privateKey)))
        #expect(Base64URL.encode(key.publicKey.x963Representation) == file.device.publicKey)
        return (file, PushDecryptor(privateKey: key, authSecret: try #require(Base64URL.decode(file.device.authSecret))))
    }

    @Test func everyVectorDecrypts() throws {
        let (file, decryptor) = try load()
        #expect(file.vectors.count >= 15)
        for vector in file.vectors {
            let plain = try decryptor.decrypt(#require(Base64URL.decode(vector.body)))
            #expect(String(decoding: plain, as: UTF8.self) == vector.plaintext, "\(vector.name)")
            let payload = try PushPayload.decode(plain)
            #expect(payload.type == vector.type)
            #expect(payload.urgency.rawValue == vector.urgency, "\(vector.name)")
            #expect(payload.v == 1)
        }
    }

    @Test func unreadableVectorsFail() throws {
        let (file, decryptor) = try load()
        for vector in file.unreadable {
            #expect(throws: PushDecryptor.Failure.self) {
                try decryptor.decrypt(#require(Base64URL.decode(vector.body)))
            }
        }
    }

    @Test func withheldSalesAlertHasNoAmount() throws {
        let (file, decryptor) = try load()
        let vector = try #require(file.vectors.first { $0.name == "sales_alert_without_financial_access" })
        let payload = try PushPayload.decode(decryptor.decrypt(#require(Base64URL.decode(vector.body))))
        #expect(payload.body?.isEmpty ?? true)
        #expect(!payload.title.contains("€"))
    }

    @Test func garbageIsMalformed() throws {
        let (_, decryptor) = try load()
        #expect(throws: PushDecryptor.Failure.malformed) { try decryptor.decrypt(Data([1, 2, 3])) }
    }

    @Test func generatedKeysRoundTrip() throws {
        let keys = PushKeys.generate()
        #expect(keys.authSecret.count == 16)
        #expect(try Base64URL.decode(keys.publicKeyBase64URL)?.count == 65)
    }
}
