import Foundation
import Strings

/// Gives the client a valid access token and a fresh one after the instance answered 401.
public protocol AccessTokenProvider: Sendable {
    func accessToken() async throws -> String
    /// Called once after a 401 with the token the instance rejected. Returns a new token or throws
    /// `APIError.sessionEnded`.
    func refreshAfterRejection(of token: String) async throws -> String
}

/// Calls the REST API of one instance (design.md, decision 8):
/// - `Accept-Language` in the app's language, so reasons from the instance read the same as the app.
/// - `Idempotency-Key` on every write; retries reuse it.
/// - waits for `Retry-After` (up to 60 s, up to three times) instead of showing an error.
/// - one silent retry after a timeout.
/// - a 401 refreshes the session once; a second 401 is `APIError.sessionEnded`.
public final class APIClient: Sendable {
    public let baseURL: URL
    let transport: any HTTPTransport
    let tokens: (any AccessTokenProvider)?
    let sleeper: any Sleeper
    let language: @Sendable () -> String

    public static let maxRetryAfter: Double = 60
    public static let maxRateLimitRetries = 3

    public init(
        baseURL: URL,
        transport: any HTTPTransport = URLSessionTransport(),
        tokens: (any AccessTokenProvider)?,
        sleeper: any Sleeper = TaskSleeper(),
        language: @escaping @Sendable () -> String = { APIClient.appLanguage }
    ) {
        self.baseURL = baseURL
        self.transport = transport
        self.tokens = tokens
        self.sleeper = sleeper
        self.language = language
    }

    /// `de` or `en`: the language the app runs in (per-app language setting, English for everything else).
    public static var appLanguage: String {
        Strings.bundle.preferredLocalizations.first.map { $0.hasPrefix("de") ? "de" : "en" } ?? "en"
    }

    /// Decodes `{"data": …}`.
    public func data<Value: Decodable>(_ request: APIRequest, as type: Value.Type = Value.self) async throws -> Value {
        let (body, _) = try await send(request)
        return try decode(DataEnvelope<Value>.self, from: body).data
    }

    /// Decodes `{"data": […], "nextCursor": …}`.
    public func page<Item: Decodable & Sendable>(_ request: APIRequest, as type: Item.Type = Item.self) async throws
        -> Page<Item>
    {
        let (body, _) = try await send(request)
        return try decode(Page<Item>.self, from: body)
    }

    /// Reads the complete directory; a partial page cannot prove that an app has been removed.
    public func appChoices() async throws -> [AppChoice] {
        var choices: [AppChoice] = []
        var cursor: String?
        var visited = Set<String>()
        repeat {
            try Task.checkCancellation()
            let page = try await self.page(
                APIRequest(.appsAppList, query: ["limit": "100", "cursor": cursor]), as: AppChoice.self)
            choices += page.data
            cursor = page.nextCursor
            if let cursor, !visited.insert(cursor).inserted { throw APIError.invalidResponse }
        } while cursor != nil
        var ids = Set<String>()
        return choices.filter { ids.insert($0.id).inserted }
    }

    /// A write whose answer the caller does not need.
    public func perform(_ request: APIRequest) async throws {
        _ = try await send(request)
    }

    func decode<Value: Decodable>(_ type: Value.Type, from body: Data) throws -> Value {
        do {
            return try JSONCoding.decoder.decode(type, from: body)
        } catch {
            AppLog.api.error("Answer could not be decoded: \(String(describing: type), privacy: .public)")
            throw APIError.invalidResponse
        }
    }

    /// Sends the request with all of the rules above and returns the raw answer of a 2xx status.
    public func send(_ request: APIRequest) async throws -> (Data, HTTPURLResponse) {
        try await send(request, passing: [])
    }

    /// Like `send`, but answers with a status in `passing` (for example 422 of the quality gate) come back instead of
    /// being thrown, so the caller can read their body.
    public func send(_ request: APIRequest, passing: Set<Int>) async throws -> (Data, HTTPURLResponse) {
        var token = try await tokens?.accessToken()
        var refreshed = false
        var rateLimitRetries = 0
        var timeoutRetried = false
        while true {
            let urlRequest = try makeURLRequest(request, token: token)
            let data: Data
            let response: HTTPURLResponse
            do {
                (data, response) = try await transport.send(urlRequest)
            } catch let error as URLError {
                if error.code == .timedOut, !timeoutRetried {
                    timeoutRetried = true
                    continue
                }
                if error.code == .cancelled { throw CancellationError() }
                throw APIError.from(urlError: error)
            } catch let error as APIError {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw APIError.unreachable
            }
            switch response.statusCode {
            case 200..<300:
                return (data, response)
            case let status where passing.contains(status):
                return (data, response)
            case 401 where tokens != nil && !refreshed:
                refreshed = true
                token = try await tokens?.refreshAfterRejection(of: token ?? "")
            case 429, 503:
                let wait = Self.retryAfter(response)
                guard response.statusCode == 429 || wait != nil, rateLimitRetries < Self.maxRateLimitRetries,
                    (wait ?? 1) <= Self.maxRetryAfter
                else { throw APIError.from(status: response.statusCode, body: data) }
                rateLimitRetries += 1
                try await sleeper.sleep(seconds: wait ?? 1)
            default:
                AppLog.api.notice(
                    "\(request.operation.rawValue, privacy: .public) answered \(response.statusCode, privacy: .public)")
                throw APIError.from(status: response.statusCode, body: data)
            }
        }
    }

    /// One request without retries and without mapping the status: for the check of an unknown address, where any
    /// answer tells something.
    public func raw(_ request: APIRequest) async throws -> (Data, HTTPURLResponse) {
        let urlRequest = try makeURLRequest(request, token: nil)
        do {
            return try await transport.send(urlRequest)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw APIError.from(urlError: error)
        } catch let error as APIError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw APIError.unreachable
        }
    }

    func makeURLRequest(_ request: APIRequest, token: String?) throws -> URLRequest {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw APIError.invalidRequest
        }
        components.percentEncodedPath = components.percentEncodedPath.trimmingSuffix("/") + (try request.resolvedPath())
        components.queryItems = request.query.isEmpty ? nil : request.query
        guard let url = components.url else { throw APIError.invalidRequest }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.operation.method.rawValue
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        urlRequest.setValue(language(), forHTTPHeaderField: "Accept-Language")
        if let token { urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let key = request.idempotencyKey { urlRequest.setValue(key, forHTTPHeaderField: "Idempotency-Key") }
        if let body = request.body {
            urlRequest.httpBody = body
            urlRequest.setValue(request.contentType, forHTTPHeaderField: "Content-Type")
        }
        return urlRequest
    }

    /// Seconds from `Retry-After` (delta seconds or an HTTP date).
    static func retryAfter(_ response: HTTPURLResponse) -> Double? {
        guard let value = response.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespaces)
        else { return nil }
        if let seconds = Double(value) { return max(0, seconds) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: value).map { max(0, $0.timeIntervalSinceNow) }
    }
}

extension String {
    func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
    }
}
