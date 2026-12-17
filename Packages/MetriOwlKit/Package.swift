// swift-tools-version: 6.2

import PackageDescription

// One local package, one module per layer and area (design.md, decision 3):
//   Core          API client, sign-in, keychain, push decryption, cache, capabilities. No UI.
//   Strings       The string catalog (English and German) shared by the app and its extensions.
//   DesignSystem  Colours, rings, trend lines, the owl, "as of" labels, appearance setting.
//   Connect, Home, Reviews, Support, Metrics, Search, Settings, Notifications   one module per area.
//   AppShell      Navigation (tabs, sidebar), launch animation, app lock; ties the areas together.
let strictSwift: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "MetriOwlKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v26)],
    products: [
        .library(name: "Core", targets: ["Core"]),
        .library(name: "Strings", targets: ["Strings"]),
        .library(name: "DesignSystem", targets: ["DesignSystem"]),
        .library(name: "AppShell", targets: ["AppShell"]),
        .library(name: "WidgetData", targets: ["WidgetData"]),
        .library(name: "Telemetry", targets: ["Telemetry"]),
    ],
    dependencies: [
        // The maker's own SDK: usage analytics and "Help and Feedback" (design.md, decision 17).
        .package(url: "https://github.com/entttom/metriowl-swift", exact: "0.3.1"),
    ],
    targets: [
        .target(name: "Core", dependencies: ["Strings"], swiftSettings: strictSwift),
        .target(name: "Strings", resources: [.process("Resources")], swiftSettings: strictSwift),
        .target(
            name: "DesignSystem",
            dependencies: ["Core", "Strings"],
            swiftSettings: strictSwift),
        .target(name: "Connect", dependencies: ["Core", "Strings", "DesignSystem"], swiftSettings: strictSwift),
        .target(name: "Home", dependencies: ["Core", "Strings", "DesignSystem"], swiftSettings: strictSwift),
        .target(name: "Reviews", dependencies: ["Core", "Strings", "DesignSystem"], swiftSettings: strictSwift),
        .target(name: "Support", dependencies: ["Core", "Strings", "DesignSystem"], swiftSettings: strictSwift),
        .target(name: "Metrics", dependencies: ["Core", "Strings", "DesignSystem"], swiftSettings: strictSwift),
        .target(
            name: "Search", dependencies: ["Core", "Strings", "DesignSystem", "Reviews", "Support"],
            swiftSettings: strictSwift),
        .target(name: "Notifications", dependencies: ["Core", "Strings", "DesignSystem"], swiftSettings: strictSwift),
        // Widgets, the control and shortcuts: loading in the widget's process, what each widget shows, the intents.
        .target(name: "WidgetData", dependencies: ["Core", "Strings", "DesignSystem"], swiftSettings: strictSwift),
        .target(
            name: "Telemetry",
            dependencies: [
                "Core", "Strings", "DesignSystem",
                .product(name: "MetriOwl", package: "metriowl-swift"),
                .product(name: "MetriOwlSupportUI", package: "metriowl-swift"),
            ],
            swiftSettings: strictSwift),
        .target(
            name: "Settings",
            dependencies: ["Core", "Strings", "DesignSystem", "Notifications", "Telemetry"],
            swiftSettings: strictSwift),
        .target(
            name: "AppShell",
            dependencies: [
                "Core", "Strings", "DesignSystem", "Connect", "Home", "Reviews", "Support", "Metrics", "Search",
                "Settings", "Notifications", "Telemetry",
            ],
            swiftSettings: strictSwift),
        .testTarget(
            name: "CoreTests",
            dependencies: ["Core"],
            swiftSettings: strictSwift),
        .testTarget(name: "StringsTests", dependencies: ["Strings"], swiftSettings: strictSwift),
        .testTarget(name: "DesignSystemTests", dependencies: ["DesignSystem", "Strings"], swiftSettings: strictSwift),
        .testTarget(name: "AppShellTests", dependencies: ["AppShell", "DesignSystem"], swiftSettings: strictSwift),
        .testTarget(name: "HomeTests", dependencies: ["Home", "Core"], swiftSettings: strictSwift),
        .testTarget(name: "ReviewsTests", dependencies: ["Reviews", "Core"], swiftSettings: strictSwift),
        .testTarget(name: "SupportTests", dependencies: ["Support", "Core"], swiftSettings: strictSwift),
        .testTarget(name: "MetricsTests", dependencies: ["Metrics", "Core", "DesignSystem", "Strings"], swiftSettings: strictSwift),
        .testTarget(name: "SearchTests", dependencies: ["Search", "Core"], swiftSettings: strictSwift),
        .testTarget(name: "TelemetryTests", dependencies: ["Telemetry", "Core"], swiftSettings: strictSwift),
        .testTarget(name: "WidgetDataTests", dependencies: ["WidgetData", "Core", "Strings"], swiftSettings: strictSwift),
        .testTarget(
            name: "NotificationsTests", dependencies: ["Notifications", "Core", "Strings"], swiftSettings: strictSwift),
    ]
)
