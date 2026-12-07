// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DockBuddy",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "DockBuddy",
            path: "Sources/DockBuddy",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "DockBuddyTests",
            dependencies: ["DockBuddy"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
