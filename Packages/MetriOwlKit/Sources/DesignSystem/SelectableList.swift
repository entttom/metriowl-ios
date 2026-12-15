import SwiftUI

/// A list whose links pick the detail of a split view on large screens, and push as usual in a stack (spec
/// mobile/app-experience, "Große Bildschirme").
public struct SelectableList<Value: Hashable, Content: View>: View {
    var selection: Binding<Value?>?
    var content: Content

    public init(selection: Binding<Value?>?, @ViewBuilder content: () -> Content) {
        self.selection = selection
        self.content = content()
    }

    public var body: some View {
        if let selection {
            List(selection: selection) { content }
        } else {
            List { content }
        }
    }
}
