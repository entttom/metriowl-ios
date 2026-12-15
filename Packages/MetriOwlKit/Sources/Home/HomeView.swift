import Core
import DesignSystem
import Strings
import SwiftUI

/// "Today" (spec mobile/app-home). Filled in by group 6.
public struct HomeView: View {
    let context: AccountContext

    public init(context: AccountContext) {
        self.context = context
    }

    public var body: some View {
        List {
            Section {
                Text(context.account.tenantName)
                    .font(.headline)
                    .accessibilityIdentifier("today.workspace")
            }
        }
        .navigationTitle(L("Today"))
    }
}
