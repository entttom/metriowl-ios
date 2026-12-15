import Foundation
import Security

/// Where the device keeps its key pair for notifications. The keychain group shared with the notification extension
/// in the app; memory in tests. The private key never leaves the device (spec mobile/app-notifications).
public protocol PushKeyStore: Sendable {
    func load() -> PushKeys?
    func save(_ keys: PushKeys) throws
    func delete()
}

extension PushKeyStore {
    /// The stored keys, or new ones that are saved first.
    public func loadOrCreate() throws -> PushKeys {
        if let keys = load() { return keys }
        let keys = PushKeys.generate()
        try save(keys)
        return keys
    }
}

/// Same rules as the session: readable after the first unlock (the extension decrypts on a locked device), never in a
/// backup, shared only with the app's own extensions.
public struct KeychainPushKeyStore: PushKeyStore {
    let service: String
    let accessGroup: String?

    public init(
        service: String = "com.metriowl.app.push-keys",
        accessGroup: String? = KeychainCredentialStore.defaultAccessGroup
    ) {
        self.service = service
        self.accessGroup = accessGroup
    }

    var baseQuery: [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "current",
            kSecUseDataProtectionKeychain as String: true,
        ]
        if let accessGroup { query[kSecAttrAccessGroup as String] = accessGroup }
        return query
    }

    public func load() -> PushKeys? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(PushKeys.self, from: data)
    }

    public func save(_ keys: PushKeys) throws {
        let attributes: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(keys),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var add = baseQuery
            add.merge(attributes) { _, new in new }
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    public func delete() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

/// For tests, previews and the mock instance.
public final class MemoryPushKeyStore: PushKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: PushKeys?

    public init(_ keys: PushKeys? = nil) {
        self.keys = keys
    }

    public func load() -> PushKeys? { lock.withLock { keys } }
    public func save(_ keys: PushKeys) throws { lock.withLock { self.keys = keys } }
    public func delete() { lock.withLock { keys = nil } }
}
