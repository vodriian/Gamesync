// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GameSyncCore",
    platforms: [
        .macOS(.v15),
        .iOS(.v18)
    ],
    products: [
        .library(
            name: "GameSyncCore",
            targets: ["GameSyncCore"]
        )
    ],
    targets: [
        .target(
            name: "GameSyncCore",
            resources: [
                .copy("Resources/Fixtures")
            ]
        ),
        .testTarget(
            name: "GameSyncCoreTests",
            dependencies: ["GameSyncCore"]
        )
    ]
)
