// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EarHop",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "EarHopCore"),
        .target(name: "EarHopBluetooth", dependencies: ["EarHopCore"]),
        .executableTarget(name: "EarHop", dependencies: ["EarHopCore", "EarHopBluetooth"]),
        .executableTarget(name: "EarHopProbe", dependencies: ["EarHopCore", "EarHopBluetooth"]),
        .testTarget(name: "EarHopCoreTests", dependencies: ["EarHopCore"]),
    ]
)
