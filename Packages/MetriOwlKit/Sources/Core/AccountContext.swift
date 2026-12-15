import Foundation

/// Everything a screen needs to talk to the signed-in account: the API client, the cache, what the instance can do
/// and what the person may do.
public struct AccountContext: Sendable {
    public var account: Account
    public var client: APIClient
    public var cache: ResponseCache
    public var meta: Meta
    public var permissions: PermissionsMe?

    public init(account: Account, client: APIClient, cache: ResponseCache, meta: Meta, permissions: PermissionsMe?) {
        self.account = account
        self.client = client
        self.cache = cache
        self.meta = meta
        self.permissions = permissions
    }

    public func has(_ capability: Capability) -> Bool { meta.has(capability) }
}
