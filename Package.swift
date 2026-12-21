// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WakeKeeper",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "WakeCore"),
        .executableTarget(name: "WakeKeeperApp", dependencies: ["WakeCore"]),
        .testTarget(name: "WakeCoreTests", dependencies: ["WakeCore"]),
    ],
    swiftLanguageModes: [.v5]
)
