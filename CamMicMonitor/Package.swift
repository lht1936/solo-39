// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CamMicMonitor",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "CamMicMonitor",
            path: "CamMicMonitor"
        )
    ]
)
