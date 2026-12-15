import Foundation

/// Everything a screen needs to talk to the signed-in account: the API client, the cache, what the instance can do
/// and what the person may do.
public struct AccountContext: Sendable {
    public var account: Account
    public var client: APIClient
    public var cache: ResponseCache
    public var meta: Meta
    public var permissions: PermissionsMe?
    /// Called by a screen that got `APIError.sessionEnded`: deletes the account's data and shows the sign-in.
    public var endSession: @Sendable () async -> Void

    public init(
        account: Account, client: APIClient, cache: ResponseCache, meta: Meta, permissions: PermissionsMe?,
        endSession: @escaping @Sendable () async -> Void = {}
    ) {
        self.account = account
        self.client = client
        self.cache = cache
        self.meta = meta
        self.permissions = permissions
        self.endSession = endSession
    }

    public func has(_ capability: Capability) -> Bool { meta.has(capability) }

    /// Read rights default to the role when the permissions could not be loaded yet.
    public var canWriteReviews: Bool { permissions?.canWriteReviews ?? (account.role != "viewer") }
    public var canApprove: Bool { permissions?.canApprove ?? false }
    public var hasFinancialAccess: Bool { permissions?.hasFinancialAccess ?? false }
    public var canReadSupport: Bool { permissions?.canReadSupport ?? true }
    public var canWriteSupport: Bool { permissions?.canWriteSupport ?? (account.role != "viewer") }
}
