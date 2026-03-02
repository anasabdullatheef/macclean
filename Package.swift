// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "macclean",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "macclean", path: "Sources")
    ]
)
