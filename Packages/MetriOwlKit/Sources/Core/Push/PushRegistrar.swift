import CryptoKit
import Foundation

/// What the app remembers about notifications between launches, in the defaults shared with the extensions.
/// Everything under `account.` is removed at sign-out (`AccountDefaults.deleteAll`).
public struct PushState: @unchecked Sendable {
    let defaults: UserDefaults

    static let registrationKey = "account.push.registration"
    static let renewalKey = "account.push.needsRenewal"
    static let actionsKey = "account.push.actions"
    /// Device setting, kept across accounts: the number of open tasks on the app icon (spec "Zahl am App-Symbol").
    public static let badgeKey = "settings.notifications.badge"

    public init(defaults: UserDefaults = AppGroup.defaults) {
        self.defaults = defaults
    }

    /// Fingerprint of the last target the instance accepted (token, environment, sender key, topics).
    var registration: String? {
        get { defaults.string(forKey: Self.registrationKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.registrationKey) }
    }

    /// Set by the notification extension when it could not decrypt: the app registers again at its next start.
    public var needsRenewal: Bool {
        get { defaults.bool(forKey: Self.renewalKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.renewalKey) }
    }

    /// The actions the person may take from a notification, written by the app, read by the extension.
    public var allowedActions: Set<NotificationAction> {
        get { Set((defaults.stringArray(forKey: Self.actionsKey) ?? []).compactMap(NotificationAction.init(rawValue:))) }
        nonmutating set { defaults.set(newValue.map(\.rawValue).sorted(), forKey: Self.actionsKey) }
    }

    public var showsBadge: Bool {
        get { defaults.object(forKey: Self.badgeKey) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Self.badgeKey) }
    }

    public var isRegistered: Bool { registration != nil }

    /// Forget the target (sign-out, or the instance lost it).
    public func reset() {
        defaults.removeObject(forKey: Self.registrationKey)
    }
}

/// An action a notification can carry (design.md, decision 9).
public enum NotificationAction: String, CaseIterable, Sendable {
    case reply, markRead, claim, approve

    /// From what the person may do right now. A viewer gets no action that changes anything but the read state.
    public static func allowed(
        canWriteSupport: Bool, canReadSupport: Bool, canWriteReviews: Bool, canApprove: Bool
    ) -> Set<NotificationAction> {
        var actions: Set<NotificationAction> = []
        if canReadSupport { actions.insert(.markRead) }
        if canWriteSupport { actions.insert(.reply) }
        if canWriteReviews { actions.insert(.claim) }
        if canApprove { actions.insert(.approve) }
        return actions
    }
}

/// `POST /v1/addresses` of the push relay (docs/MOBILE.md, "Push-Relay").
public struct RelayClient: Sendable {
    public enum Kind: String, Sendable { case alert, signal }

    public enum Failure: Error, Equatable {
        /// The relay is not reachable or not set up for this platform.
        case unavailable
        case rateLimited
        case rejected(String)
    }

    let relay: URL
    let transport: any HTTPTransport

    /// Only an https relay is used; anything else from the instance is ignored.
    public init?(relay: URL, transport: any HTTPTransport) {
        guard relay.scheme == "https", relay.host() != nil else { return nil }
        self.relay = relay
        self.transport = transport
    }

    struct Body: Encodable {
        let platform = "ios"
        let kind: String
        let token: String
        let environment: String
        let app: String
        let senderKey: String
    }

    public func address(kind: Kind, token: String, environment: String, app: String, senderKey: String)
        async throws(Failure) -> URL
    {
        var request = URLRequest(url: relay.appending(path: "v1/addresses"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20
        request.httpBody = try? JSONEncoder().encode(
            Body(kind: kind.rawValue, token: token, environment: environment, app: app, senderKey: senderKey))
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch {
            throw .unavailable
        }
        struct Answer: Decodable { let url: String?; let error: String? }
        let answer = try? JSONDecoder().decode(Answer.self, from: data)
        switch response.statusCode {
        case 200, 201:
            // The address must lie below the relay that handed it out (the instance checks the same).
            guard let text = answer?.url, let url = URL(string: text), url.scheme == "https",
                url.host() == relay.host(), url.absoluteString.hasPrefix(relay.absoluteString.trimmingSuffix("/"))
            else { throw .unavailable }
            return url
        case 429: throw .rateLimited
        case 400...499: throw .rejected(answer?.error ?? "invalid_request")
        default: throw .unavailable
        }
    }
}

/// Registers this device for notifications: keys on the device, addresses at the relay, target at the instance
/// (spec mobile/app-notifications, "Gerät für Mitteilungen anmelden"; docs/MOBILE.md, "Push an Geräte").
public struct PushRegistrar: Sendable {
    public enum Outcome: Equatable, Sendable {
        case registered
        /// Same token, keys and topics as last time, and the instance still has the target.
        case unchanged
        /// The instance has no push (capability, relay or switch missing): nothing to register.
        case unavailable
        case failed
    }

    let client: APIClient
    let transport: any HTTPTransport
    let keys: any PushKeyStore
    let state: PushState
    let app: String

    public init(
        client: APIClient, transport: any HTTPTransport, keys: any PushKeyStore, state: PushState = PushState(),
        app: String = "com.metriowl.app"
    ) {
        self.client = client
        self.transport = transport
        self.keys = keys
        self.state = state
        self.app = app
    }

    struct Target: Encodable {
        let endpoint: String
        let p256dh: String
        let auth: String
        let signalEndpoint: String?
        let signalTopics: [String]?
    }

    /// `environment` is `sandbox` for development builds and `production` for TestFlight and the App Store. Signals go
    /// to the widgets' own push token (WidgetKit hands it out apart from the app's), so without one there is no signal
    /// address.
    public func register(
        deviceToken: Data, environment: String, signalTopics: [String] = [], widgetToken: Data? = nil
    ) async -> Outcome {
        let token = Self.hex(deviceToken)
        let widget = widgetToken.map(Self.hex)
        let device: DeviceSelf
        do {
            device = try await client.data(APIRequest(.devicesSelfGet))
        } catch {
            AppLog.push.notice("Device not read, registration postponed")
            return .failed
        }
        guard let push = device.push, push.available, let senderKey = push.senderKey, let relayText = push.relay,
            let relayURL = URL(string: relayText), let relay = RelayClient(relay: relayURL, transport: transport)
        else {
            return .unavailable
        }
        let topics = widget == nil ? [] : signalTopics.sorted()
        let fingerprint = Self.fingerprint(
            token: token, environment: environment, senderKey: senderKey, topics: topics + [widget ?? ""])
        if !state.needsRenewal, state.registration == fingerprint, push.target?.endpoint != nil, keys.load() != nil {
            return .unchanged
        }
        do {
            if state.needsRenewal { keys.delete() }
            let pair = try keys.loadOrCreate()
            for attempt in 1...2 {
                let alert = try await relay.address(
                    kind: .alert, token: token, environment: environment, app: app, senderKey: senderKey)
                var signal: URL?
                if let widget, !topics.isEmpty {
                    signal = try await relay.address(
                        kind: .signal, token: widget, environment: environment, app: app, senderKey: senderKey)
                }
                let target = Target(
                    endpoint: alert.absoluteString, p256dh: try pair.publicKeyBase64URL, auth: pair.authSecretBase64URL,
                    signalEndpoint: signal?.absoluteString, signalTopics: topics.isEmpty ? nil : topics)
                do {
                    try await client.perform(APIRequest(.devicesSelfPushSet, json: target))
                    state.registration = fingerprint
                    state.needsRenewal = false
                    AppLog.push.info("Push target registered")
                    return .registered
                } catch APIError.conflict where attempt == 1 {
                    // The address still belongs to another person's device: ask the relay for new ones once.
                    AppLog.push.notice("Push address taken, requesting new ones")
                    continue
                }
            }
        } catch {
            AppLog.push.notice("Push registration failed")
        }
        return .failed
    }

    /// Removes the target at the instance (the system took the permission away).
    public func unregister() async {
        try? await client.perform(APIRequest(.devicesSelfPushDelete))
        state.reset()
    }

    static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }

    static func fingerprint(token: String, environment: String, senderKey: String, topics: [String]) -> String {
        let text = ([token, environment, senderKey] + topics).joined(separator: "|")
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
