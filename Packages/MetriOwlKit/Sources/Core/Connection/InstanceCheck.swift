import Foundation
import Strings

/// What the start screen learns about an address before sign-in (spec mobile/app-connection, "Instanz über ihre
/// Adresse verbinden" and "Instanzen ohne Unterstützung für die App").
public struct FoundInstance: Equatable, Sendable {
    public var address: URL
    public var meta: Meta

    public init(address: URL, meta: Meta) {
        self.address = address
        self.meta = meta
    }

    /// The address without `https://`, as people typed it.
    public var display: String { InstanceAddress.display(address) }
}

public enum InstanceProblem: Error, Equatable, Sendable {
    case empty
    case insecure
    case invalid
    case notMetriOwl
    case tooOld(version: String?)
    case unreachable
    case offline
    case certificate

    public var message: String {
        switch self {
        case .empty: L("Enter the address of your MetriOwl instance.")
        case .insecure: L("Your MetriOwl instance must be reachable over https.")
        case .invalid: L("This isn't a valid address. Enter it like metriowl.example.com.")
        case .notMetriOwl: L("No MetriOwl was found at this address.")
        case .tooOld(let version):
            if let version {
                L("This instance runs MetriOwl %@ and doesn't support the app yet. Update it to version %@ or later.",
                  version, Meta.minimumServerVersion)
            } else {
                L("This instance doesn't support the app yet. Update it to MetriOwl %@ or later.", Meta.minimumServerVersion)
            }
        case .unreachable: L("This address can't be reached. Check it and try again.")
        case .offline: APIError.offline.message
        case .certificate: APIError.certificate.message
        }
    }

    /// Whether "Try again" makes sense.
    public var isRetryable: Bool {
        switch self {
        case .unreachable, .offline, .certificate: true
        default: false
        }
    }
}

/// Reads `GET /api/v1/meta` of an address without credentials.
public struct InstanceCheck: Sendable {
    let transport: any HTTPTransport

    public init(transport: any HTTPTransport = URLSessionTransport()) {
        self.transport = transport
    }

    public func check(_ text: String) async -> Result<FoundInstance, InstanceProblem> {
        switch InstanceAddress.normalize(text) {
        case .failure(.empty): return .failure(.empty)
        case .failure(.insecure): return .failure(.insecure)
        case .failure(.invalid): return .failure(.invalid)
        case .success(let address): return await check(address: address)
        }
    }

    public func check(address: URL) async -> Result<FoundInstance, InstanceProblem> {
        let client = APIClient(baseURL: address, transport: transport, tokens: nil)
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await client.raw(APIRequest(.metaGet))
        } catch APIError.offline {
            return .failure(.offline)
        } catch APIError.certificate {
            return .failure(.certificate)
        } catch {
            return .failure(.unreachable)
        }
        return Self.evaluate(status: response.statusCode, body: data, address: address)
    }

    static func evaluate(status: Int, body: Data, address: URL) -> Result<FoundInstance, InstanceProblem> {
        if status == 200 {
            let meta = (try? JSONCoding.decoder.decode(DataEnvelope<Meta>.self, from: body).data)
                ?? (try? JSONCoding.decoder.decode(Meta.self, from: body))
            guard let meta, meta.service == nil || meta.service == "metriowl" else { return .failure(.notMetriOwl) }
            guard meta.has(.deviceSignIn) else { return .failure(.tooOld(version: meta.version)) }
            return .success(FoundInstance(address: address, meta: meta))
        }
        // An older MetriOwl answers unknown API paths with its JSON error format; anything else is another service.
        if status == 404, let error = try? JSONCoding.decoder.decode(ErrorBody.self, from: body), error.error == "not_found" {
            return .failure(.tooOld(version: nil))
        }
        if status >= 500 { return .failure(.unreachable) }
        return .failure(.notMetriOwl)
    }
}
