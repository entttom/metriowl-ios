import Strings
import SwiftUI

/// Light, dark or automatic, chosen in the app (global development standard). Automatic follows the system and is the
/// default; the choice survives a restart because it is stored in the shared defaults of the app group.
public enum Appearance: String, CaseIterable, Identifiable, Sendable {
    case automatic, light, dark

    public var id: String { rawValue }

    public var colorScheme: ColorScheme? {
        switch self {
        case .automatic: nil
        case .light: .light
        case .dark: .dark
        }
    }

    public var title: String {
        switch self {
        case .automatic: L("Automatic")
        case .light: L("Light")
        case .dark: L("Dark")
        }
    }

    public static let storageKey = "appearance"
}
