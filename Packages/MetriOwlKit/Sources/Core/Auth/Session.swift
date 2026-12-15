import CryptoKit
import Foundation

/// The one account of version 1.0 (design.md, decision 7): instance, workspace, person. Everything on the device
/// carries `id`, so more accounts can come later without changing how data is stored.
public struct Account: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var instance: URL
    public var tenantID: String
    public var tenantName: String
    public var userID: String
    public var userName: String
    public var role: String
    public var isDemo: Bool

    public init(
        instance: URL, tenantID: String, tenantName: String, userID: String, userName: String, role: String,
        isDemo: Bool
    ) {
        self.id = Account.makeID(instance: instance, tenantID: tenantID, userID: userID)
        self.instance = instance
        self.tenantID = tenantID
        self.tenantName = tenantName
        self.userID = userID
        self.userName = userName
        self.role = role
        self.isDemo = isDemo
    }

    /// A stable id that names no person or instance (hash of instance, workspace and person).
    public static func makeID(instance: URL, tenantID: String, userID: String) -> String {
        let digest = SHA256.hash(data: Data("\(instance.absoluteString)|\(tenantID)|\(userID)".utf8))
        return digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}

/// Access and refresh token of the device session.
public struct Tokens: Codable, Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    public var accessExpiresAt: Date

    public init(accessToken: String, refreshToken: String, accessExpiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.accessExpiresAt = accessExpiresAt
    }

    /// Valid for at least another minute.
    public func isAccessValid(at now: Date = .now) -> Bool {
        accessExpiresAt.timeIntervalSince(now) > 60
    }
}

/// What lies in the keychain: the account and its tokens, in one item so neither exists without the other.
public struct StoredSession: Codable, Equatable, Sendable {
    public var account: Account
    public var tokens: Tokens

    public init(account: Account, tokens: Tokens) {
        self.account = account
        self.tokens = tokens
    }
}
