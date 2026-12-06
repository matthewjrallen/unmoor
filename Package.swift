// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Unmoor",
    platforms: [.macOS(.v14)],
    products: [.library(name: "UnmoorCore", targets: ["UnmoorCore"])],
    targets: [
        .target(name: "UnmoorCore"),
        .executableTarget(name: "UnmoorCoreTests", dependencies: ["UnmoorCore"], path: "Tests/UnmoorCoreTests")
    ]
)
