import Core
import Foundation
import MetriOwl

/// Usage of the app itself, reported to the maker's MetriOwl instance, never to the team's (spec mobile/app-experience,
/// "Nutzungsanalyse der App"; design.md, decision 17). The events are `UsageEvent`: fixed names without properties.
/// Where the maker's instance and its app key come from: the app's Info.plist (`MetriOwlTelemetryKey`,
/// `MetriOwlTelemetryHost`). Without both the app reports nothing and offers no "Help and Feedback".
public struct TelemetryConfiguration: Equatable, Sendable {
    public var appKey: String
    public var host: URL

    public init?(appKey: String?, host: String?) {
        guard let appKey, !appKey.isEmpty, let host, let url = URL(string: host), url.scheme == "https" else { return nil }
        self.appKey = appKey
        self.host = url
    }

    public init?(bundle: Bundle = .main) {
        self.init(
            appKey: bundle.object(forInfoDictionaryKey: "MetriOwlTelemetryKey") as? String,
            host: bundle.object(forInfoDictionaryKey: "MetriOwlTelemetryHost") as? String)
    }
}

/// The switch in the settings, on by default (scenario "Abschalten").
public enum TelemetrySettings {
    static let key = "settings.telemetry.enabled"

    public static func isEnabled(_ defaults: UserDefaults = AppGroup.defaults) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }

    public static func setEnabled(_ value: Bool, _ defaults: UserDefaults = AppGroup.defaults) {
        defaults.set(value, forKey: key)
    }
}

/// Sends what the switch allows. The SDK is started once with the maker's instance; every event passes the switch.
public final class Telemetry: Sendable {
    public static let shared = Telemetry()

    let configuration: TelemetryConfiguration?
    nonisolated(unsafe) let defaults: UserDefaults
    let send: @Sendable (String) -> Void

    public init(
        configuration: TelemetryConfiguration? = TelemetryConfiguration(), defaults: UserDefaults = AppGroup.defaults,
        send: (@Sendable (String) -> Void)? = nil
    ) {
        self.configuration = configuration
        self.defaults = defaults
        self.send = send ?? { MetriOwl.shared.trackEvent($0) }
    }

    /// Help and Feedback needs the maker's instance.
    public var isAvailable: Bool { configuration != nil }

    /// Starts the SDK once, at launch. The installation id stays on the device: events count sessions only.
    public func start() {
        guard let configuration else { return }
        connect()
        MetriOwl.shared.initialize(
            appKey: configuration.appKey,
            with: InitOptions(host: configuration.host.absoluteString, sendsInstallationId: false))
    }

    /// Connects `Usage.record` of all areas to this client.
    public func connect() {
        Usage.connect { [self] in track($0) }
    }

    public func track(_ event: UsageEvent) {
        guard configuration != nil, TelemetrySettings.isEnabled(defaults) else { return }
        send(event.rawValue)
    }
}
