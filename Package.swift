// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Trackpad2",
    platforms: [.macOS(.v14)],
    targets: [
        // C bridge to Apple's private MultitouchSupport.framework (loaded at runtime).
        .target(name: "MTShim"),
        .executableTarget(name: "Trackpad2", dependencies: ["MTShim"]),
        .testTarget(name: "Trackpad2Tests", dependencies: ["Trackpad2"]),
    ]
)
