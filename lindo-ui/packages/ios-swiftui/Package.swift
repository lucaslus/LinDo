// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LindoUI",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
    ],
    products: [
        .library(
            name: "LindoUI",
            targets: ["LindoUI"]
        ),
    ],
    targets: [
        .target(
            name: "LindoUI",
            path: "Sources/LindoUI"
        ),
        .testTarget(
            name: "LindoUITests",
            dependencies: ["LindoUI"],
            path: "Tests/LindoUITests"
        ),
    ]
)
