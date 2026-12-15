import Foundation

/// Turns what a person typed, pasted or scanned into the address of an instance (spec mobile/app-connection,
/// "Instanz über ihre Adresse verbinden" and "Verbinden per QR-Code").
public enum InstanceAddress {
    public enum Problem: Error, Equatable, Sendable {
        case empty
        case insecure
        case invalid
    }

    /// `metriowl.example.com` → `https://metriowl.example.com`; `http://…` is refused; paths are kept (an instance may
    /// live below a path), query, fragment, user and password are not accepted.
    public static func normalize(_ input: String) -> Result<URL, Problem> {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .failure(.empty) }
        let lower = text.lowercased()
        if lower.hasPrefix("http://") { return .failure(.insecure) }
        if !lower.hasPrefix("https://") {
            if lower.contains("://") { return .failure(.invalid) }
            text = "https://" + text
        }
        guard let components = URLComponents(string: text), components.scheme?.lowercased() == "https",
            let host = components.host, !host.isEmpty, components.user == nil, components.password == nil,
            components.query == nil, components.fragment == nil,
            host.contains(".") || host == "localhost" || host.contains(":")
        else { return .failure(.invalid) }
        var clean = URLComponents()
        clean.scheme = "https"
        clean.host = host.lowercased()
        clean.port = components.port
        let path = components.path.trimmingSuffix("/")
        clean.path = path == "/" ? "" : path
        guard let url = clean.url else { return .failure(.invalid) }
        return .success(url)
    }

    /// The address from `https://metriowl.com/connect#<address>` (the part after `#`, percent-encoded once or not).
    public static func fromConnectLink(_ url: URL) -> URL? {
        guard url.scheme == "https", url.host?.lowercased() == "metriowl.com",
            url.path == "/connect" || url.path.hasPrefix("/connect/"),
            let fragment = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedFragment,
            !fragment.isEmpty
        else { return nil }
        let decoded = fragment.removingPercentEncoding ?? fragment
        guard decoded.lowercased().hasPrefix("https://") else { return nil }
        return try? normalize(decoded).get()
    }

    /// The address as people read it: host and path, no scheme.
    public static func display(_ url: URL) -> String {
        var text = url.host ?? url.absoluteString
        if let port = url.port { text += ":\(port)" }
        return text + url.path
    }
}
