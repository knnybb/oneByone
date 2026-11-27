// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TutorVoiceNative",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "TutorVoiceKit",
            targets: ["TutorVoiceKit"]
        ),
        .executable(
            name: "TutorVoice",
            targets: ["TutorVoiceApp"]
        )
    ],
    targets: [
        .target(
            name: "TutorVoiceKit",
            path: "Sources",
            exclude: ["App"]
        ),
        .executableTarget(
            name: "TutorVoiceApp",
            dependencies: ["TutorVoiceKit"],
            path: "Sources/App"
        ),
        .testTarget(
            name: "TutorVoiceKitTests",
            dependencies: ["TutorVoiceKit"]
        )
    ]
)
