import Foundation

/// `GET /api/v1/meta`: what an instance is and can do (spec mobile/server-compatibility).
public struct Meta: Codable, Equatable, Sendable {
    public var service: String?
    public var version: String
    public var apiLevel: Int
    public var capabilities: Set<Capability>
    public var demo: Bool
    public var push: Push?
    public var supportImages: SupportImages?

    public struct Push: Codable, Equatable, Sendable {
        public var relay: String?
    }

    public struct SupportImages: Codable, Equatable, Sendable {
        public var formats: [String]
        public var maxBytes: Int
        public var maxImagesPerReply: Int

        public init(formats: [String], maxBytes: Int, maxImagesPerReply: Int) {
            self.formats = formats
            self.maxBytes = maxBytes
            self.maxImagesPerReply = maxImagesPerReply
        }
    }

    public init(
        service: String? = "metriowl", version: String = "1.0.0", apiLevel: Int = 1, capabilities: Set<Capability>,
        demo: Bool = false, push: Push? = nil, supportImages: SupportImages? = nil
    ) {
        self.service = service
        self.version = version
        self.apiLevel = apiLevel
        self.capabilities = capabilities
        self.demo = demo
        self.push = push
        self.supportImages = supportImages
    }

    enum CodingKeys: String, CodingKey {
        case service, version, apiLevel, capabilities, demo, push, supportImages
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        service = try container.decodeIfPresent(String.self, forKey: .service)
        version = try container.decodeIfPresent(String.self, forKey: .version) ?? "0"
        apiLevel = try container.decode(Int.self, forKey: .apiLevel)
        // Unknown names are kept as raw values and ignored by the app (a newer server must not disturb it).
        let names = try container.decodeIfPresent([String].self, forKey: .capabilities) ?? []
        capabilities = Set(names.map { Capability(rawValue: $0) })
        demo = try container.decodeIfPresent(Bool.self, forKey: .demo) ?? false
        push = try container.decodeIfPresent(Push.self, forKey: .push)
        supportImages = try container.decodeIfPresent(SupportImages.self, forKey: .supportImages)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(service, forKey: .service)
        try container.encode(version, forKey: .version)
        try container.encode(apiLevel, forKey: .apiLevel)
        try container.encode(capabilities.map(\.rawValue).sorted(), forKey: .capabilities)
        try container.encode(demo, forKey: .demo)
        try container.encodeIfPresent(push, forKey: .push)
        try container.encodeIfPresent(supportImages, forKey: .supportImages)
    }

    public func has(_ capability: Capability) -> Bool { capabilities.contains(capability) }

    /// The image limits for support replies, or nil when the instance takes no images.
    public var imageLimits: SupportImages? {
        guard has(.supportReplyImages) else { return nil }
        return supportImages
            ?? SupportImages(formats: ["image/jpeg", "image/png"], maxBytes: 8_000_000, maxImagesPerReply: 5)
    }

    /// The oldest server version that signs in devices (stage 1 of the mobile plan).
    public static let minimumServerVersion = "1.0.0"
}

/// A named capability of an instance. Unknown names are allowed and simply unused.
public struct Capability: RawRepresentable, Hashable, Codable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }

    public static let deviceSignIn: Capability = "device-sign-in"
    public static let devicePush: Capability = "device-push"
    public static let refreshSignals: Capability = "refresh-signals"
    public static let supportReplyAids: Capability = "support-reply-aids"
    public static let supportReplyImages: Capability = "support-reply-images"
    public static let supportReadState: Capability = "support-read-state"
    public static let supportSearch: Capability = "support-search"
    public static let homeSummary: Capability = "home-summary"
    public static let reviewNotes: Capability = "review-notes"
    public static let ratingDistribution: Capability = "rating-distribution"
    public static let usageRead: Capability = "usage-read"
    public static let anomalyAcknowledge: Capability = "anomaly-acknowledge"
    public static let salesGoalRead: Capability = "sales-goal-read"
    public static let supportMessagePaging: Capability = "support-message-paging"
    public static let supportApps: Capability = "support-apps"
    /// The ratings overview of one app (`insights_overview_get` with `app_id`).
    public static let insightsAppFilter: Capability = "insights-app-filter"
}
