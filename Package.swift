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
        // Named apart from the CLI: the two binaries share a folder on a
        // case-insensitive disk. scripts/build-app.sh bundles it as Cullhawk.app.
        .executable(name: "CullhawkApp", targets: ["CullhawkApp"]),
    ],
    targets: [
        .target(name: "CullhawkCore"),
        .executableTarget(name: "cullhawk", dependencies: ["CullhawkCore"]),
        .executableTarget(name: "CullhawkApp", dependencies: ["CullhawkCore"]),
        .testTarget(name: "CullhawkCoreTests", dependencies: ["CullhawkCore"]),
    ]
)
