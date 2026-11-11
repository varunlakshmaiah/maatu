// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Maatu",
    platforms: [.macOS(.v14)],
    dependencies: [
        // On-device speech for private mode (Phase 5).
        .package(url: "https://github.com/argmaxinc/argmax-oss-swift", from: "1.1.1"),
    ],
    targets: [
        .executableTarget(
            name: "Maatu",
            dependencies: [.product(name: "WhisperKit", package: "argmax-oss-swift")]
        ),
    ]
)
