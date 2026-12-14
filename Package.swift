// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DiskSee",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "DiskCore"),
        .executableTarget(name: "DiskSee", dependencies: ["DiskCore"]),
        .testTarget(name: "DiskCoreTests", dependencies: ["DiskCore"]),
        .testTarget(name: "DiskSeeTests", dependencies: ["DiskCore", "DiskSee"])
    ]
)
