import SwiftUI

/// Good, noticeable, critical, informational: the same meaning as in the web, always with a symbol next to the colour.
public enum StatusTone: Sendable {
    case good, warning, critical, info, neutral

    public var color: Color {
        switch self {
        case .good: Palette.success
        case .warning: Palette.warning
        case .critical: Palette.danger
        case .info: Palette.info
        case .neutral: Palette.textSecondary
        }
    }

    public var background: Color {
        switch self {
        case .good: Palette.successBg
        case .warning: Palette.warningBg
        case .critical: Palette.dangerBg
        case .info: Palette.infoBg
        case .neutral: Palette.neutralBg
        }
    }

    public var symbol: String {
        switch self {
        case .good: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .critical: "xmark.octagon.fill"
        case .info: "info.circle.fill"
        case .neutral: "circle"
        }
    }
}

/// A small status mark: symbol and word in the tone's colour on its background.
public struct StatusBadge: View {
    var text: String
    var tone: StatusTone

    public init(_ text: String, tone: StatusTone) {
        self.text = text
        self.tone = tone
    }

    public var body: some View {
        // Symbol and word side by side, whatever label style a list column sets (the iPad sidebar column turns labels
        // into icon-only rows); the word is never cut.
        HStack(spacing: 4) {
            Image(systemName: tone.symbol)
                .accessibilityHidden(true)
            Text(text)
                .lineLimit(1)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(tone.color)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(tone.background, in: Capsule())
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
    }
}
