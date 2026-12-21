// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "MacBookLively",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "LivelyCore"),
        .executableTarget(name: "MacBookLively", dependencies: ["LivelyCore"]),
        .executableTarget(name: "LoopRenderer"),
        .testTarget(name: "LivelyCoreTests", dependencies: ["LivelyCore"]),
        .testTarget(name: "AppTests", dependencies: ["MacBookLively"], exclude: ["Fixtures"]),
    ]
)
