import Core
import DesignSystem
import Notifications
import Strings
import SwiftUI
import Telemetry
import WidgetKit

/// Account, appearance, app lock, notifications and sign-out. Opened from the account button on "Today".
public struct AccountSettingsView: View {
    let context: AccountContext
    @Binding var appearance: Appearance
    @Binding var launchAnimation: Bool
    @Binding var lockEnabled: Bool
    @Binding var lockGrace: Int
    let lockGraceOptions: [(Int, String)]
    let lockAvailable: Bool
    let notifications: NotificationsCoordinator
    let signOut: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmSignOut = false
    @State private var hidesWidgetAmounts = WidgetSettings.hidesAmountsWhenLocked()
    @State private var signingOut = false
    @State private var showsHelp = false

    public init(
        context: AccountContext, appearance: Binding<Appearance>, launchAnimation: Binding<Bool>,
        lockEnabled: Binding<Bool>, lockGrace: Binding<Int>,
        lockGraceOptions: [(Int, String)], lockAvailable: Bool, notifications: NotificationsCoordinator,
        signOut: @escaping () async -> Void
    ) {
        self.context = context
        self._appearance = appearance
        self._launchAnimation = launchAnimation
        self._lockEnabled = lockEnabled
        self._lockGrace = lockGrace
        self.lockGraceOptions = lockGraceOptions
        self.lockAvailable = lockAvailable
        self.notifications = notifications
        self.signOut = signOut
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(L("Workspace"), value: context.account.tenantName)
                    LabeledContent(L("Signed in as"), value: context.account.userName)
                    LabeledContent(L("Role"), value: RoleLabel.title(context.account.role))
                    LabeledContent(L("Instance")) {
                        Text(InstanceAddress.display(context.account.instance))
                            .textSelection(.enabled)
                    }
                    if context.account.isDemo {
                        Text(L("This is the demo. Its data is sample data and is reset regularly."))
                            .font(.footnote)
                            .foregroundStyle(Palette.muted)
                    }
                } header: {
                    Text(L("Account"))
                }

                if context.account.role == "admin" {
                    // Set-up stays in the web (spec mobile/app-experience, "Verweis ins Web", scenario "Einrichtung").
                    Section {
                        Link(destination: context.account.instance.appending(path: "settings")) {
                            Label(L("Manage workspace"), systemImage: "safari")
                        }
                        .accessibilityIdentifier("settings.manageWorkspace")
                    } footer: {
                        Text(L("Team, stores, rules and integrations are set up in the web."))
                    }
                }

                Section(L("Appearance")) {
                    Picker(L("Appearance"), selection: $appearance) {
                        ForEach(Appearance.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("settings.appearance")
                    Toggle(L("Launch animation"), isOn: $launchAnimation)
                        .accessibilityIdentifier("settings.launchAnimation")
                }

                Section {
                    NavigationLink {
                        NotificationSettingsView(
                            model: NotificationSettingsModel(context: context), coordinator: notifications)
                    } label: {
                        Label(L("Notifications"), systemImage: "bell.badge")
                    }
                    .accessibilityIdentifier("settings.notifications")
                }

                if context.permissions?.hasFinancialAccess == true {
                    Section {
                        Toggle(L("Hide amounts when locked"), isOn: $hidesWidgetAmounts)
                            .accessibilityIdentifier("settings.widgetAmounts")
                            .onChange(of: hidesWidgetAmounts) { _, value in
                                WidgetSettings.setHidesAmountsWhenLocked(value)
                                WidgetCenter.shared.reloadAllTimelines()
                            }
                    } header: {
                        Text(L("Widgets"))
                    } footer: {
                        Text(L("Widgets on the Lock Screen and on a locked device show no amounts unless you switch this off."))
                    }
                }

                Section {
                    Toggle(L("App lock"), isOn: $lockEnabled)
                        .disabled(!lockAvailable)
                        .accessibilityIdentifier("settings.lock")
                    if lockEnabled {
                        Picker(L("Require unlock"), selection: $lockGrace) {
                            ForEach(lockGraceOptions, id: \.0) { option in
                                Text(option.1).tag(option.0)
                            }
                        }
                    }
                } header: {
                    Text(L("Security"))
                } footer: {
                    Text(lockAvailable
                        ? L("With the app lock on, MetriOwl asks for Face ID, Touch ID or your passcode and hides its content in the app switcher.")
                        : L("Set a device passcode in Settings to use the app lock."))
                }

                Section {
                    if Telemetry.shared.isAvailable {
                        Button(L("Help and Feedback")) { showsHelp = true }
                            .accessibilityIdentifier("settings.help")
                    }
                    TelemetryToggle()
                } header: {
                    Text(L("MetriOwl"))
                } footer: {
                    Text(L("MetriOwl reports how the app is used, without content, names or the address of your instance, to its makers, never to your team. Help and Feedback also goes to the makers."))
                }

                Section {
                    Button(role: .destructive) {
                        confirmSignOut = true
                    } label: {
                        if signingOut {
                            ProgressView()
                        } else {
                            Text(L("Sign Out"))
                        }
                    }
                    .disabled(signingOut)
                    .accessibilityIdentifier("settings.signOut")
                } footer: {
                    Text(L("Signing out removes this device from your instance and deletes all data of the account from this device."))
                }

                Section {
                    LabeledContent(L("App version"), value: Self.appVersion)
                    LabeledContent(L("Instance version"), value: context.meta.version)
                }
            }
            .navigationTitle(L("Account"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }
                }
            }
            .sheet(isPresented: $showsHelp) {
                HelpAndFeedbackView(onClose: { showsHelp = false })
            }
            .confirmationDialog(L("Sign out of MetriOwl?"), isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button(L("Sign Out"), role: .destructive) {
                    signingOut = true
                    Task {
                        await signOut()
                        signingOut = false
                    }
                }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text(L("All data of this account will be deleted from this device."))
            }
        }
    }

    static var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "–"
        return "\(version) (\(build))"
    }
}

public enum RoleLabel {
    public static func title(_ role: String) -> String {
        switch role {
        case "admin": L("Admin")
        case "editor": L("Editor")
        case "viewer": L("Viewer")
        default: role
        }
    }
}
