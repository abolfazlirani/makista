// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MakistaKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MakistaKit", targets: ["MakistaKit"]),
        // The trackpad and the Dock's journal. The App Store edition is linked without it.
        .library(name: "PadKit", targets: ["PadKit"]),
    ],
    targets: [
        .target(name: "MakistaKit"),
        .target(name: "PadKit", dependencies: ["MakistaKit"]),
        .testTarget(name: "MakistaKitTests", dependencies: ["MakistaKit", "PadKit"]),
    ]
)
