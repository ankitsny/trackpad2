// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Tracky",
    platforms: [.macOS(.v14)],
    targets: [
        // C bridge to Apple's private MultitouchSupport.framework (loaded at runtime).
        .target(name: "MTShim"),
        .executableTarget(name: "Tracky", dependencies: ["MTShim"]),
        .testTarget(name: "TrackyTests", dependencies: ["Tracky"]),
    ]
)
