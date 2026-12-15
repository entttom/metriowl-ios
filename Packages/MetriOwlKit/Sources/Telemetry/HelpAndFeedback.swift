import Core
import DesignSystem
import MetriOwlSupportUI
import Strings
import SwiftUI

/// "Help and Feedback": a conversation with the makers of MetriOwl, said plainly, so nobody mistakes it for the team's
/// own support (spec mobile/app-experience, "Hilfe und Feedback").
public struct HelpAndFeedbackView: View {
    let onClose: () -> Void

    public init(onClose: @escaping () -> Void) {
        self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: 0) {
            Label(L("Messages here go to the makers of MetriOwl, not to your team."), systemImage: "info.circle")
                .font(.footnote)
                .foregroundStyle(Palette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)
                .padding(.vertical, 10)
                .background(Palette.infoBg)
                .accessibilityIdentifier("help.notice")
            SupportView(onClose: onClose)
        }
        .onAppear { Usage.record(.helpOpened) }
    }
}

/// The switch for usage analytics in the settings.
public struct TelemetryToggle: View {
    @State private var enabled = TelemetrySettings.isEnabled()

    public init() {}

    public var body: some View {
        Toggle(L("Share anonymous usage"), isOn: $enabled)
            .onChange(of: enabled) { _, value in TelemetrySettings.setEnabled(value) }
            .accessibilityIdentifier("settings.telemetry")
    }
}
