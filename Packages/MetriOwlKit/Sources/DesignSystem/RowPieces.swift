import SwiftUI

/// Symbol and word close together. Lists and forms give a `Label` a wide icon column, which tears small marks apart
/// and moves the row separator to the text.
public struct CompactLabelStyle: LabelStyle {
    public func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
            configuration.title
        }
    }
}

extension LabelStyle where Self == CompactLabelStyle {
    public static var compact: CompactLabelStyle { CompactLabelStyle() }
}

extension View {
    /// The separator below this row starts at its leading edge, whatever texts and symbols the row contains.
    public func fullRowSeparator() -> some View {
        alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

/// iOS 26.0 keeps a disabled `.glassProminent` button in full colour, so it looks ready to tap. Place it before `.disabled`.
private struct DimmedWhenDisabled: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        if #available(iOS 27, *) {
            content
        } else {
            content
                .saturation(isEnabled ? 1 : 0)
                .opacity(isEnabled ? 1 : 0.55)
        }
    }
}

extension View {
    public func dimmedWhenDisabled() -> some View {
        modifier(DimmedWhenDisabled())
    }
}

/// Digits roll to a new value instead of jumping, unless the person asked the system for less motion.
private struct RollingDigits<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .identity : .numericText())
            .animation(reduceMotion ? nil : .snappy, value: value)
    }
}

extension View {
    public func rollingDigits(_ value: some Equatable) -> some View {
        modifier(RollingDigits(value: value))
    }
}

/// The app a screen is limited to, by name. A `Label` in the navigation bar shows only its symbol, and a bare symbol
/// tells nobody that the figures belong to one app.
///
/// The bar limits how far its text grows. At the accessibility text sizes the plain `Label` stands in: the system
/// shows its title large on a long press. `textSize` comes from the screen, because the bar hands its items a smaller one.
public struct AppPickerLabel: View {
    let name: String
    let textSize: DynamicTypeSize

    public init(_ name: String, textSize: DynamicTypeSize) {
        self.name = name
        self.textSize = textSize
    }

    public var body: some View {
        if textSize.isAccessibilitySize {
            Label(name, systemImage: "square.stack")
        } else {
            HStack(spacing: 6) {
                Image(systemName: "square.stack")
                    .accessibilityHidden(true)
                Text(Self.shortened(name))
                    .lineLimit(1)
            }
            .font(.subheadline.weight(.medium))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
        }
    }

    /// Store names run to 30 characters and more; the bar needs room for its other buttons.
    static func shortened(_ name: String, limit: Int = 20) -> String {
        guard name.count > limit else { return name }
        return name.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…"
    }
}
