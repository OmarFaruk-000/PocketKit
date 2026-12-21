// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "PocketKit",
    platforms: [
        .macOS("15.6")
    ],
    products: [
        .library(
            name: "PocketKitCore",
            targets: ["PocketKitCore"]),
    ],
    targets: [
        .target(
            name: "PocketKitCore",
            dependencies: [],
            path: "PocketKit",
            exclude: ["PocketKitApp.swift", "Assets.xcassets", "PocketKit.entitlements", "Info.plist"]
        ),
        .testTarget(
            name: "PocketKitTests",
            dependencies: ["PocketKitCore"],
            path: "PocketKitTests"
        ),
    ]
)
