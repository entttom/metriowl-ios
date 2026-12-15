import Foundation

/// `GET /v1/devices/self`: the device session, its workspace and person, and the push details.
public struct DeviceSelf: Codable, Equatable, Sendable {
    public var id: String
    public var name: String?
    public var platform: String?
    public var appVersion: String?
    public var user: User
    public var workspace: Workspace
    public var push: Push?

    public struct User: Codable, Equatable, Sendable {
        public var id: String
        public var displayName: String
        public var role: String
    }

    public struct Workspace: Codable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var slug: String?
    }

    public struct Push: Codable, Equatable, Sendable {
        public var available: Bool
        public var relay: String?
        public var senderKey: String?
        public var target: Target?
    }

    public struct Target: Codable, Equatable, Sendable {
        public var endpoint: String?
        public var signalEndpoint: String?
        public var signalTopics: [String]?
    }
}

/// `GET /v1/permissions/me`: what this person may do right now.
public struct PermissionsMe: Codable, Equatable, Sendable {
    public var role: String
    public var effective: [String]

    public func allows(_ permission: String) -> Bool { effective.contains(permission) }

    public var canWriteReviews: Bool { allows("reviews:write") }
    public var canPublish: Bool { allows("reviews:publish") }
    public var canReadSales: Bool { allows("sales:read") }
    public var hasFinancialAccess: Bool { allows("sales:financial") }
    public var canReadSupport: Bool { allows("support:read") }
    public var canReadAnalytics: Bool { allows("analytics:read") }
    public var canReadIncidents: Bool { allows("incidents:read") }
    public var canReadUsage: Bool { allows("usage:read") }
    /// Acknowledging review anomalies (`intelligence_anomaly_acknowledge`, editors and admins).
    public var canWriteIntelligence: Bool { allows("intelligence:write") && role != "viewer" }
    /// Acknowledging sales insights (`sales_insight_acknowledge`, editors and admins).
    public var canWriteSales: Bool { allows("sales:write") && role != "viewer" }
    public var canWriteSupport: Bool { allows("support:write") }
    public var isAdmin: Bool { role == "admin" }
    /// Approving in the web needs `reviews:publish` and the admin role (docs: home summary, approvals block).
    public var canApprove: Bool { canPublish && isAdmin }
}
