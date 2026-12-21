// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Progression",
    platforms: [.iOS("27.0"), .watchOS("27.0"), .macOS(.v15)],
    products: [.library(name: "Progression", targets: ["Progression"])],
    targets: [
        .target(name: "Progression"),
        .testTarget(name: "ProgressionTests", dependencies: ["Progression"]),
    ]
)
