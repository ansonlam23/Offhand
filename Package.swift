// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Offhand",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Offhand", targets: ["Offhand"]),
        .executable(name: "offhandctl", targets: ["offhandctl"]),
    ],
    targets: [
        .target(name: "OffhandCore"),
        .executableTarget(name: "Offhand", dependencies: ["OffhandCore"]),
        .executableTarget(name: "offhandctl", dependencies: ["OffhandCore"]),
        .testTarget(name: "OffhandCoreTests", dependencies: ["OffhandCore"]),
    ]
)
