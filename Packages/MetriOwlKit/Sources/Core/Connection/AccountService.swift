import Foundation
import Strings

/// Signs in, keeps and ends the one account of the device (spec mobile/app-connection; design.md, decisions 6 and 7).
///
/// The service holds no UI. The app passes a closure that opens the system browser (`ASWebAuthenticationSession`)
/// and returns the callback URL, so the flow is testable without a browser.
public final class AccountService: Sendable {
    public typealias Browser = @Sendable (_ url: URL, _ callbackScheme: String) async throws -> URL

    public enum SignInResult: Equatable, Sendable {
        case signedIn(Account)
        /// Closed the browser, declined, or the workspace doesn't allow mobile apps: back to the start screen, no message.
        case cancelled
    }

    let store: any CredentialStore
    let pending: any CredentialStore
    let cache: ResponseCache
    let transport: any HTTPTransport
    let lock: FileLock
    let sleeper: any Sleeper
    let onSessionEnded: @Sendable () async -> Void

    public let sessions: SessionManager

    public init(
        store: any CredentialStore = KeychainCredentialStore(),
        pending: any CredentialStore = KeychainCredentialStore(service: "com.metriowl.app.pending-sign-out"),
        cache: ResponseCache = ResponseCache(),
        transport: any HTTPTransport = URLSessionTransport(),
        lock: FileLock = AppGroup.sessionLock,
        sleeper: any Sleeper = TaskSleeper(),
        onSessionEnded: @escaping @Sendable () async -> Void = {}
    ) {
        self.store = store
        self.pending = pending
        self.cache = cache
        self.transport = transport
        self.lock = lock
        self.sleeper = sleeper
        self.onSessionEnded = onSessionEnded
        let cacheForEnd = cache
        self.sessions = SessionManager(
            store: store, lock: lock, endpoint: { TokenEndpoint(instance: $0, transport: transport) },
            onSessionEnded: {
                // The instance ended the session (device removed, signed out elsewhere): nothing of the account stays.
                cacheForEnd.deleteAll()
                await onSessionEnded()
            })
    }

    public var currentAccount: Account? { (try? store.load())?.account }

    public func client(for account: Account) -> APIClient {
        APIClient(baseURL: account.instance, transport: transport, tokens: sessions, sleeper: sleeper)
    }

    // MARK: Sign in

    public func signIn(to instance: FoundInstance, device: DeviceInfo, browser: Browser) async throws -> SignInResult {
        if let existing = currentAccount {
            // Exactly one account: a second sign-in needs a sign-out first (spec "Genau ein Konto").
            if existing.instance == instance.address { return .signedIn(existing) }
            throw AccountError.alreadySignedIn
        }
        let request = AuthorizationRequest(instance: instance.address, device: device)
        let callback: URL
        do {
            callback = try await browser(request.url, AuthorizationRequest.callbackScheme)
        } catch {
            AppLog.auth.info("Sign-in closed")
            return .cancelled
        }
        let code: String
        switch request.parse(callback: callback) {
        case .code(let value): code = value
        case .cancelled: return .cancelled
        case .invalid: throw AccountError.invalidCallback
        }
        let tokens = try await TokenEndpoint(instance: instance.address, transport: transport)
            .exchange(code: code, verifier: request.pkce.verifier)
        let me = try await fetchSelf(instance: instance.address, accessToken: tokens.accessToken)
        let account = Account(
            instance: instance.address, tenantID: me.workspace.id, tenantName: me.workspace.name, userID: me.user.id,
            userName: me.user.displayName, role: me.user.role, isDemo: instance.meta.demo)
        try store.save(StoredSession(account: account, tokens: tokens))
        AppLog.auth.info("Signed in")
        return .signedIn(account)
    }

    func fetchSelf(instance: URL, accessToken: String) async throws -> DeviceSelf {
        let client = APIClient(baseURL: instance, transport: transport, tokens: FixedToken(token: accessToken), sleeper: sleeper)
        return try await client.data(APIRequest(.devicesSelfGet))
    }

    // MARK: Sign out

    /// Deletes everything of the account at once, then ends the session at the instance. Without a connection the
    /// end at the instance waits in the keychain until `completePendingSignOut()` reaches it (spec "Abmelden").
    public func signOut() async {
        guard let session = try? store.load() else { return }
        try? store.delete()
        cache.deleteAccount(session.account.id)
        AccountDefaults.deleteAll()
        try? pending.save(session)
        await completePendingSignOut()
    }

    /// Ends a session that was signed out locally while offline. Called at launch and when the app returns.
    public func completePendingSignOut() async {
        guard let session = try? pending.load() else { return }
        let manager = SessionManager(
            store: pending, lock: lock, endpoint: { [transport] in TokenEndpoint(instance: $0, transport: transport) })
        let client = APIClient(baseURL: session.account.instance, transport: transport, tokens: manager, sleeper: sleeper)
        do {
            try await client.perform(APIRequest(.devicesSelfSignOut))
            try? pending.delete()
            AppLog.auth.info("Signed out at the instance")
        } catch APIError.sessionEnded, APIError.notFound, APIError.forbidden {
            // Already ended there.
            try? pending.delete()
        } catch {
            AppLog.auth.notice("Sign-out at the instance postponed")
        }
    }

    /// Called when the instance answered 401 even after a refresh.
    public func endLocally() async {
        if let session = try? store.load() {
            cache.deleteAccount(session.account.id)
        }
        try? store.delete()
        AccountDefaults.deleteAll()
    }
}

public enum AccountError: Error, Equatable, Sendable {
    case alreadySignedIn
    case invalidCallback

    public var message: String {
        switch self {
        case .alreadySignedIn: L("You're already signed in. Sign out first to connect another instance.")
        case .invalidCallback: L("The sign-in couldn't be completed. Try again.")
        }
    }
}

struct FixedToken: AccessTokenProvider {
    let token: String
    func accessToken() async throws -> String { token }
    func refreshAfterRejection(of token: String) async throws -> String { throw APIError.sessionEnded }
}

/// Per-account settings in the shared defaults. Everything here is removed at sign-out.
public enum AccountDefaults {
    public static let prefix = "account."

    public static func deleteAll(in defaults: UserDefaults = AppGroup.defaults) {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            defaults.removeObject(forKey: key)
        }
    }
}
