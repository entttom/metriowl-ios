import Core
import DesignSystem
import Strings
import SwiftUI

/// One review in a list: stars, app, version, country, age, status, priority and assignee (spec "Warteschlange").
public struct ReviewRow: View {
    let item: ReviewItem

    public init(item: ReviewItem) {
        self.item = item
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let rating = item.rating { Stars(rating) }
                Text(item.appName ?? "")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let date = item.reviewDate {
                    Text(date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
                        .font(.caption)
                        .foregroundStyle(Palette.muted)
                }
            }
            if let title = item.title, !title.isEmpty {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            Text(item.body ?? "")
                .font(.subheadline)
                .foregroundStyle(Palette.text)
                .lineLimit(3)
            HStack(spacing: 6) {
                StatusBadge(ReviewLabels.status(item.status), tone: tone)
                if let priority = item.priority, priority == "urgent" || priority == "high" {
                    StatusBadge(ReviewLabels.priority(priority), tone: priority == "urgent" ? .critical : .warning)
                }
                if item.isOverdue {
                    StatusBadge(L("Overdue"), tone: .critical)
                }
            }
            // A line of its own: next to the badges a narrow column cut it down to "4.0.0 ·…".
            if !meta.isEmpty || item.assigneeName != nil {
                HStack(spacing: 6) {
                    Text(meta)
                        .foregroundStyle(Palette.muted)
                    Spacer(minLength: 4)
                    if let assignee = item.assigneeName {
                        Label(assignee, systemImage: "person")
                            .labelStyle(.compact)
                            .foregroundStyle(Palette.textSecondary)
                    }
                }
                .font(.caption)
                .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
        .fullRowSeparator()
        .accessibilityElement(children: .combine)
    }

    var meta: String {
        [item.appVersion, item.territory.map { CountryName.localized($0) }].compactMap { $0 }.joined(separator: " · ")
    }

    var tone: StatusTone {
        switch item.status {
        case "published", "no_reply": .good
        case "error": .critical
        case "awaiting_approval", "pending_publish", "draft_ready": .info
        default: .neutral
        }
    }
}
