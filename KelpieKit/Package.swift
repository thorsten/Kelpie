// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KelpieKit",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "KelpieKit", targets: ["KelpieKit"]),
    ],
    targets: [
        .target(name: "KelpieKit"),
        .testTarget(name: "KelpieKitTests", dependencies: ["KelpieKit"]),
    ],
    swiftLanguageModes: [.v6]
)
