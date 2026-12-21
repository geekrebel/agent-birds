// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AgentBirds",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "AgentBirds", path: "Sources/AgentBirds")
    ]
)
