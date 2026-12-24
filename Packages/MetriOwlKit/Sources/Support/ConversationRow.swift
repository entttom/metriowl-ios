import Core
import DesignSystem
import Strings
import SwiftUI

/// One conversation of the inbox: app, category, platform, status, assignee, preview and time.
public struct ConversationRow: View {
    let item: SupportConversation
    let unread: Bool
    let assignee: String?

    public init(item: SupportConversation, unread: Bool, assignee: String?) {
        self.item = item
        self.unread = unread
        self.assignee = assignee
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(unread ? Palette.accentSolid : Color.clear)
                .frame(width: 9, height: 9)
                .padding(.top, 6)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(item.appName ?? "")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let date = item.lastMessageAt ?? item.createdAt {
                        Text(date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
                            .font(.caption)
                            .foregroundStyle(unread ? Palette.accent : Palette.muted)
                    }
                }
                Text(title)
                    .font(.subheadline.weight(unread ? .bold : .semibold))
                    .lineLimit(1)
                if let preview = item.preview, !preview.isEmpty {
                    Text((item.lastAuthor == "team" ? L("You") + ": " : "") + preview)
                        .font(.subheadline)
                        .foregroundStyle(unread ? Palette.text : Palette.textSecondary)
                        .lineLimit(2)
                }
                HStack(spacing: 6) {
                    StatusBadge(SupportLabels.status(item.status), tone: Self.tone(item.status))
                    Text(meta)
                        .font(.caption)
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
                if let assignee {
                    Label(assignee, systemImage: "person")
                        .labelStyle(.compact)
                        .font(.caption)
                        .foregroundStyle(Palette.textSecondary)
                        .lineLimit(1)
                }
            }
            .fullRowSeparator()
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityValue(unread ? L("Unread") : "")
    }

    var title: String {
        if let subject = item.subject, !subject.isEmpty { return subject }
        return SupportLabels.category(item.category)
    }

    var meta: String {
        [SupportLabels.category(item.category), SupportLabels.platform(item.installation?.platform)].joined(separator: " · ")
    }

    static func tone(_ status: String) -> StatusTone {
        switch status {
        case "resolved": .good
        case "waiting_for_user": .info
        default: .warning
        }
    }
}
