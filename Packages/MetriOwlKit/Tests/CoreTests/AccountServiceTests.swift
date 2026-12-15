@testable import Core
import Foundation
import Testing

/// Tasks 5.1, 5.3, 5.5 and 5.7 with scripted answers (spec mobile/app-connection).
@Suite struct InstanceCheckTests {
    let address = URL(string: "https://app.example.com")!

    func check(_ status: Int, _ body: String) -> Result<FoundInstance, InstanceProblem> {
        InstanceCheck.evaluate(status: status, body: Data(body.utf8), address: address)
    }

    @Test func metriOwlWithDeviceSignIn() throws {
        let found = try check(200, #"{"data":{"service":"metriowl","version":"1.2.0","apiLevel":2,"capabilities":["device-sign-in"],"demo":false}}"#).get()
        #expect(found.meta.version == "1.2.0")
        #expect(found.display == "app.example.com")
    }

    @Test func anotherService() {
        #expect(check(200, #"{"name":"nextcloud"}"#) == .failure(.notMetriOwl))
        #expect(check(200, "<html>") == .failure(.notMetriOwl))
        #expect(check(404, "<html>Not Found</html>") == .failure(.notMetriOwl))
        #expect(check(200, #"{"data":{"service":"other","version":"1","apiLevel":1,"capabilities":["device-sign-in"]}}"#) == .failure(.notMetriOwl))
    }

    @Test func tooOld() {
        #expect(check(200, #"{"data":{"service":"metriowl","version":"0.9.0","apiLevel":1,"capabilities":[]}}"#) == .failure(.tooOld(version: "0.9.0")))
        #expect(check(404, #"{"error":"not_found"}"#) == .failure(.tooOld(version: nil)))
        #expect(InstanceProblem.tooOld(version: nil).message.contains(Meta.minimumServerVersion))
    }

    @Test func newerAPILevelAndUnknownCapabilitiesAreFine() throws {
        let found = try check(200, #"{"data":{"service":"metriowl","version":"9.0.0","apiLevel":99,"capabilities":["device-sign-in","hover-cars"]}}"#).get()
        #expect(found.meta.apiLevel == 99)
    }

    @Test func networkProblems() async {
        let offline = InstanceCheck(transport: ScriptedTransport { _, _ in throw URLError(.notConnectedToInternet) })
        #expect(await offline.check("app.example.com") == .failure(.offline))
        let certificate = InstanceCheck(transport: ScriptedTransport { _, _ in throw URLError(.serverCertificateUntrusted) })
        #expect(await certificate.check("app.example.com") == .failure(.certificate))
        let down = InstanceCheck(transport: ScriptedTransport { _, _ in throw URLError(.cannotFindHost) })
        #expect(await down.check("app.example.com") == .failure(.unreachable))
        #expect(InstanceProblem.unreachable.isRetryable)
    }

    @Test func httpIsRefusedWithoutARequest() async {
        let transport = ScriptedTransport { _, _ in Issue.record("no request expected"); return (200, [:], Data()) }
        #expect(await InstanceCheck(transport: transport).check("http://app.example.com") == .failure(.insecure))
        #expect(transport.count == 0)
    }

    @Test func checksMetaWithoutCredentials() async throws {
        let transport = ScriptedTransport { _, _ in
            (200, [:], Data(#"{"data":{"service":"metriowl","version":"1.0.0","apiLevel":1,"capabilities":["device-sign-in"]}}"#.utf8))
        }
        _ = try await InstanceCheck(transport: transport).check("app.example.com").get()
        let request = try #require(transport.sent.first)
        #expect(request.url?.absoluteString == "https://app.example.com/api/v1/meta")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }
}

@Suite struct AccountServiceTests {
    let instance = FoundInstance(
        address: URL(string: "https://app.example.com")!, meta: Meta(capabilities: [.deviceSignIn], demo: false))
    let device = DeviceInfo(name: "iPhone", model: "iPhone18,1", appVersion: "1.0", osVersion: "iOS 26.1", locale: "en")

    static let selfBody = #"{"data":{"id":"d1","user":{"id":"u1","displayName":"Alex","role":"editor"},"workspace":{"id":"t1","name":"Team"}}}"#

    func service(_ transport: ScriptedTransport, store: MemoryCredentialStore = MemoryCredentialStore(),
                 pending: MemoryCredentialStore = MemoryCredentialStore(), cache: ResponseCache? = nil) -> AccountService {
        AccountService(
            store: store, pending: pending,
            cache: cache ?? ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "c-\(UUID().uuidString)")),
            transport: transport, lock: FileLock(url: FileManager.default.temporaryDirectory.appending(path: "l-\(UUID().uuidString)")),
            sleeper: RecordingSleeper())
    }

    func signInTransport() -> ScriptedTransport {
        ScriptedTransport { request, _ in
            switch request.url?.path {
            case "/api/oauth/token":
                (200, [:], Data(#"{"access_token":"at","refresh_token":"rt","expires_in":3600}"#.utf8))
            case "/api/v1/devices/self":
                (200, [:], Data(Self.selfBody.utf8))
            default:
                (404, [:], Data())
            }
        }
    }

    @Test func signsInAndStoresOneSession() async throws {
        let store = MemoryCredentialStore()
        let transport = signInTransport()
        let service = service(transport, store: store)
        let result = try await service.signIn(to: instance, device: device) { url, scheme in
            #expect(scheme == "com.metriowl.app")
            let state = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "state" }!.value!
            return URL(string: "com.metriowl.app:/oauth/callback?code=c1&state=\(state)")!
        }
        guard case .signedIn(let account) = result else { Issue.record("not signed in"); return }
        #expect(account.tenantName == "Team")
        #expect(account.userName == "Alex")
        #expect(account.role == "editor")
        #expect(try store.load()?.tokens.refreshToken == "rt")
        let me = try #require(transport.sent.last)
        #expect(me.value(forHTTPHeaderField: "Authorization") == "Bearer at")
    }

    @Test func closingTheBrowserStoresNothing() async throws {
        let store = MemoryCredentialStore()
        let transport = signInTransport()
        let result = try await service(transport, store: store).signIn(to: instance, device: device) { _, _ in
            throw CancellationError()
        }
        #expect(result == .cancelled)
        #expect(try store.load() == nil)
        #expect(transport.count == 0)
    }

    @Test func declinedIsCancelled() async throws {
        let result = try await service(signInTransport()).signIn(to: instance, device: device) { url, _ in
            let state = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "state" }!.value!
            return URL(string: "com.metriowl.app:/oauth/callback?error=access_denied&state=\(state)")!
        }
        #expect(result == .cancelled)
    }

    @Test func exactlyOneAccount() async throws {
        let other = StoredSession(
            account: Account(instance: URL(string: "https://other.example.com")!, tenantID: "t", tenantName: "T", userID: "u",
                             userName: "U", role: "admin", isDemo: false),
            tokens: Tokens(accessToken: "a", refreshToken: "r", accessExpiresAt: .distantFuture))
        let service = service(signInTransport(), store: MemoryCredentialStore(other))
        await #expect(throws: AccountError.alreadySignedIn) {
            try await service.signIn(to: instance, device: device) { _, _ in Issue.record("no browser"); throw CancellationError() }
        }
    }

    @Test func signOutDeletesAtOnceAndEndsTheSessionAtTheInstance() async throws {
        let session = StoredSession(
            account: Account(instance: instance.address, tenantID: "t1", tenantName: "Team", userID: "u1", userName: "Alex",
                             role: "editor", isDemo: false),
            tokens: Tokens(accessToken: "at", refreshToken: "rt", accessExpiresAt: .distantFuture))
        let store = MemoryCredentialStore(session)
        let pending = MemoryCredentialStore()
        let cache = ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "c-\(UUID().uuidString)"))
        cache.write(Meta(capabilities: []), account: session.account.id, key: "meta")
        let transport = ScriptedTransport { _, _ in (204, [:], Data()) }
        await service(transport, store: store, pending: pending, cache: cache).signOut()
        #expect(try store.load() == nil)
        #expect(try pending.load() == nil)
        #expect(cache.read(Meta.self, account: session.account.id, key: "meta") == nil)
        let request = try #require(transport.sent.first)
        #expect(request.httpMethod == "DELETE")
        #expect(request.url?.path == "/api/v1/devices/self")
    }

    @Test func signOutOfflineFinishesLater() async throws {
        let session = StoredSession(
            account: Account(instance: instance.address, tenantID: "t1", tenantName: "Team", userID: "u1", userName: "Alex",
                             role: "editor", isDemo: false),
            tokens: Tokens(accessToken: "at", refreshToken: "rt", accessExpiresAt: .distantFuture))
        let store = MemoryCredentialStore(session)
        let pending = MemoryCredentialStore()
        let online = Flag()
        let transport = ScriptedTransport { _, _ in
            guard online.isSet else { throw URLError(.notConnectedToInternet) }
            return (204, [:], Data())
        }
        let service = service(transport, store: store, pending: pending)
        await service.signOut()
        #expect(try store.load() == nil)
        #expect(try pending.load() != nil)
        online.set()
        await service.completePendingSignOut()
        #expect(try pending.load() == nil)
        #expect(transport.sent.last?.httpMethod == "DELETE")
    }
}

@Suite struct MockTransportTests {
    @Test func findsOperationsByMethodAndPath() {
        #expect(MockTransport.operation(method: "GET", path: "/api/v1/meta") == .metaGet)
        #expect(MockTransport.operation(method: "GET", path: "/api/v1/devices/self") == .devicesSelfGet)
        #expect(MockTransport.operation(method: "DELETE", path: "/api/v1/devices/self") == .devicesSelfSignOut)
        #expect(MockTransport.operation(method: "GET", path: "/api/v1/reviews/abc") == .reviewsReviewGet)
        #expect(MockTransport.operation(method: "GET", path: "/api/v1/nothing/here/at/all") == nil)
    }

    @Test func servesRecordedAnswers() async throws {
        let mock = MockTransport(directory: Repo.root.appending(path: "Contract/mock"))
        let client = APIClient(baseURL: MockTransport.instance, transport: mock, tokens: FixedTokens())
        let summary: HomeSummary = try await client.data(APIRequest(.homeSummaryGet))
        #expect(summary.reviews != nil)
        let me: DeviceSelf = try await client.data(APIRequest(.devicesSelfGet))
        #expect(me.workspace.name == "Demo Workspace")
    }

    @Test func everyRecordedFileNamesAKnownOperation() throws {
        let files = try FileManager.default.contentsOfDirectory(atPath: Repo.root.appending(path: "Contract/mock").path)
        for file in files where file.hasSuffix(".json") {
            let operation = String(file.split(separator: ".")[0])
            #expect(Operation(rawValue: operation) != nil, "\(file)")
        }
    }
}
