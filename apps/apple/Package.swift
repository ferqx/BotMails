// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BotMailsCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "BotMailsCore", targets: ["BotMailsCore"])],
    targets: [
        .target(name: "BotMailsCore"),
        .target(name: "BotMailsDemo", dependencies: ["BotMailsCore"], path: "App/Model"),
        .testTarget(name: "BotMailsCoreTests", dependencies: ["BotMailsCore", "BotMailsDemo"]),
        .testTarget(name: "BotMailsDemoTests", dependencies: ["BotMailsDemo", "BotMailsCore"]),
    ]
)
