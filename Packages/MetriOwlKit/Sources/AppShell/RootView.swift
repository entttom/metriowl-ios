import Core
import DesignSystem
import Strings
import SwiftUI

/// The top of the app: connect and sign in, or the four areas plus search.
public struct RootView: View {
    @AppStorage(Appearance.storageKey, store: AppGroup.defaults) private var appearance = Appearance.automatic

    public init() {}

    public var body: some View {
        MainTabs()
            .tint(Palette.accent)
            .preferredColorScheme(appearance.colorScheme)
    }
}
