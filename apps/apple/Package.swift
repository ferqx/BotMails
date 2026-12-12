// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BotMailsCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "BotMailsCore", targets: ["BotMailsCore"])],
    targets: [
        .target(name: "BotMailsCore"),
        .testTarget(name: "BotMailsCoreTests", dependencies: ["BotMailsCore"]),
    ]
)
