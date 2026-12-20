// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Foxlet",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Foxlet", targets: ["Foxlet"]),
        .executable(name: "foxlet-bridge", targets: ["FoxletBridge"])
    ],
    targets: [
        .target(name: "FoxletCore"),
        .executableTarget(name: "Foxlet", dependencies: ["FoxletCore"]),
        .executableTarget(name: "FoxletBridge", dependencies: ["FoxletCore"]),
        .testTarget(name: "FoxletCoreTests", dependencies: ["FoxletCore"])
    ],
    swiftLanguageModes: [.v5]
)
