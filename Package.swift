// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EarHop",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "EarHopCore"),
        .executableTarget(name: "EarHop", dependencies: ["EarHopCore"]),
        .executableTarget(name: "EarHopProbe", dependencies: ["EarHopCore"]),
        .testTarget(name: "EarHopCoreTests", dependencies: ["EarHopCore"]),
    ]
)
