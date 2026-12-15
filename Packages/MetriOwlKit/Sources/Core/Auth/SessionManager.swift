import Foundation

/// Keeps the device session alive for one process (app, widget or notification extension).
///
/// Rules (design.md, decision 6; spec mobile/app-connection, "Angemeldet bleiben"):
/// - Tokens are always read from the shared keychain, so a refresh by another process is seen at once.
/// - Refreshing happens only under the shared file lock. Inside the lock the session is read again: if another process
///   refreshed meanwhile, its tokens are used and no second refresh goes out.
/// - The new pair is saved before it is used. The instance's grace period for a reused refresh token covers a crash
///   between the two.
/// - A refused refresh (session ended at the instance) deletes the session and reports `APIError.sessionEnded`.
public actor SessionManager: AccessTokenProvider {
    let store: any CredentialStore
    let lock: FileLock
    let endpoint: @Sendable (URL) -> TokenEndpoint
    let now: @Sendable () -> Date
    let onSessionEnded: @Sendable () async -> Void
    private var refreshing: Task<Tokens, any Error>?

    public init(
        store: any CredentialStore,
        lock: FileLock,
        endpoint: @escaping @Sendable (URL) -> TokenEndpoint = { TokenEndpoint(instance: $0) },
        now: @escaping @Sendable () -> Date = { .now },
        onSessionEnded: @escaping @Sendable () async -> Void = {}
    ) {
        self.store = store
        self.lock = lock
        self.endpoint = endpoint
        self.now = now
        self.onSessionEnded = onSessionEnded
    }

    public func currentSession() -> StoredSession? {
        try? store.load()
    }

    public func accessToken() async throws -> String {
        guard let session = try store.load() else { throw APIError.sessionEnded }
        if session.tokens.isAccessValid(at: now()) { return session.tokens.accessToken }
        return try await refresh(unless: nil).accessToken
    }

    public func refreshAfterRejection(of token: String) async throws -> String {
        try await refresh(unless: token).accessToken
    }

    /// Refreshes once for all callers of this process. `rejected` is the access token the instance refused; another
    /// valid token in the store means someone already refreshed.
    func refresh(unless rejected: String?) async throws -> Tokens {
        if let refreshing { return try await refreshing.value }
        let task = Task { try await self.refreshUnderLock(rejected: rejected) }
        refreshing = task
        defer { refreshing = nil }
        return try await task.value
    }

    private func refreshUnderLock(rejected: String?) async throws -> Tokens {
        let store = self.store
        let now = self.now
        let endpoint = self.endpoint
        let result: Result<Tokens, APIError> = try await lock.withLock {
            guard let session = try store.load() else { return .failure(.sessionEnded) }
            let tokens = session.tokens
            let someoneElseRefreshed = rejected.map { $0 != tokens.accessToken } ?? true
            if someoneElseRefreshed, tokens.isAccessValid(at: now()) { return .success(tokens) }
            do {
                let fresh = try await endpoint(session.account.instance).refresh(tokens.refreshToken, now: now())
                try store.save(StoredSession(account: session.account, tokens: fresh))
                AppLog.auth.info("Session refreshed")
                return .success(fresh)
            } catch APIError.sessionEnded {
                try? store.delete()
                return .failure(.sessionEnded)
            }
        }
        switch result {
        case .success(let tokens):
            return tokens
        case .failure(let error):
            AppLog.auth.notice("Session ended at the instance")
            await onSessionEnded()
            throw error
        }
    }
}
