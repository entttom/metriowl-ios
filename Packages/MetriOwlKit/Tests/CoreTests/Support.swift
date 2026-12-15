@testable import Core
import Foundation

/// Files of the repository (`Contract/…`), read from the source tree. Simulator tests can read the host's files.
enum Repo {
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    static func data(_ path: String) throws -> Data {
        try Data(contentsOf: root.appending(path: path))
    }
}

/// A transport that answers from a script and records what was sent.
final class ScriptedTransport: HTTPTransport, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest, Int) throws -> (Int, [String: String], Data)
    private let lock = NSLock()
    private var handler: Handler
    private(set) var requests: [URLRequest] = []

    init(_ handler: @escaping Handler) {
        self.handler = handler
    }

    var count: Int { lock.withLock { requests.count } }
    var sent: [URLRequest] { lock.withLock { requests } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let index = lock.withLock { () -> Int in
            requests.append(request)
            return requests.count - 1
        }
        let (status, headers, body) = try handler(request, index)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        return (body, response)
    }

    static func json(_ text: String) -> Data { Data(text.utf8) }
}

final class RecordingSleeper: Sleeper, @unchecked Sendable {
    private let lock = NSLock()
    private var waits: [Double] = []
    var recorded: [Double] { lock.withLock { waits } }

    func sleep(seconds: Double) async throws {
        lock.withLock { waits.append(seconds) }
    }
}

struct FixedTokens: AccessTokenProvider {
    var token = "at-1"
    var refreshed = "at-2"
    func accessToken() async throws -> String { token }
    func refreshAfterRejection(of token: String) async throws -> String { refreshed }
}
