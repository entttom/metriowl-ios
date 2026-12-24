@testable import AppShell
@testable import Core
import CoreGraphics
import DesignSystem
import Foundation
import Testing

@MainActor
@Suite struct AppShellTests {
    @Test func areasInOrder() {
        #expect(AppTab.allCases == [.today, .reviews, .support, .numbers, .search])
    }

    func model(signedIn: Bool, transport: (any HTTPTransport)? = nil, now: @escaping () -> Date = { .now }) -> (AppModel, ResponseCache) {
        let root = FileManager.default.temporaryDirectory.appending(path: "app-\(UUID().uuidString)")
        let cache = ResponseCache(root: root)
        let mock = MockTransport(directory: URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Contract/mock"))
        let model = AppModel(
            store: MemoryCredentialStore(signedIn ? AppModel.mockSession() : nil), pending: MemoryCredentialStore(),
            cache: cache, transport: transport ?? mock,
            lockDefaults: UserDefaults(suiteName: "t-\(UUID().uuidString)")!, now: now)
        return (model, cache)
    }

    @Test func startsSignedOut() async {
        let (model, _) = model(signedIn: false)
        await model.start()
        guard case .signedOut(nil) = model.phase else { Issue.record("expected the start screen"); return }
    }

    @Test func signedInReadsCapabilitiesAndPermissions() async {
        let (model, cache) = model(signedIn: true)
        await model.start()
        guard case .signedIn(let context) = model.phase else { Issue.record("expected signed in"); return }
        #expect(context.account.tenantName == "Demo Workspace")
        #expect(context.has(.deviceSignIn))
        #expect(context.permissions?.hasFinancialAccess == true)
        #expect(cache.read(Meta.self, account: context.account.id, key: "meta") != nil)
    }

    @Test func connectLinkWhileSignedInChangesNothing() async {
        let (model, _) = model(signedIn: true)
        await model.start()
        await model.handle(url: URL(string: "https://metriowl.com/connect#https://other.example.com")!)
        #expect(model.alert != nil)
        guard case .signedIn = model.phase else { Issue.record("still signed in expected"); return }
    }

    @Test func connectLinkWhenSignedOutWaitsForConfirmation() async {
        let (model, _) = model(signedIn: false)
        await model.start()
        await model.handle(url: URL(string: "https://metriowl.com/connect#https://mock.metriowl.test")!)
        guard case .confirm(_, fromLink: true) = model.connect.step else { Issue.record("confirmation expected"); return }
    }

    @Test func endedSessionDeletesDataAndExplains() async {
        let (model, cache) = model(signedIn: true)
        await model.start()
        guard case .signedIn(let context) = model.phase else { Issue.record("expected signed in"); return }
        await context.endSession()
        guard case .signedOut(let notice) = model.phase else { Issue.record("expected the start screen"); return }
        #expect(notice == APIError.sessionEnded.message)
        #expect(cache.read(Meta.self, account: context.account.id, key: "meta") == nil)
        #expect(model.accounts.currentAccount == nil)
    }

    @Test func revokedFinancialAccessStripsCachedAmounts() async throws {
        let (model, cache) = model(signedIn: true, transport: StubTransport())
        let account = AppModel.mockSession().account
        let summary = try JSONCoding.decoder.decode(
            DataEnvelope<HomeSummary>.self,
            from: JSONSerialization.data(withJSONObject: ["data": (JSONSerialization.jsonObject(with: Data(contentsOf:
                URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                    .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Contract/home-summary.example.json")))
                as! [String: Any])["data"]!])).data
        cache.write(summary, account: account.id, key: "home")
        cache.write(Meta(capabilities: [.deviceSignIn]), account: account.id, key: "meta")
        await model.start()
        let stored = try #require(cache.read(HomeSummary.self, account: account.id, key: "home")?.value)
        #expect(!stored.hasAmounts)
    }

    // MARK: Launch animation (spec mobile/app-experience, "Startanimation")

    @Test func coldStartPlaysTheAnimationOnce() async {
        let (model, _) = model(signedIn: true)
        model.beginLaunch(reduceMotion: false)
        #expect(model.launchStyle == .full)
        #expect(model.launchPlayed == .full)
        model.finishLaunch()
        // A second window or the return from the background: no animation.
        model.beginLaunch(reduceMotion: false)
        #expect(model.launchStyle == nil)
    }

    @Test func theSwitchInTheSettingsTurnsTheAnimationOffAndSurvivesARestart() {
        let defaults = UserDefaults(suiteName: "t-\(UUID().uuidString)")!
        func restarted() -> AppModel {
            AppModel(
                store: MemoryCredentialStore(AppModel.mockSession()), pending: MemoryCredentialStore(),
                cache: ResponseCache(root: FileManager.default.temporaryDirectory.appending(path: "app-\(UUID().uuidString)")),
                transport: StubTransport(), lockDefaults: defaults)
        }
        let first = restarted()
        #expect(first.playsLaunchAnimation)
        first.playsLaunchAnimation = false

        let second = restarted()
        #expect(!second.playsLaunchAnimation)
        second.beginLaunch(reduceMotion: false)
        #expect(second.launchStyle == nil)
        #expect(second.launchPlayed == LaunchStyle.none)
    }

    @Test func reduceMotionFades() {
        let (model, _) = model(signedIn: true)
        model.beginLaunch(reduceMotion: true)
        #expect(model.launchStyle == .fade)
    }

    @Test func widgetLinkOpensWithoutAnimation() async {
        let (model, _) = model(signedIn: true)
        await model.handle(url: URL(string: "metriowl://open?route=reviews")!)
        model.beginLaunch(reduceMotion: false)
        #expect(model.launchStyle == nil)
        #expect(model.launchPlayed == LaunchStyle.none)
    }

    @Test func notificationArrivingDuringTheAnimationEndsIt() async {
        let (model, _) = model(signedIn: true)
        await model.start()
        model.beginLaunch(reduceMotion: false)
        #expect(model.launchStyle == .full)
        await model.handleNotificationResponse(action: AppModel.defaultAction, userInfo: [:], text: nil)
        #expect(model.launchStyle == nil)
        #expect(model.launchPlayed == LaunchStyle.none)
    }

    @Test func appLockShowsNoAnimation() {
        let (model, _) = model(signedIn: true)
        model.lock.isEnabled = true
        model.beginLaunch(reduceMotion: false)
        #expect(model.launchStyle == nil)
    }

    @Test func ringsOfTodayAreCollectedOnlyWhileTheAnimationRuns() {
        let (model, _) = model(signedIn: true)
        model.beginLaunch(reduceMotion: false)
        model.launchRing(0, circle: CGRect(x: 1, y: 2, width: 3, height: 3), fraction: nil)
        model.launchRing(0, circle: nil, fraction: 0.5)
        #expect(model.launchTargets[0] == LaunchFrame.Target(circle: CGRect(x: 1, y: 2, width: 3, height: 3), fraction: 0.5))
        #expect(model.firstContentAfter != nil)
        model.finishLaunch()
        model.launchRing(1, circle: CGRect(x: 1, y: 2, width: 3, height: 3), fraction: 0.5)
        #expect(model.launchTargets.isEmpty)
    }

    /// Spec mobile/app-home, "Aktualität": the screens reload when the count changes.
    @Test func returnAndArrivingNotificationReloadTheScreens() async {
        let (model, _) = model(signedIn: true)
        await model.start()
        let before = model.foregroundCount
        await model.returnedToForeground()
        #expect(model.foregroundCount == before + 1)
        _ = model.notificationArrived(["kind": "review.assigned"])
        #expect(model.foregroundCount == before + 2)
    }

    @Test func theAnimationDoesNotHoldBackTheStart() async {
        // The animation only covers the screen: "Today" is ready as soon as the cache is read, while it runs.
        let (model, _) = model(signedIn: true)
        model.beginLaunch(reduceMotion: false)
        await model.start()
        guard case .signedIn = model.phase else { Issue.record("expected signed in"); return }
        #expect(model.launchStyle == .full)
    }

}

@MainActor
@Suite struct AppLockTests {
    final class Clock { var now = Date(timeIntervalSince1970: 0) }

    func lock(clock: Clock, grants: Bool = true) -> AppLock {
        AppLock(defaults: UserDefaults(suiteName: "lock-\(UUID().uuidString)")!, now: { clock.now }, authenticate: { _ in grants })
    }

    @Test func locksAfterTheGracePeriod() async {
        let clock = Clock()
        let lock = lock(clock: clock)
        await lock.enable(true)
        lock.grace = .fiveMinutes
        lock.didEnterBackground()
        clock.now += 240
        lock.willEnterForeground()
        #expect(!lock.isLocked)
        lock.didEnterBackground()
        clock.now += 600
        lock.willEnterForeground()
        #expect(lock.isLocked)
        await lock.unlock()
        #expect(!lock.isLocked)
    }

    @Test func failedAuthenticationStaysLocked() async {
        let clock = Clock()
        let lock = AppLock(defaults: UserDefaults(suiteName: "lock-\(UUID().uuidString)")!, now: { clock.now }) { _ in false }
        lock.isEnabled = true
        lock.appLaunched()
        await lock.unlock()
        #expect(lock.isLocked)
    }

    @Test func turningOnNeedsAuthentication() async {
        let lock = lock(clock: Clock(), grants: false)
        await lock.enable(true)
        #expect(!lock.isEnabled)
    }

    @Test func appSwitcherShowsNoContentWhileTheLockIsOn() async {
        let clock = Clock()
        let lock = lock(clock: clock)
        #expect(!LockCover.covers(lock: lock, active: false))
        await lock.enable(true)
        #expect(!LockCover.covers(lock: lock, active: true))
        #expect(LockCover.covers(lock: lock, active: false))
        lock.appLaunched()
        #expect(LockCover.covers(lock: lock, active: true))
    }
}

/// Instance with an editor who lost financial access.
struct StubTransport: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let body = request.url?.path == "/api/v1/permissions/me"
            ? #"{"data":{"role":"editor","effective":["reviews:read","sales:read"]}}"#
            : #"{"data":{"service":"metriowl","version":"1.0.0","apiLevel":1,"capabilities":["device-sign-in"]}}"#
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

}
