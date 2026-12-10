// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NearbyActions",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ProximityCore", targets: ["ProximityCore"]),
        .executable(name: "NearbyActions", targets: ["NearbyActions"])
    ],
    targets: [
        .target(name: "ProximityCore"),
        .executableTarget(name: "NearbyActions", dependencies: ["ProximityCore"]),
        .testTarget(name: "ProximityCoreTests", dependencies: ["ProximityCore"])
    ]
)