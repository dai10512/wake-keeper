// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WakeKeeper",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "WakeKeeperApp", targets: ["WakeKeeperApp"]),
        .executable(name: "wake-guard", targets: ["WakeGuard"]),
    ],
    targets: [
        .target(name: "WakeCore"),
        .executableTarget(name: "WakeKeeperApp", dependencies: ["WakeCore"]),
        .executableTarget(name: "WakeGuard", dependencies: ["WakeCore"]),
        .testTarget(name: "WakeCoreTests", dependencies: ["WakeCore"]),
    ],
    swiftLanguageModes: [.v5]
)
