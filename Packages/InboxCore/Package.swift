// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "InboxCore",
    platforms: [
        .iOS("27.0"),
        // macOS only so `swift test` runs on a Mac host.
        .macOS("27.0"),
    ],
    products: [
        .library(name: "InboxCore", targets: ["InboxCore"]),
    ],
    targets: [
        .target(name: "InboxCore"),
        .testTarget(name: "InboxCoreTests", dependencies: ["InboxCore"]),
    ]
)
