import Foundation

/// The OAuth authorization of a device (docs/MOBILE.md, "Anmeldung der Geräte"): fixed client, PKCE S256, the private
/// redirect `com.metriowl.app:/oauth/callback`, resource `<instance>/api/v1`, device details as parameters.
public struct AuthorizationRequest: Sendable {
    public static let clientID = "metriowl-ios"
    public static let callbackScheme = "com.metriowl.app"
    public static let redirectURI = "com.metriowl.app:/oauth/callback"

    public let instance: URL
    public let pkce: PKCE
    public let state: String
    public let device: DeviceInfo

    public init(instance: URL, device: DeviceInfo, pkce: PKCE = PKCE(), state: String = UUID().uuidString) {
        self.instance = instance
        self.pkce = pkce
        self.state = state
        self.device = device
    }

    public var url: URL {
        var components = URLComponents(url: instance, resolvingAgainstBaseURL: false)!
        components.path = components.path.trimmingSuffix("/") + "/oauth/authorize"
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: Self.clientID),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "resource", value: instance.absoluteString.trimmingSuffix("/") + "/api/v1"),
            URLQueryItem(name: "device_name", value: device.name),
            URLQueryItem(name: "device_platform", value: device.platform),
            URLQueryItem(name: "device_model", value: device.model),
            URLQueryItem(name: "app_version", value: device.appVersion),
            URLQueryItem(name: "os_version", value: device.osVersion),
            URLQueryItem(name: "locale", value: device.locale),
        ]
        return components.url!
    }

    public enum CallbackResult: Equatable, Sendable {
        case code(String)
        /// The person declined, closed the page or the workspace does not allow apps: back to the start, no error.
        case cancelled
        case invalid
    }

    /// Reads the redirect `com.metriowl.app:/oauth/callback?code=…&state=…`.
    public func parse(callback: URL) -> CallbackResult {
        guard callback.scheme == Self.callbackScheme,
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems
        else { return .invalid }
        let value = { (name: String) in items.first { $0.name == name }?.value }
        guard value("state") == state else { return .invalid }
        if value("error") != nil { return .cancelled }
        guard let code = value("code"), !code.isEmpty else { return .invalid }
        return .code(code)
    }
}
