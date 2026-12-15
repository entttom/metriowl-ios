import Core
import DesignSystem
import Strings
import SwiftUI

/// What the user's app sent along (spec "Diagnose"); the usage analytics of the installation are in the web.
struct DiagnosticsView: View {
    let model: ChatModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                let diagnostics = model.detail?.diagnostics
                let installation = model.detail?.conversation.installation
                Section(L("App")) {
                    row(L("Platform"), diagnostics?.platform ?? installation?.platform.map { SupportLabels.platform($0) })
                    row(L("Version"), [diagnostics?.appVersion, diagnostics?.appBuild.map { "(\($0))" }].compactMap { $0 }
                        .joined(separator: " "))
                    if let locale = installation?.locale { row(L("Language"), locale) }
                }
                if let diagnostics, diagnostics.hasConsent {
                    Section(L("Device")) {
                        row(L("System"), [diagnostics.osName, diagnostics.osVersion].compactMap { $0 }.joined(separator: " "))
                        row(L("Device"), diagnostics.deviceModel)
                    }
                    Section(L("Last events")) {
                        if let events = diagnostics.recentEvents, !events.isEmpty {
                            ForEach(Array(events.enumerated()), id: \.offset) { _, event in
                                HStack {
                                    Text(event.name).font(.callout.monospaced())
                                    Spacer()
                                    if let at = event.at {
                                        Text(at.formatted(date: .omitted, time: .standard))
                                            .font(.caption).foregroundStyle(Palette.muted)
                                    }
                                }
                            }
                        } else {
                            Text(L("No events in this session.")).foregroundStyle(Palette.muted)
                        }
                    }
                    Section(L("Errors")) {
                        if let errors = diagnostics.recentErrors, !errors.isEmpty {
                            ForEach(Array(errors.enumerated()), id: \.offset) { _, failure in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(failure.errorType ?? L("Error")).font(.callout.weight(.semibold))
                                    if let message = failure.message { Text(message).font(.caption) }
                                    Text([failure.appVersion, failure.occurredAt?.formatted(date: .abbreviated, time: .shortened)]
                                        .compactMap { $0 }.joined(separator: " · "))
                                        .font(.caption2).foregroundStyle(Palette.muted)
                                }
                            }
                        } else {
                            Text(L("No errors reported.")).foregroundStyle(Palette.muted)
                        }
                    }
                    .accessibilityIdentifier("diagnostics.errors")
                } else {
                    Section {
                        Text(L("The user did not agree to send diagnostics. Only platform and version are known."))
                            .foregroundStyle(Palette.muted)
                            .accessibilityIdentifier("diagnostics.noConsent")
                    }
                }
                Section {
                    Button { openURL(model.webURL) } label: {
                        Label(L("Usage of this installation in the web"), systemImage: "safari")
                    }
                }
            }
            .navigationTitle(L("Diagnostics"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }
                }
            }
        }
    }

    @ViewBuilder private func row(_ title: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            LabeledContent(title, value: value)
        }
    }
}
