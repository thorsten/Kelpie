// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KelpieKit",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "KelpieKit", targets: ["KelpieKit"]),
        .library(name: "KelpieMacCore", targets: ["KelpieMacCore"]),
        .library(name: "KelpiePadCore", targets: ["KelpiePadCore"]),
    ],
    targets: [
        // Shared by both apps: protocol types, framing, space model, parser for `hc ls`.
        .target(name: "KelpieKit"),
        // Everything of the Mac app that has no user interface, so `swift test` covers it.
        .target(name: "KelpieMacCore", dependencies: ["KelpieKit"]),
        // The same for the iPad app. It builds for macOS too, for the tests.
        .target(name: "KelpiePadCore", dependencies: ["KelpieKit"]),
        .testTarget(name: "KelpieKitTests", dependencies: ["KelpieKit"]),
        .testTarget(name: "KelpieMacCoreTests", dependencies: ["KelpieMacCore"]),
        .testTarget(name: "KelpiePadCoreTests", dependencies: ["KelpiePadCore"]),
        .testTarget(name: "KelpieIntegrationTests", dependencies: ["KelpieMacCore", "KelpiePadCore"]),
    ],
    swiftLanguageModes: [.v6]
)
