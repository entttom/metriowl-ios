import DesignSystem
import Strings
import SwiftUI

/// The page before the system asks about notifications (spec mobile/app-notifications, "Seite vor der Systemabfrage";
/// App Review guideline 5.1.1(iv)): it explains the benefit, has exactly one neutral button, no way to skip, postpone
/// or close it, and "Continue" shows the system prompt at once.
public struct NotificationPrimerView: View {
    let coordinator: NotificationsCoordinator
    @State private var busy = false

    public init(coordinator: NotificationsCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    OwlView(eyesOpen: true)
                        .frame(width: 88, height: 88)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                    Text(L("Notifications from your team's MetriOwl"))
                        .font(.largeTitle.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    VStack(alignment: .leading, spacing: 20) {
                        point("star.bubble", L("Reviews that need you"),
                              L("When a review is assigned to you or an answer waits for your approval."))
                        point("bubble.left.and.bubble.right", L("Support messages"),
                              L("When a user of your apps writes to you, with a reply right from the notification."))
                        point("chart.line.downtrend.xyaxis", L("Things worth a look"),
                              L("Sales alerts and reports, as your team set them up."))
                    }
                    Text(L("Your instance decides what reaches you; you can change it in the settings. The content is encrypted for this device only."))
                        .font(.footnote)
                        .foregroundStyle(Palette.muted)
                }
                .padding(24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    busy = true
                    Task { await coordinator.continueFromPrimer() }
                } label: {
                    Text(L("Continue"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(busy)
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
                .frame(maxWidth: 560)
                .accessibilityIdentifier("notifications.primer.continue")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("notifications.primer")
        .interactiveDismissDisabled()
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Palette.accent)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(Palette.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
