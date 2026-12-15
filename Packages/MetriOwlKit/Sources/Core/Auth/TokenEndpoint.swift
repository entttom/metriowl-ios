import Foundation

/// `POST /api/oauth/token` of the instance (form-encoded): exchange of the code and refresh of the session.
public struct TokenEndpoint: Sendable {
    let instance: URL
    let transport: any HTTPTransport

    public init(instance: URL, transport: any HTTPTransport = URLSessionTransport()) {
        self.instance = instance
        self.transport = transport
    }

    public func exchange(code: String, verifier: String, now: Date = .now) async throws -> Tokens {
        try await request(
            [
                "grant_type": "authorization_code",
                "code": code,
                "code_verifier": verifier,
                "client_id": AuthorizationRequest.clientID,
                "redirect_uri": AuthorizationRequest.redirectURI,
            ], now: now)
    }

    public func refresh(_ refreshToken: String, now: Date = .now) async throws -> Tokens {
        try await request(
            [
                "grant_type": "refresh_token",
                "refresh_token": refreshToken,
                "client_id": AuthorizationRequest.clientID,
            ], now: now)
    }

    struct Answer: Decodable {
        let access_token: String
        let refresh_token: String
        let expires_in: Double?
    }

    func request(_ form: [String: String], now: Date) async throws -> Tokens {
        var components = URLComponents(url: instance, resolvingAgainstBaseURL: false)!
        components.path = components.path.trimmingSuffix("/") + "/api/oauth/token"
        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = Self.formEncode(form)
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch let error as URLError {
            throw APIError.from(urlError: error)
        }
        switch response.statusCode {
        case 200..<300:
            guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw APIError.invalidResponse }
            return Tokens(
                accessToken: answer.access_token, refreshToken: answer.refresh_token,
                accessExpiresAt: now.addingTimeInterval(answer.expires_in ?? 3600))
        case 400, 401:
            // invalid_grant: the code expired or the session ended (device removed, token reused).
            throw APIError.sessionEnded
        default:
            throw APIError.from(status: response.statusCode, body: data)
        }
    }

    static func formEncode(_ form: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = form.sorted { $0.key < $1.key }
            .map { key, value in
                "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
            }
            .joined(separator: "&")
        return Data(body.utf8)
    }
}
