// swift-tools-version: 6.0
import PackageDescription

// Cullhawk deliberately has no third-party dependencies: everything is built on
// the Swift standard library and Apple system frameworks (ImageIO, CoreGraphics,
// Vision), which ship with macOS.
let package = Package(
    name: "Cullhawk",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "CullhawkCore", targets: ["CullhawkCore"]),
        .executable(name: "cullhawk", targets: ["cullhawk"]),
    ],
    targets: [
        .target(name: "CullhawkCore"),
        .executableTarget(name: "cullhawk", dependencies: ["CullhawkCore"]),
        .testTarget(name: "CullhawkCoreTests", dependencies: ["CullhawkCore"]),
    ]
)
