// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "VitalsBar",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "VitalsBar",
            path: "Sources/VitalsBar"
        )
    ]
)
