import Foundation
import WidgetKit

/// The widgets the person placed and their push token, as WidgetKit reports them (spec mobile/app-widgets,
/// "Nur nötige Signale").
@MainActor
public protocol WidgetPlacement {
    func current() async -> (token: Data?, kinds: [String])
}

public struct SystemWidgetPlacement: WidgetPlacement {
    public init() {}

    public nonisolated func current() async -> (token: Data?, kinds: [String]) {
        let kinds = (try? await WidgetCenter.shared.currentConfigurations())?.map(\.kind) ?? []
        let token = await WidgetCenter.shared.currentPushInfo?.token
        return (token, Array(Set(kinds)).sorted())
    }
}

public struct NoWidgets: WidgetPlacement {
    public init() {}
    public func current() async -> (token: Data?, kinds: [String]) { (nil, []) }
}

/// Stands in for WidgetKit in tests and UI tests.
@MainActor
public final class MockWidgetPlacement: WidgetPlacement {
    public var token: Data?
    public var kinds: [String]

    public init(token: Data? = Data(repeating: 0x11, count: 32), kinds: [String] = []) {
        self.token = token
        self.kinds = kinds
    }

    public func current() async -> (token: Data?, kinds: [String]) { (token, kinds) }
}
