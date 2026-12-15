import Core
import Foundation
import LocalAuthentication
import Observation
import Strings

/// Face ID, Touch ID or the device passcode before content shows (spec mobile/app-connection, "App-Sperre").
@MainActor
@Observable
public final class AppLock {
    public enum Grace: Int, CaseIterable, Identifiable, Sendable {
        case immediately = 0
        case oneMinute = 60
        case fiveMinutes = 300
        case fifteenMinutes = 900
        case oneHour = 3600

        public var id: Int { rawValue }

        public var title: String {
            switch self {
            case .immediately: L("Immediately")
            case .oneMinute: L("After 1 minute")
            case .fiveMinutes: L("After 5 minutes")
            case .fifteenMinutes: L("After 15 minutes")
            case .oneHour: L("After 1 hour")
            }
        }
    }

    static let enabledKey = AccountDefaults.prefix + "lock.enabled"
    static let graceKey = AccountDefaults.prefix + "lock.grace"

    public private(set) var isLocked = false
    public private(set) var isUnlocking = false
    let defaults: UserDefaults
    let now: () -> Date
    let authenticate: @MainActor (String) async -> Bool
    private var leftAt: Date?

    public init(
        defaults: UserDefaults,
        now: @escaping () -> Date = { .now },
        authenticate: @escaping @MainActor (String) async -> Bool = AppLock.deviceOwnerAuthentication
    ) {
        self.defaults = defaults
        self.now = now
        self.authenticate = authenticate
    }

    public var isEnabled: Bool {
        get { access(keyPath: \.isEnabled); return defaults.bool(forKey: Self.enabledKey) }
        set {
            withMutation(keyPath: \.isEnabled) { defaults.set(newValue, forKey: Self.enabledKey) }
        }
    }

    public var grace: Grace {
        get {
            access(keyPath: \.grace)
            return Grace(rawValue: defaults.integer(forKey: Self.graceKey)) ?? .immediately
        }
        set {
            withMutation(keyPath: \.grace) { defaults.set(newValue.rawValue, forKey: Self.graceKey) }
        }
    }

    /// Whether the device can lock at all (passcode set).
    public static var isAvailable: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    public func appLaunched() {
        if isEnabled { isLocked = true }
    }

    public func didEnterBackground() {
        leftAt = now()
    }

    public func willEnterForeground() {
        guard isEnabled, let leftAt else { return }
        if now().timeIntervalSince(leftAt) >= TimeInterval(grace.rawValue) { isLocked = true }
        self.leftAt = nil
    }

    /// Turning the lock on asks for authentication first, so nobody locks themselves out.
    public func enable(_ on: Bool) async {
        if on {
            guard await authenticate(L("Turn on the app lock")) else { return }
        }
        isEnabled = on
        if !on { isLocked = false }
    }

    public func unlock() async {
        guard isLocked, !isUnlocking else { return }
        isUnlocking = true
        defer { isUnlocking = false }
        if await authenticate(L("Unlock MetriOwl")) { isLocked = false }
    }

    /// Biometrics with the device passcode as fallback (`.deviceOwnerAuthentication`).
    public static func deviceOwnerAuthentication(_ reason: String) async -> Bool {
        let context = LAContext()
        context.localizedFallbackTitle = L("Use Passcode")
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }
}
