import Foundation

/// Answers API calls from the recorded demo answers in `Contract/mock` (server repository: `docs/mobile/mock`).
///
/// Used by the UI tests and previews: the app runs against it when it is started with the environment variable
/// `METRIOWL_MOCK_DIR` (paths on the Mac, separated by `:`, which the simulator can read). It never ships data of its own.
/// Variants: `METRIOWL_MOCK_VARIANTS=reviews_queue_list:empty,home_summary_get:en` picks
/// `reviews_queue_list.empty.json` instead of `reviews_queue_list.json`.
/// An instance that does not answer: `METRIOWL_MOCK_UNREACHABLE=reviews_queue,sales_` fails every operation whose name
/// starts with one of the prefixes as if the host could not be reached.
public final class MockTransport: HTTPTransport, @unchecked Sendable {
    public static let instance = URL(string: "https://mock.metriowl.test")!

    let directories: [URL]
    let variants: [String: String]
    var unreachable: [String] = []
    let lock = NSLock()
    private var log: [String] = []

    public convenience init(directory: URL, variants: [String: String] = [:]) {
        self.init(directories: [directory], variants: variants)
    }

    /// Several folders: the first that has a file wins (synthetic variants of the UI tests before the recordings).
    public init(directories: [URL], variants: [String: String] = [:]) {
        self.directories = directories
        self.variants = variants
    }

    /// From the process environment, or nil when the app runs normally.
    public static func fromEnvironment(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> MockTransport? {
        guard let path = environment["METRIOWL_MOCK_DIR"], !path.isEmpty else { return nil }
        let variants = (environment["METRIOWL_MOCK_VARIANTS"] ?? "").split(separator: ",").reduce(into: [String: String]()) {
            let parts = $1.split(separator: ":", maxSplits: 1).map(String.init)
            if parts.count == 2 { $0[parts[0]] = parts[1] }
        }
        let transport = MockTransport(
            directories: path.split(separator: ":").map { URL(filePath: String($0)) }, variants: variants)
        transport.unreachable = (environment["METRIOWL_MOCK_UNREACHABLE"] ?? "").split(separator: ",").map(String.init)
        return transport
    }

    public var operations: [String] { lock.withLock { log } }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        if url.path.hasSuffix("/api/oauth/token") {
            let body = #"{"access_token":"mock-access","refresh_token":"mock-refresh","expires_in":3600,"token_type":"Bearer"}"#
            return (Data(body.utf8), Self.response(url, 200))
        }
        if url.path == "/v1/addresses", let host = url.host() {
            // The push relay (docs/MOBILE.md, "POST /v1/addresses"): a fresh address below the relay each time.
            lock.withLock { log.append("relay_addresses") }
            let address = "v1.k0.mock-\(UUID().uuidString.lowercased())"
            let body = #"{"address":"\#(address)","url":"https://\#(host)/v1/push/\#(address)"}"#
            return (Data(body.utf8), Self.response(url, 201))
        }
        guard let operation = Self.operation(method: request.httpMethod ?? "GET", path: url.path) else {
            return (Data(#"{"error":"not_found"}"#.utf8), Self.response(url, 404))
        }
        lock.withLock { log.append(operation.rawValue) }
        if unreachable.contains(where: { operation.rawValue.hasPrefix($0) }) { throw URLError(.cannotConnectToHost) }
        var name = operation.rawValue
        if let variant = variants[name] { name += ".\(variant)" }
        guard let data = directories.lazy.compactMap({ try? Data(contentsOf: $0.appending(path: "\(name).json")) }).first,
            let file = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let status = file["status"] as? Int
        else {
            // Not recorded: an empty success, so screens show their empty state.
            let empty = operation.method.isWrite ? #"{"data":{}}"# : #"{"data":[],"nextCursor":null}"#
            return (Data(empty.utf8), Self.response(url, 200))
        }
        let response = file["response"] ?? [String: Any]()
        let body = (try? JSONSerialization.data(withJSONObject: response, options: [.fragmentsAllowed])) ?? Data()
        return (body, Self.response(url, status))
    }

    static func response(_ url: URL, _ status: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
    }

    /// The operation whose method and path template match, preferring templates with fewer placeholders.
    static func operation(method: String, path: String) -> Operation? {
        guard let range = path.range(of: "/api/v1/") else { return nil }
        let segments = path[range.upperBound...].split(separator: "/").map(String.init)
        let candidates = Operation.allCases.filter { operation in
            guard operation.method.rawValue == method else { return false }
            let template = operation.path.split(separator: "/").dropFirst().map(String.init)
            guard template.count == segments.count else { return false }
            return zip(template, segments).allSatisfy { $0.hasPrefix(":") || $0 == $1 }
        }
        return candidates.min { $0.path.filter { $0 == ":" }.count < $1.path.filter { $0 == ":" }.count }
    }
}
