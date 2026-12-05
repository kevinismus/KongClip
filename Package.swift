// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KongClip",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "KongClip", targets: ["KongClip"])
    ],
    targets: [
        .target(name: "KongClipCore"),
        .executableTarget(name: "KongClip", dependencies: ["KongClipCore"]),
        .testTarget(name: "KongClipTests", dependencies: ["KongClipCore"])
    ]
)
