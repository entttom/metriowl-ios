@testable import Core
import Foundation
import Testing

/// Task 5.4: two processes refresh at the same moment; spec mobile/app-connection, "Angemeldet bleiben".
@Suite struct SessionManagerTests {
    let instance = URL(string: "https://app.example.com")!

    func session(access: String = "at-old", refresh: String = "rt-old", expires: Date) -> StoredSession {
        StoredSession(
            account: Account(instance: instance, tenantID: "t", tenantName: "Team", userID: "u", userName: "Alex", role: "editor", isDemo: false),
            tokens: Tokens(accessToken: access, refreshToken: refresh, accessExpiresAt: expires))
    }

    func lock() -> FileLock {
        FileLock(url: FileManager.default.temporaryDirectory.appending(path: "metriowl-test-\(UUID().uuidString).lock"))
    }

    @Test func validTokenNeedsNoRefresh() async throws {
        let store = MemoryCredentialStore(session(expires: .now.addingTimeInterval(1800)))
        let transport = ScriptedTransport { _, _ in Issue.record("no refresh expected"); return (500, [:], Data()) }
        let manager = SessionManager(store: store, lock: lock(), endpoint: { TokenEndpoint(instance: $0, transport: transport) })
        #expect(try await manager.accessToken() == "at-old")
    }

    @Test func twoProcessesRefreshOnce() async throws {
        let store = MemoryCredentialStore(session(expires: .now.addingTimeInterval(-10)))
        let shared = lock()
        let transport = ScriptedTransport { request, _ in
            Thread.sleep(forTimeInterval: 0.2)
            let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            #expect(body.contains("refresh_token=rt-old"))
            return (200, [:], ScriptedTransport.json(#"{"access_token":"at-new","refresh_token":"rt-new","expires_in":3600}"#))
        }
        // Two managers with the same store and lock file behave like the app and the widget extension.
        let app = SessionManager(store: store, lock: shared, endpoint: { TokenEndpoint(instance: $0, transport: transport) })
        let widget = SessionManager(store: store, lock: FileLock(url: shared.url), endpoint: { TokenEndpoint(instance: $0, transport: transport) })
        async let first = app.accessToken()
        async let second = widget.accessToken()
        let tokens = try await [first, second]
        #expect(tokens == ["at-new", "at-new"])
        #expect(transport.count == 1)
        #expect(try store.load()?.tokens.refreshToken == "rt-new")
    }

    @Test func manyCallersInOneProcessShareOneRefresh() async throws {
        let store = MemoryCredentialStore(session(expires: .now.addingTimeInterval(-10)))
        let transport = ScriptedTransport { _, _ in
            Thread.sleep(forTimeInterval: 0.1)
            return (200, [:], ScriptedTransport.json(#"{"access_token":"at-new","refresh_token":"rt-new","expires_in":3600}"#))
        }
        let manager = SessionManager(store: store, lock: lock(), endpoint: { TokenEndpoint(instance: $0, transport: transport) })
        let results = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<5 { group.addTask { try await manager.accessToken() } }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        #expect(Set(results) == ["at-new"])
        #expect(transport.count == 1)
    }

    @Test func rejectedTokenAfterOtherProcessRefreshedUsesTheNewOne() async throws {
        // Another process already stored at-new; this process still held at-old and got a 401.
        let store = MemoryCredentialStore(session(access: "at-new", refresh: "rt-new", expires: .now.addingTimeInterval(3000)))
        let transport = ScriptedTransport { _, _ in Issue.record("no refresh expected"); return (500, [:], Data()) }
        let manager = SessionManager(store: store, lock: lock(), endpoint: { TokenEndpoint(instance: $0, transport: transport) })
        #expect(try await manager.refreshAfterRejection(of: "at-old") == "at-new")
    }

    @Test func endedSessionDeletesCredentials() async throws {
        let store = MemoryCredentialStore(session(expires: .now.addingTimeInterval(-10)))
        let transport = ScriptedTransport { _, _ in (400, [:], ScriptedTransport.json(#"{"error":"invalid_grant"}"#)) }
        let ended = Flag()
        let manager = SessionManager(store: store, lock: lock(), endpoint: { TokenEndpoint(instance: $0, transport: transport) },
                                     onSessionEnded: { ended.set() })
        await #expect(throws: APIError.sessionEnded) { try await manager.accessToken() }
        #expect(try store.load() == nil)
        #expect(ended.isSet)
    }

    @Test func accountIDNamesNoOne() {
        let id = Account.makeID(instance: instance, tenantID: "tenant-1", userID: "user-1")
        #expect(id.count == 24)
        #expect(!id.contains("example"))
    }
}

final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}
