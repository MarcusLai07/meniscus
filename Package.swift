// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "menubar-fluid",
    platforms: [.macOS(.v15)],
    targets: [
        // Accessibility helpers shared by the tools.
        .target(name: "FluidAX", path: "Sources/FluidAX", swiftSettings: [.swiftLanguageMode(.v5)]),
        // Read-only: lists what the menu bar shows. Changes nothing.
        .executableTarget(
            name: "observe", dependencies: ["FluidAX"], path: "Sources/observe",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Read-only: logs Accessibility notifications as they arrive.
        .executableTarget(
            name: "watch", dependencies: ["FluidAX"], path: "Sources/watch",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Small, reversible experiments on the live bar.
        .executableTarget(
            name: "probe", dependencies: ["FluidAX"], path: "Sources/probe",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // The second round of experiments for the engine design (docs/ENGINE.md).
        .executableTarget(
            name: "lab", dependencies: ["FluidAX"], path: "Sources/lab",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
