public enum HTTPMethod: String, Sendable {
    case get = "GET", post = "POST", put = "PUT", patch = "PATCH", delete = "DELETE"

    /// Everything but GET changes something and carries an `Idempotency-Key`.
    public var isWrite: Bool { self != .get }
}
