import Foundation
import Strings

/// Every way a call can fail, already sorted into what the person can do about it. The app never shows status codes
/// or raw answers (spec mobile/app-experience, "Fehler und Leerzustände"); `message` is the sentence it shows.
public enum APIError: Error, Equatable, Sendable {
    /// The device has no network connection.
    case offline
    /// The instance did not answer in time or could not be reached.
    case unreachable
    /// The instance's certificate could not be verified.
    case certificate
    /// The session ended at the instance (device removed, password changed, apps switched off). The app deletes the
    /// account's data and shows the sign-in.
    case sessionEnded
    /// The person may not do this (role, app access, assignment, switched-off permission).
    case forbidden(code: String, detail: String?)
    case notFound
    /// A conflict such as an idempotency clash or an address that belongs to another device.
    case conflict(code: String, detail: String?)
    /// The instance rejected the input or the action; `detail` comes in the app's language.
    case rejected(code: String, detail: String?, fields: [String: [String]])
    /// Still limited after waiting the times the instance asked for.
    case rateLimited
    case server(status: Int)
    /// The answer did not have the expected form.
    case invalidResponse
    case invalidRequest

    /// The sentence the app shows. Reasons the instance gives (403, 409, 422) are already in the app's language,
    /// because every call sends `Accept-Language`.
    public var message: String {
        switch self {
        case .offline:
            L("You're offline. Connect to the internet and try again.")
        case .unreachable:
            L("Your MetriOwl instance can't be reached right now. Try again in a moment.")
        case .certificate:
            L("The certificate of your MetriOwl instance couldn't be verified.")
        case .sessionEnded:
            L("This device was signed out. Sign in again to continue.")
        case .forbidden(_, let detail):
            detail ?? L("You don't have permission to do this.")
        case .notFound:
            L("This item no longer exists or you no longer have access to it.")
        case .conflict(_, let detail):
            detail ?? L("Someone else changed this at the same time. Reload and try again.")
        case .rejected(_, let detail, _):
            detail ?? L("Your MetriOwl instance rejected this action.")
        case .rateLimited:
            L("Your MetriOwl instance is busy. Try again in a minute.")
        case .server, .invalidResponse, .invalidRequest:
            L("Something went wrong on your MetriOwl instance. Try again later.")
        }
    }

    /// Whether offering "Try again" makes sense.
    public var isRetryable: Bool {
        switch self {
        case .offline, .unreachable, .rateLimited, .server: true
        default: false
        }
    }

    static func from(urlError: URLError) -> APIError {
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
            .offline
        case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid,
            .serverCertificateHasUnknownRoot, .clientCertificateRejected, .clientCertificateRequired,
            .secureConnectionFailed:
            .certificate
        default:
            .unreachable
        }
    }

    public static func from(status: Int, body: Data) -> APIError {
        let payload = try? JSONDecoder().decode(ErrorBody.self, from: body)
        let code = payload?.error ?? ""
        let detail = payload?.detail.flatMap { $0.isEmpty ? nil : $0 }
        switch status {
        case 401: return .sessionEnded
        case 403: return .forbidden(code: code, detail: detail)
        case 404, 410: return .notFound
        case 409: return .conflict(code: code, detail: detail)
        case 400, 413, 415, 422: return .rejected(code: code, detail: detail, fields: payload?.fields ?? [:])
        case 429: return .rateLimited
        default: return .server(status: status)
        }
    }
}

struct ErrorBody: Decodable {
    let error: String?
    let detail: String?
    let fields: [String: [String]]?

    enum CodingKeys: String, CodingKey { case error, detail, fields }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        error = try? container.decode(String.self, forKey: .error)
        detail = try? container.decode(String.self, forKey: .detail)
        if let lists = try? container.decode([String: [String]].self, forKey: .fields) {
            fields = lists
        } else if let single = try? container.decode([String: String].self, forKey: .fields) {
            fields = single.mapValues { [$0] }
        } else {
            fields = nil
        }
    }
}
