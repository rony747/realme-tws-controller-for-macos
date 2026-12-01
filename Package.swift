// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BudsMenu",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "BudsMenu",
            path: "Sources/BudsMenu",
            // IOBluetooth predates Sendable and every callback here arrives on the main
            // run loop, so strict concurrency checking would be pure ceremony.
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
