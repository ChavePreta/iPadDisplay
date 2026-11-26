// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "IPadDisplay",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "CGVirtualDisplayPrivate",
            path: "Sources/CGVirtualDisplayPrivate",
            linkerSettings: [.linkedFramework("CoreGraphics"), .linkedFramework("Foundation")]
        ),
        .executableTarget(
            name: "IPadDisplay",
            dependencies: ["CGVirtualDisplayPrivate"],
            path: "Sources/IPadDisplay",
            resources: [.copy("Web")],
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("AppKit"),
                .linkedFramework("Network"),
                .linkedFramework("VideoToolbox"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(
            name: "IPadDisplayTests",
            dependencies: ["IPadDisplay"],
            path: "Tests/IPadDisplayTests"
        ),
    ]
)
