// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Progression",
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "Progression", targets: ["Progression"])],
    targets: [
        .target(name: "Progression"),
        .testTarget(name: "ProgressionTests", dependencies: ["Progression"]),
    ]
)
