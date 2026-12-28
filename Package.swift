// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DualSenseTrackpad",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "DualSenseTrackpad", targets: ["DualSenseTrackpad"])
    ],
    targets: [
        .executableTarget(
            name: "DualSenseTrackpad",
            path: "Sources/DualSenseTrackpad",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "DualSenseTrackpadTests",
            dependencies: ["DualSenseTrackpad"],
            path: "Tests/DualSenseTrackpadTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
