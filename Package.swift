// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Spindle",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Spindle", targets: ["Spindle"])
    ],
    targets: [
        .target(name: "SpindleCore"),
        .executableTarget(
            name: "Spindle",
            dependencies: ["SpindleCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .testTarget(name: "SpindleCoreTests", dependencies: ["SpindleCore"])
    ]
)
