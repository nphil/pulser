// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "InboxStore",
    platforms: [
        .iOS("27.0"),
        // macOS only so `swift test` runs on a Mac host.
        .macOS("27.0"),
    ],
    products: [
        .library(name: "InboxStore", targets: ["InboxStore"]),
        .library(name: "InboxSync", targets: ["InboxSync"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.12.1"),
        .package(path: "../InboxCore"),
    ],
    targets: [
        .target(name: "InboxStore", dependencies: [
            .product(name: "GRDB", package: "GRDB.swift"),
            "InboxCore",
        ]),
        .target(name: "InboxSync", dependencies: ["InboxStore", "InboxCore"]),
        .testTarget(name: "InboxStoreTests", dependencies: ["InboxStore"]),
        .testTarget(name: "InboxSyncTests", dependencies: ["InboxSync", "InboxStore", "InboxCore"]),
    ]
)
