// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MonitorBar",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "MonitorBar",
            path: "Sources/MonitorBar"
        )
    ]
)
