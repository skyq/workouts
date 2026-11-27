// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TrainingCore",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "TrainingCore", targets: ["TrainingCore"]),
    ],
    targets: [
        .target(name: "TrainingCore"),
        .testTarget(name: "TrainingCoreTests", dependencies: ["TrainingCore"]),
    ]
)
