// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "ScreenFit",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CGVirtualDisplayBridge"),
        .executableTarget(name: "ScreenFit", dependencies: ["CGVirtualDisplayBridge"], path: "Sources/UUDisplay", exclude: ["UI"])
    ]
)
