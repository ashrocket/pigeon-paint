// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RoostDraw",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "RoostDraw",
            path: "Sources/RoostDraw"
        )
    ]
)
