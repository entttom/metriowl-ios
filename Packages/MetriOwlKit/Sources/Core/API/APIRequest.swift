import Foundation

/// One call of an API operation.
public struct APIRequest: Sendable {
    public var operation: Operation
    public var pathParameters: [String: String]
    public var query: [URLQueryItem]
    public var body: Data?
    /// Sent with every write. Created once per request, so a retry after a timeout or `Retry-After` reuses it and the
    /// instance answers with the first result instead of doing the action twice (docs/API.md, "Wiederholbare Anlage").
    public var idempotencyKey: String?
    /// Type of `body`: JSON unless the operation takes raw bytes (an image upload).
    public var contentType = "application/json"

    public init(
        _ operation: Operation,
        path: [String: String] = [:],
        query: [String: String?] = [:],
        body: Data? = nil
    ) {
        self.operation = operation
        self.pathParameters = path
        self.query = query.compactMap { key, value in value.map { URLQueryItem(name: key, value: $0) } }
            .sorted { $0.name < $1.name }
        self.body = body
        self.idempotencyKey = operation.method.isWrite ? UUID().uuidString : nil
    }

    public init(_ operation: Operation, path: [String: String] = [:], query: [String: String?] = [:], json: some Encodable)
        throws
    {
        self.init(operation, path: path, query: query, body: try JSONCoding.encoder.encode(json))
    }

    /// Raw bytes of the given type as the body (for example `image/jpeg`).
    public init(_ operation: Operation, path: [String: String] = [:], bytes: Data, contentType: String) {
        self.init(operation, path: path, body: bytes)
        self.contentType = contentType
    }

    /// The path with its `:name` placeholders filled in, below `/api`.
    public func resolvedPath() throws -> String {
        var parts: [String] = []
        for segment in operation.path.split(separator: "/", omittingEmptySubsequences: false) {
            if segment.hasPrefix(":") {
                let name = String(segment.dropFirst())
                guard let value = pathParameters[name],
                    let escaped = value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(["/"]))
                else { throw APIError.invalidRequest }
                parts.append(escaped)
            } else {
                parts.append(String(segment))
            }
        }
        return "/api" + parts.joined(separator: "/")
    }
}
