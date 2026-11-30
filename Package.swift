// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FeishuShot",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "FeishuShot", targets: ["FeishuShot"])
    ],
    targets: [
        .target(
            name: "SystemSettingsKit",
            path: "ThirdParty/PermissionFlow/Sources/SystemSettingsKit"
        ),
        .target(
            name: "PermissionFlow",
            dependencies: ["SystemSettingsKit"],
            path: "ThirdParty/PermissionFlow/Sources/PermissionFlow",
            resources: [.process("Resources")]
        ),
        .executableTarget(
            name: "FeishuShot",
            dependencies: [
                "PermissionFlow"
            ],
            path: "Sources/FeishuShot",
            exclude: ["App/Info.plist"],
            resources: [.copy("Resources/ScrollCaptureHelp")],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("AVKit"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Vision"),
                .linkedFramework("VisionKit"),
                .linkedFramework("CoreImage"),
                .linkedFramework("ImageIO"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("Carbon"),
                .linkedFramework("VideoToolbox"),
                .linkedLibrary("z"),
            ]
        ),
        .testTarget(name: "FeishuShotTests", dependencies: ["FeishuShot"], path: "Tests/FeishuShotTests"),
    ]
)
