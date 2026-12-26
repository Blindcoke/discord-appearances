// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DiscordAppearances",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "DiscordAppearances", path: "Sources")]
)
