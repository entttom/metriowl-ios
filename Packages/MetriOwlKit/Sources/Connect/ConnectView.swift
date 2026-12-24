import AuthenticationServices
import Core
import DesignSystem
import Strings
import SwiftUI

/// Start screen before sign-in. The app never shows a password, code or passkey field: sign-in happens in the
/// system browser.
public struct ConnectView: View {
    @Bindable var model: ConnectModel
    var notice: String?
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @FocusState private var addressFocused: Bool

    public init(model: ConnectModel, notice: String? = nil) {
        self.model = model
        self.notice = notice
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    OwlView()
                        .frame(width: 96, height: 96)
                        .accessibilityHidden(true)
                        .padding(.top, 32)
                    switch model.step {
                    case .enterAddress, .checking:
                        addressForm
                    case .confirm(let instance, let fromLink):
                        confirm(instance, fromLink: fromLink)
                    case .signingIn(let instance):
                        confirm(instance, fromLink: false)
                    }
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.background)
        }
    }

    private var addressForm: some View {
        VStack(spacing: 20) {
            VStack(spacing: 8) {
                Text("MetriOwl")
                    .font(.largeTitle.bold())
                Text(L("Reviews, support and numbers of your apps, from your own MetriOwl instance."))
                    .font(.body)
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
            }
            if let notice {
                Label(notice, systemImage: "info.circle")
                    .font(.callout)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.panel3, in: .rect(cornerRadius: 12))
                    .accessibilityIdentifier("connect.notice")
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(L("Address of your instance"))
                    .font(.subheadline.weight(.semibold))
                TextField(text: $model.address, prompt: Text(verbatim: "metriowl.example.com")) {
                    Text(L("Address of your instance"))
                }
                .textContentType(.URL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.continue)
                .focused($addressFocused)
                .onSubmit { Task { await model.checkAddress() } }
                .padding(12)
                .background(Palette.panel, in: .rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.lineStrong))
                .accessibilityIdentifier("connect.address")
                if let problem = model.problem {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(problem.message, systemImage: "exclamationmark.triangle")
                            .font(.callout)
                            .foregroundStyle(Palette.danger)
                            .accessibilityIdentifier("connect.problem")
                        if problem.isRetryable {
                            Button(L("Try again")) { Task { await model.retry() } }
                                .buttonStyle(.glass)
                                .controlSize(.large)
                        }
                    }
                }
            }
            Button {
                addressFocused = false
                Task { await model.checkAddress() }
            } label: {
                Group {
                    if model.step == .checking {
                        ProgressView()
                    } else {
                        Text(L("Continue"))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 28)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .dimmedWhenDisabled()
            .disabled(!model.canContinue)
            .accessibilityIdentifier("connect.continue")

            VStack(spacing: 6) {
                Button(L("Try the demo")) {
                    addressFocused = false
                    Task { await model.tryDemo() }
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .disabled(model.step == .checking)
                .accessibilityIdentifier("connect.demo")
                Text(L("Sample data, no server or account needed."))
                    .font(.footnote)
                    .foregroundStyle(Palette.muted)
            }
            .padding(.top, 8)
        }
    }

    private func confirm(_ instance: FoundInstance, fromLink: Bool) -> some View {
        VStack(spacing: 20) {
            VStack(spacing: 8) {
                Text(fromLink ? L("Connect to this instance?") : L("MetriOwl found"))
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                Text(instance.display)
                    .font(.title3.monospaced())
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("connect.instance")
                Text(L("Version %@", instance.meta.version))
                    .font(.footnote)
                    .foregroundStyle(Palette.muted)
                if instance.meta.demo {
                    StatusBadge(L("Demo"), tone: .info)
                }
            }
            Text(L("You sign in on the website of your instance. MetriOwl never sees your password."))
                .font(.callout)
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
            if instance.meta.demo {
                Text(L("In the demo, choose “Start your own demo”, then confirm the device."))
                    .font(.callout)
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
            }
            if let error = model.signInError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(Palette.danger)
                    .accessibilityIdentifier("connect.signInError")
            }
            Button {
                Task {
                    await model.signIn { url, scheme in
                        try await webAuthenticationSession.authenticate(
                            using: url, callback: .customScheme(scheme), additionalHeaderFields: [:])
                    }
                }
            } label: {
                Group {
                    if case .signingIn = model.step {
                        ProgressView()
                    } else {
                        Text(L("Sign in"))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 28)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .dimmedWhenDisabled()
            .disabled({ if case .signingIn = model.step { true } else { false } }())
            .accessibilityIdentifier("connect.signIn")
            Button(L("Use another address")) { model.back() }
                .buttonStyle(.glass)
                .controlSize(.large)
                .accessibilityIdentifier("connect.back")
        }
    }
}
