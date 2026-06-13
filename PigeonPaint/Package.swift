// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PigeonPaint",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "PigeonPaint",
            path: "Sources/PigeonPaint"
        )
    ]
)
