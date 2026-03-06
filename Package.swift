// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "STTLocal",
    platforms: [
        .macOS(.v14)
    ],
    dependencies: [
        .package(url: "https://github.com/argmaxinc/WhisperKit.git", from: "0.9.0"),
        .package(url: "https://github.com/soffes/HotKey.git", from: "0.2.1"),
    ],
    targets: [
        .executableTarget(
            name: "STTLocal",
            dependencies: ["WhisperKit", "HotKey"],
            path: "STTLocal",
            exclude: ["Resources"]
        )
    ]
)
