import Foundation

/// A cached answer and when it came from the instance.
public struct Cached<Value: Sendable>: Sendable {
    public var value: Value
    public var fetchedAt: Date

    public init(value: Value, fetchedAt: Date) {
        self.value = value
        self.fetchedAt = fetchedAt
    }
}

/// Lists and details on disk, per account (design.md, decisions 7, 8 and 14):
/// - one folder per account id, so signing out deletes exactly that account's data;
/// - excluded from backups and protected until the first unlock (widgets and the notification extension read it on a
///   locked device);
/// - read first, then the network replaces it.
public final class ResponseCache: Sendable {
    let root: URL
    let now: @Sendable () -> Date

    public init(root: URL = AppGroup.containerURL.appendingPathComponent("Library/Caches/MetriOwl", isDirectory: true),
                now: @escaping @Sendable () -> Date = { .now }) {
        self.root = root
        self.now = now
    }

    struct Entry: Codable {
        let fetchedAt: Date
        let body: Data
    }

    func folder(_ account: String) -> URL {
        root.appendingPathComponent("accounts", isDirectory: true).appendingPathComponent(account, isDirectory: true)
    }

    func file(_ account: String, _ key: String) -> URL {
        let safe = key.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? String($0) : "_" }.joined()
        return folder(account).appendingPathComponent(safe + ".json")
    }

    public func read<Value: Codable & Sendable>(_ type: Value.Type, account: String, key: String) -> Cached<Value>? {
        guard let data = try? Data(contentsOf: file(account, key)),
            let entry = try? JSONDecoder().decode(Entry.self, from: data),
            let value = try? JSONCoding.decoder.decode(Value.self, from: entry.body)
        else { return nil }
        return Cached(value: value, fetchedAt: entry.fetchedAt)
    }

    public func write<Value: Codable & Sendable>(_ value: Value, account: String, key: String, at date: Date? = nil) {
        do {
            var folder = folder(account)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? folder.setResourceValues(values)
            let entry = Entry(fetchedAt: date ?? now(), body: try JSONCoding.encoder.encode(value))
            let target = file(account, key)
            try JSONEncoder().encode(entry).write(
                to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            AppLog.cache.error("Cache write failed")
        }
    }

    public func remove(account: String, key: String) {
        try? FileManager.default.removeItem(at: file(account, key))
    }

    /// Deletes everything of one account (sign-out, session ended).
    public func deleteAccount(_ account: String) {
        try? FileManager.default.removeItem(at: folder(account))
    }

    /// Deletes every account's data.
    public func deleteAll() {
        try? FileManager.default.removeItem(at: root.appendingPathComponent("accounts", isDirectory: true))
    }

    /// After financial access was revoked: the start page keeps its counts but loses every amount. Cached sales answers
    /// and unredacted Numbers snapshots are deleted. The app keeps separately redacted Numbers copies.
    public func stripAmounts(account: String) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder(account), includingPropertiesForKeys: nil)) ?? []
        for url in files {
            let key = url.deletingPathExtension().lastPathComponent
            if key.hasPrefix("sales") || (key.hasPrefix("metrics-") && !key.hasPrefix("metrics-redacted-")) {
                try? FileManager.default.removeItem(at: url)
            } else if key.hasPrefix("home"), let cached = read(HomeSummary.self, account: account, key: key) {
                write(cached.value.withoutAmounts(), account: account, key: key, at: cached.fetchedAt)
            }
        }
    }

    public func isExcludedFromBackup(account: String) -> Bool {
        (try? folder(account).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) ?? false
    }
}
