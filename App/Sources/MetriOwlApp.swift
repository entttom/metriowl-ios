import AppShell
import SwiftUI

@main
struct MetriOwlApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
        }
    }
}
