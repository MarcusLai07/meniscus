// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "meniscus",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "meniscus", targets: ["App"]),
    ],
    targets: [
        // The app (docs/ENGINE.md stages 1 and 2): a background-only process that draws the
        // themed backdrop, the status pill, the covers and the first widget.
        .executableTarget(
            name: "App", dependencies: ["Engine", "BarModel"], path: "Sources/App",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Pure: the bar as data, identity, inferred layout, plans and themes. No AppKit.
        .target(name: "BarModel", path: "Sources/BarModel"),
        // Touches the system: Accessibility scans, the window list, actions, battery.
        .target(
            name: "Engine", dependencies: ["BarModel", "MeniscusAX"], path: "Sources/Engine",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "BarModelTests", dependencies: ["BarModel"], path: "Tests/BarModelTests"),

        // Accessibility helpers shared by the app and the tools.
        .target(name: "MeniscusAX", path: "Sources/MeniscusAX", swiftSettings: [.swiftLanguageMode(.v5)]),
        // Read-only: lists what the menu bar shows. Changes nothing.
        .executableTarget(
            name: "observe", dependencies: ["MeniscusAX"], path: "Sources/observe",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Read-only: logs Accessibility notifications as they arrive.
        .executableTarget(
            name: "watch", dependencies: ["MeniscusAX"], path: "Sources/watch",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Small, reversible experiments on the live bar.
        .executableTarget(
            name: "probe", dependencies: ["MeniscusAX"], path: "Sources/probe",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // The second round of experiments for the engine design (docs/ENGINE.md).
        .executableTarget(
            name: "lab", dependencies: ["MeniscusAX"], path: "Sources/lab",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
