// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "Foxkeeper",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "FoxkeeperCore", targets: ["FoxkeeperCore"]),
        .executable(name: "Foxkeeper", targets: ["FoxkeeperApp"]),
    ],
    targets: [
        // Settings files, Firefox's files, statuses and applying. No UI, fully unit-tested.
        .target(name: "FoxkeeperCore"),
        // Menu bar, window and folder permission.
        .executableTarget(name: "FoxkeeperApp", dependencies: ["FoxkeeperCore"]),
        .testTarget(name: "FoxkeeperCoreTests", dependencies: ["FoxkeeperCore"]),
    ],
    swiftLanguageModes: [.v6]
)
