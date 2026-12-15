import Foundation

/// The app installation a conversation comes from, as the team knows it (no secret).
public struct SupportInstallation: Codable, Equatable, Sendable {
    public var id: String
    public var installationId: String?
    public var platform: String?
    public var locale: String?
    public var blocked: Bool?
    public var lastSeenAt: Date?

    public init(id: String, platform: String? = nil, locale: String? = nil) {
        self.id = id
        self.platform = platform
        self.locale = locale
    }
}

/// A conversation of the inbox (`GET /v1/support/conversations`) or the head of one conversation.
public struct SupportConversation: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var appId: String
    public var category: String?
    public var subject: String?
    public var status: String
    public var assigneeId: String?
    public var rating: Int?
    public var lastMessageAt: Date?
    public var createdAt: Date?
    /// For the caller; missing when the instance keeps no read state.
    public var unread: Bool?
    public var appName: String?
    public var installation: SupportInstallation?
    public var preview: String?
    /// `user`, `team` or `system`.
    public var lastAuthor: String?

    public init(id: String, appId: String, status: String, subject: String? = nil, unread: Bool? = nil) {
        self.id = id
        self.appId = appId
        self.status = status
        self.subject = subject
        self.unread = unread
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.status == rhs.status && lhs.assigneeId == rhs.assigneeId && lhs.unread == rhs.unread
            && lhs.lastMessageAt == rhs.lastMessageAt && lhs.preview == rhs.preview && lhs.subject == rhs.subject
            && lhs.appName == rhs.appName && lhs.category == rhs.category && lhs.lastAuthor == rhs.lastAuthor
            && lhs.installation == rhs.installation
    }

    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// An image of a message; download with `GET /v1/support/attachments/:id`.
public struct SupportAttachment: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var contentType: String?
    public var bytes: Int?
    public var width: Int?
    public var height: Int?

    public init(id: String, contentType: String? = nil, width: Int? = nil, height: Int? = nil) {
        self.id = id
        self.contentType = contentType
        self.width = width
        self.height = height
    }
}

/// The diagnostic snapshot taken with a message: only platform and version without the user's consent.
public struct SupportDiagnostics: Codable, Equatable, Sendable {
    public struct Event: Codable, Equatable, Sendable {
        public var name: String
        public var at: Date?
    }

    public struct Failure: Codable, Equatable, Sendable {
        public var errorType: String?
        public var message: String?
        public var severity: String?
        public var appVersion: String?
        public var occurredAt: Date?
    }

    public var platform: String?
    public var appVersion: String?
    public var appBuild: String?
    public var osName: String?
    public var osVersion: String?
    public var deviceModel: String?
    public var lastSeenAt: Date?
    public var recentEvents: [Event]?
    public var recentErrors: [Failure]?
    public var appStateDiscarded: Bool?

    enum CodingKeys: String, CodingKey {
        case platform, appVersion, appBuild, osName, osVersion, deviceModel, lastSeenAt, recentEvents, recentErrors
        case appStateDiscarded
    }

    public init(platform: String? = nil, appVersion: String? = nil) {
        self.platform = platform
        self.appVersion = appVersion
    }

    /// Lenient: a field of another type than expected is left out instead of failing the whole conversation.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String? {
            if let value = try? container.decodeIfPresent(String.self, forKey: key) { return value.isEmpty ? nil : value }
            if let value = try? container.decodeIfPresent(Int.self, forKey: key) { return String(value) }
            return nil
        }
        platform = text(.platform)
        appVersion = text(.appVersion)
        appBuild = text(.appBuild)
        osName = text(.osName)
        osVersion = text(.osVersion)
        deviceModel = text(.deviceModel)
        lastSeenAt = try? container.decodeIfPresent(Date.self, forKey: .lastSeenAt)
        recentEvents = try? container.decodeIfPresent([Event].self, forKey: .recentEvents)
        recentErrors = try? container.decodeIfPresent([Failure].self, forKey: .recentErrors)
        appStateDiscarded = try? container.decodeIfPresent(Bool.self, forKey: .appStateDiscarded)
    }

    /// The user agreed to send diagnostics: the snapshot has more than platform and version.
    public var hasConsent: Bool {
        osName != nil || osVersion != nil || deviceModel != nil || recentEvents != nil || recentErrors != nil
    }

    public var isEmpty: Bool { platform == nil && appVersion == nil && !hasConsent }
}

/// One message: from the user (`user`), the team (`team`) or the system (`system`); `internal` marks team notes.
public struct SupportMessage: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var authorKind: String
    public var authorUserId: String?
    public var body: String?
    public var `internal`: Bool
    public var diagnostics: SupportDiagnostics?
    public var appStateJson: String?
    public var attachments: [SupportAttachment]
    public var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, authorKind, authorUserId, body, `internal`, diagnostics, appStateJson, attachments, createdAt
    }

    public init(
        id: String, authorKind: String, body: String?, internal: Bool = false, attachments: [SupportAttachment] = [],
        createdAt: Date, diagnostics: SupportDiagnostics? = nil
    ) {
        self.id = id
        self.authorKind = authorKind
        self.body = body
        self.internal = `internal`
        self.attachments = attachments
        self.createdAt = createdAt
        self.diagnostics = diagnostics
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        authorKind = try container.decode(String.self, forKey: .authorKind)
        authorUserId = try container.decodeIfPresent(String.self, forKey: .authorUserId)
        body = try container.decodeIfPresent(String.self, forKey: .body)
        `internal` = try container.decodeIfPresent(Bool.self, forKey: .internal) ?? false
        diagnostics = try? container.decodeIfPresent(SupportDiagnostics.self, forKey: .diagnostics)
        appStateJson = try container.decodeIfPresent(String.self, forKey: .appStateJson)
        attachments = try container.decodeIfPresent([SupportAttachment].self, forKey: .attachments) ?? []
        createdAt = try container.decode(Date.self, forKey: .createdAt)
    }

    public var isFromUser: Bool { authorKind == "user" }
    public var isNote: Bool { `internal` }
}

/// `GET /v1/support/conversations/:id`: the head plus all messages, oldest first.
public struct SupportConversationDetail: Codable, Equatable, Sendable {
    public var conversation: SupportConversation
    /// Name of the person it is assigned to.
    public var assignee: String?
    public var messages: [SupportMessage]

    enum CodingKeys: String, CodingKey { case assignee, messages }

    public init(conversation: SupportConversation, assignee: String? = nil, messages: [SupportMessage]) {
        self.conversation = conversation
        self.assignee = assignee
        self.messages = messages
    }

    public init(from decoder: any Decoder) throws {
        conversation = try SupportConversation(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        assignee = try container.decodeIfPresent(String.self, forKey: .assignee)
        messages = try container.decodeIfPresent([SupportMessage].self, forKey: .messages) ?? []
    }

    public func encode(to encoder: any Encoder) throws {
        try conversation.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(assignee, forKey: .assignee)
        try container.encode(messages, forKey: .messages)
    }

    /// The newest diagnostic snapshot a user message carries.
    public var diagnostics: SupportDiagnostics? {
        messages.last { $0.isFromUser && $0.diagnostics?.isEmpty == false }?.diagnostics
    }
}

/// `GET /v1/support/counts`.
public struct SupportCounts: Codable, Equatable, Sendable {
    public var open: Int
    public var waitingForUser: Int
    public var resolved: Int
    public var unread: Int

    public init(open: Int = 0, waitingForUser: Int = 0, resolved: Int = 0, unread: Int = 0) {
        self.open = open
        self.waitingForUser = waitingForUser
        self.resolved = resolved
        self.unread = unread
    }
}

/// `GET /v1/support/apps`: apps in which support is set up.
public struct SupportApp: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var appId: String
    public var name: String
    public var id: String { appId }
}

/// `GET /v1/support/templates`.
public struct SupportTemplate: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var body: String
}

/// Answer of `POST /v1/support/conversations/:id/replies`.
public struct SupportReplyResult: Codable, Equatable, Sendable {
    public var message: SupportMessage
    public var conversation: SupportConversation
}

/// Answer of `POST /v1/support/attachments`: kept one hour for the caller's own replies.
public struct SupportUpload: Codable, Equatable, Sendable {
    public var id: String
    public var contentType: String?
    public var size: Int?
    public var expiresAt: Date?
}

/// Answer of the AI draft and the translation.
public struct SupportText: Codable, Equatable, Sendable {
    public var text: String
    public var target: String?
}
