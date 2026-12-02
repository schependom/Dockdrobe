// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DockSwitch",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "DockCore"),
        .executableTarget(
            name: "DockSwitch",
            dependencies: ["DockCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "DockCoreTests", dependencies: ["DockCore"]),
    ]
)
