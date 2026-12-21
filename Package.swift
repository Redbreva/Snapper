// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Snapper",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SnapperCore", targets: ["SnapperCore"]),
        .executable(name: "SnapperApp", targets: ["SnapperApp"]),
    ],
    dependencies: [
        .package(url: "https://github.com/Redbreva/BBCGameKit.git", from: "1.1.1"),
    ],
    targets: [
        .target(
            name: "SnapperCore",
            dependencies: [
                .product(name: "BBCHighScores", package: "BBCGameKit"),
            ],
            path: "Sources/SnapperCore"
        ),
        .executableTarget(
            name: "SnapperApp",
            dependencies: [
                "SnapperCore",
                .product(name: "BBCController", package: "BBCGameKit"),
                .product(name: "BBCFrame", package: "BBCGameKit"),
                .product(name: "BBCIconMask", package: "BBCGameKit"),
                .product(name: "BBCAppShell", package: "BBCGameKit"),
            ],
            path: "Sources/SnapperApp"
        ),
        .testTarget(
            name: "SnapperCoreTests",
            dependencies: [
                "SnapperCore",
                .product(name: "BBCController", package: "BBCGameKit"),
            ],
            path: "Tests/SnapperCoreTests"
        ),
    ]
)
