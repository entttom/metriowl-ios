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
            }
            if case .signedIn = model.phase, model.notifications.showsPrimer {
                NotificationPrimerView(coordinator: model.notifications)
                    .transition(.move(edge: .bottom))
            }
            if case .signedIn = model.phase, model.lock.isEnabled, model.lock.isLocked || scenePhase != .active {
                LockCover(lock: model.lock, showsUnlock: model.lock.isLocked && scenePhase == .active)
                    .transition(.opacity)
            }
        }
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

/// Same picture as the launch screen: the owl with closed eyes on the page background.
struct LaunchCover: View {
    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            OwlView(eyesOpen: false)
                .frame(width: 120, height: 120)
                .accessibilityHidden(true)
        }
    }
}

/// Hides the content while locked and in the app switcher.
struct LockCover: View {
    let lock: AppLock
    let showsUnlock: Bool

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
        .task(id: showsUnlock) {
            if showsUnlock { await lock.unlock() }
        }
    }
}
