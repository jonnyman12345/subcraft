// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WhisperKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "WhisperKit", targets: ["WhisperKit"])
    ],
    targets: [
        .target(
            name: "ArgmaxCore",
            path: "Sources/ArgmaxCore",
            swiftSettings: [.enableExperimentalFeature("StrictConcurrency")]
        ),
        .target(
            name: "WhisperKit",
            dependencies: ["ArgmaxCore"],
            path: "Sources/WhisperKit",
            swiftSettings: [.enableExperimentalFeature("StrictConcurrency")]
        )
    ],
    swiftLanguageVersions: [.v5]
)
