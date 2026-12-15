import Foundation

/// A label as reviews carry it and `GET /v1/labels` lists it.
public struct ReviewLabel: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var slug: String?
    public var description: String?
    public var enabled: Bool?
}

/// One entry of the work queue (`GET /v1/reviews/queue`) and the common part of the detail.
public struct ReviewItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var appId: String?
    public var appName: String?
    public var appVersion: String?
    public var assignedUserId: String?
    public var assigneeName: String?
    public var body: String?
    public var title: String?
    public var editVersion: Int?
    public var labels: [ReviewLabel]?
    public var language: String?
    /// Device of the reviewer when the store reports one (Google Play).
    public var device: String?
    public var platform: String?
    public var priority: String?
    public var publishedResponse: String?
    public var publishedResponseState: String?
    public var rating: Int?
    public var reviewDate: Date?
    public var reviewer: String?
    public var slaDueAt: Date?
    public var slaBreachedAt: Date?
    public var snoozedUntil: Date?
    public var status: String
    public var territory: String?

    public var isOverdue: Bool { slaBreachedAt != nil && publishedResponse == nil }
}

public struct QualityGate: Codable, Equatable, Sendable {
    public struct Issue: Codable, Equatable, Sendable, Identifiable {
        public var code: String
        public var message: String
        public var severity: String
        public var id: String { code + message }
    }

    public var status: String
    public var issues: [Issue]
    public var overriddenAt: Date?
    public var overrideReason: String?

    public var blocks: Bool { status == "block" && overriddenAt == nil }
    public var warns: Bool { status == "warning" }
}

public struct ReviewDraft: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var body: String
    public var version: Int?
    public var status: String?
    public var source: String?
    public var aiGenerated: Bool?
    public var qualityGate: QualityGate?
    public var createdAt: Date?
    public var createdByUserId: String?
    public var approvalRequestedAt: Date?
}

public struct ReviewNote: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var body: String
    public var userName: String?
    public var createdAt: Date?
}

public struct ReviewHistoryEvent: Codable, Equatable, Sendable {
    public var event: String
    public var userName: String?
    public var createdAt: Date?
}

/// What the person may do with this review, decided by the instance (same rules as the web).
public struct ReviewPermissions: Codable, Equatable, Sendable {
    public var claim: Bool?
    public var work: Bool?
    public var respond: Bool?
    public var publishDirectly: Bool?
    public var needsApproval: Bool?
}

public struct ResponseRules: Codable, Equatable, Sendable {
    public var maxChars: Int?
    public var knownIssues: String?
    public var requiresAdminApproval: Bool?
}

/// `GET /v1/reviews/:id`.
public struct ReviewDetail: Codable, Equatable, Sendable {
    public var review: ReviewItem
    public var drafts: [ReviewDraft]
    public var notes: [ReviewNote]
    public var history: [ReviewHistoryEvent]
    public var youCan: ReviewPermissions?
    public var responseRules: ResponseRules?

    enum CodingKeys: String, CodingKey { case drafts, notes, history, youCan, responseRules }

    public init(from decoder: any Decoder) throws {
        review = try ReviewItem(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        drafts = try container.decodeIfPresent([ReviewDraft].self, forKey: .drafts) ?? []
        notes = try container.decodeIfPresent([ReviewNote].self, forKey: .notes) ?? []
        history = try container.decodeIfPresent([ReviewHistoryEvent].self, forKey: .history) ?? []
        youCan = try container.decodeIfPresent(ReviewPermissions.self, forKey: .youCan)
        responseRules = try container.decodeIfPresent(ResponseRules.self, forKey: .responseRules)
    }

    public func encode(to encoder: any Encoder) throws {
        try review.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(drafts, forKey: .drafts)
        try container.encode(notes, forKey: .notes)
        try container.encode(history, forKey: .history)
        try container.encodeIfPresent(youCan, forKey: .youCan)
        try container.encodeIfPresent(responseRules, forKey: .responseRules)
    }

    /// The newest draft that has not been published.
    public var openDraft: ReviewDraft? {
        drafts.filter { $0.status == "draft" || $0.status == "awaiting_approval" }
            .max { ($0.version ?? 0) < ($1.version ?? 0) }
    }
}

public struct ReviewTranslation: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var draftId: String?
    public var kind: String?
    public var targetLanguage: String?
    public var body: String?
    public var createdAt: Date?
}

/// The part of `GET /v1/reviews/:id/context` the app uses.
public struct ReviewContext: Codable, Equatable, Sendable {
    public var translations: [ReviewTranslation]
}

public struct SimilarReviews: Codable, Equatable, Sendable {
    public struct Example: Codable, Equatable, Identifiable, Sendable {
        public var id: String
        public var title: String?
        public var body: String?
        public var rating: Int?
        public var publishedResponseBody: String?
        public var similarity: Double?
    }

    public var publishedExamples: [Example]
    public var similarReviews: [Example]
}

public struct SavedView: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var query: String
}

public struct ResponseTemplate: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var body: String?
    public var kind: String?
    public var enabled: Bool?
}

/// Answer of saving a draft (manual, template or AI).
public struct DraftCreated: Codable, Equatable, Sendable {
    public var draftId: String
    public var editVersion: Int?
    public var message: String?
    public var versionNumber: Int?
}

/// Answer of publishing or approving.
public struct PublishResult: Codable, Equatable, Sendable {
    /// `published`, `pending_publish` (the store is still processing) or `awaiting_approval`.
    public var state: String
    public var storeState: String?
    public var message: String?
}

/// A draft waiting for approval (`GET /v1/approvals`).
public struct PendingApproval: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var body: String
    public var aiGenerated: Bool?
    public var approvalRequestedAt: Date?
    public var requestedByName: String?
    public var qualityGate: QualityGate?
    public var review: ReviewItem
}

/// Headline counts of the queue (`GET /v1/reviews/summary`).
public struct QueueSummary: Codable, Equatable, Sendable {
    public struct Counts: Codable, Equatable, Sendable {
        public var all: Int?
        public var mine: Int?
        public var open: Int?
        public var overdue: Int?
        public var unassigned: Int?
    }

    public var scopeCounts: Counts?
    public var matchedCount: Int?
    public var statuses: [String]?
    /// Languages that occur (primary subtags); missing on instances without the language filter.
    public var languages: [String]?
}

/// An app the person can access (`GET /v1/apps`), for app pickers.
public struct AppChoice: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var platforms: [String]?

    public init(id: String, name: String, platforms: [String]? = nil) {
        self.id = id
        self.name = name
        self.platforms = platforms
    }
}
