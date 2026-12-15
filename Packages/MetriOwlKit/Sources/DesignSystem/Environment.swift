import Core
import SwiftUI

public extension EnvironmentValues {
    /// The signed-in account, set by the app shell for every screen below it.
    @Entry var accountContext: AccountContext?
}
