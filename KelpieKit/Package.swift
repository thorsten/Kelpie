// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KelpieKit",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "KelpieKit", targets: ["KelpieKit"]),
        .library(name: "KelpieMacCore", targets: ["KelpieMacCore"]),
    ],
    targets: [
        // Shared by both apps: protocol types, framing, space model, parser for `hc ls`.
        .target(name: "KelpieKit"),
        // Everything of the Mac app that has no user interface, so `swift test` covers it.
        .target(name: "KelpieMacCore", dependencies: ["KelpieKit"]),
        .testTarget(name: "KelpieKitTests", dependencies: ["KelpieKit"]),
        .testTarget(name: "KelpieMacCoreTests", dependencies: ["KelpieMacCore"]),
    ],
    swiftLanguageModes: [.v6]
)
