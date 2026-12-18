// swift-tools-version: 5.10
import PackageDescription

let appSources = [
    "App.swift", "Workspace.swift", "Captions.swift", "Editor.swift", "Panels.swift",
    "Render.swift", "Viewer.swift", "Speech.swift", "SpeechUI.swift"
]

let package = Package(
    name: "SubCraft",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "vendor/WhisperKit")
    ],
    targets: [
        .executableTarget(
            name: "SubCraft",
            dependencies: [
                .product(name: "WhisperKit", package: "WhisperKit")
            ],
            path: "source",
            exclude: ["Check.swift", "WindowCheck.swift", "SpeechCheck.swift", "art.py", "lake.jpg", "SubCraft.iconset"],
            sources: appSources
        )
    ],
    swiftLanguageVersions: [.v5]
)
