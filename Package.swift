// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DiskWatch",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "DiskWatch"),
        .testTarget(name: "DiskWatchTests", dependencies: ["DiskWatch"]),
    ]
)
