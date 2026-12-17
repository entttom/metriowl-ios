import Connect
import Core
import DesignSystem
import Notifications
import Strings
import SwiftUI
import WidgetKit

/// The top of the app: launch, start screen, or the signed-in areas; app lock and the cover in the app switcher.
public struct RootView: View {
    @State private var model: AppModel
    @AppStorage(Appearance.storageKey, store: AppGroup.defaults) private var appearance = Appearance.automatic
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(model: AppModel) {
        _model = State(initialValue: model)
    }

    public var body: some View {
        ZStack {
            switch model.phase {
            case .launching:
                LaunchCover()
            case .signedOut(let notice):
                ConnectView(model: model.connect, notice: notice)
            case .signedIn(let context):
                MainTabs(context: context, model: model, appearance: $appearance)
                    .environment(\.accountContext, context)
                    // Under the lock the content stays loaded (each area keeps its state) but is not drawn.
                    .opacity(LockCover.covers(lock: model.lock, active: scenePhase == .active) ? 0 : 1)
                    .accessibilityHidden(LockCover.covers(lock: model.lock, active: scenePhase == .active))
            }
            if case .signedIn = model.phase, model.notifications.showsPrimer {
                NotificationPrimerView(coordinator: model.notifications)
                    .transition(.move(edge: .bottom))
            }
            if case .signedIn = model.phase, LockCover.covers(lock: model.lock, active: scenePhase == .active) {
                LockCover(lock: model.lock, showsUnlock: model.lock.isLocked && scenePhase == .active)
                    .transition(.opacity)
            }
            if let style = model.launchStyle {
                LaunchAnimationView(style: style, targets: launchTargets) { model.finishLaunch() }
            }
            if model.isMock, let played = model.launchPlayed {
                // For the UI tests only: what the cold start showed and when "Today" had its rings.
                Text("\(played.rawValue) \(model.firstContentAfter.map { String(format: "%.3f", $0) } ?? "-")")
                    .font(.caption2)
                    .opacity(0.01)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("launch.played")
            }
        }
        .environment(
            \.launchRingReporter,
            LaunchRingReporter { [model] slot, circle, fraction in
                model.launchRing(slot, circle: circle, fraction: fraction)
            }
        )
        .onAppear { model.beginLaunch(reduceMotion: reduceMotion) }
        .tint(Palette.accent)
        .preferredColorScheme(appearance.colorScheme)
        .task { await model.start() }
        .onOpenURL { url in Task { await model.handle(url: url) } }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            if let url = activity.webpageURL { Task { await model.handle(url: url) } }
        }
        .onChange(of: scenePhase) { old, new in
            switch new {
            case .background:
                model.lock.didEnterBackground()
                // Back on the Home Screen the widgets show what changed in the app (spec mobile/app-widgets,
                // "Review in der App beantwortet").
                WidgetCenter.shared.reloadAllTimelines()
            case .active where old == .background || old == .inactive:
                model.lock.willEnterForeground()
                if old == .background { Task { await model.returnedToForeground() } }
            default:
                break
            }
        }
        .alert(
            L("Already signed in"),
            isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } })
        ) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(model.alert ?? "")
        }
    }
}

/// Same picture as the launch screen: the owl with closed eyes in the middle of the screen, not of the safe area.
struct LaunchCover: View {
    var body: some View {
        ZStack {
            Palette.background
            OwlView(eyesOpen: false)
                .frame(width: LaunchFrame.tileSide, height: LaunchFrame.tileSide)
                .accessibilityHidden(true)
        }
        .ignoresSafeArea()
    }
}

extension RootView {
    /// Both rings of "Today", once laid out; otherwise the owl only opens its eyes.
    var launchTargets: [LaunchFrame.Target] {
        guard let left = model.launchTargets[0], let right = model.launchTargets[1] else { return [] }
        return [left, right]
    }
}

/// Hides the content while locked and in the app switcher.
struct LockCover: View {
    let lock: AppLock
    let showsUnlock: Bool

    /// Spec mobile/app-connection, "App-Übersicht": with the lock on, the content is hidden as soon as the app is no
    /// longer active, so the system's snapshot for the app switcher shows only the owl.
    static func covers(lock: AppLock, active: Bool) -> Bool {
        lock.isEnabled && (lock.isLocked || !active)
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            VStack(spacing: 24) {
                OwlView(eyesOpen: false)
                    .frame(width: 96, height: 96)
                    .accessibilityHidden(true)
                if showsUnlock {
                    Text(L("MetriOwl is locked"))
                        .font(.title3.weight(.semibold))
                    Button(L("Unlock")) { Task { await lock.unlock() } }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .accessibilityIdentifier("lock.unlock")
                }
            }
        }
        // VoiceOver stays on the cover; the content below it is not read out.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .task(id: showsUnlock) {
            if showsUnlock { await lock.unlock() }
        }
    }
}
