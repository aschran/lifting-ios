// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WorkoutCore",
    platforms: [.iOS("27.0"), .watchOS("27.0"), .macOS(.v15)],
    products: [.library(name: "WorkoutCore", targets: ["WorkoutCore"])],
    dependencies: [.package(path: "../Progression")],
    targets: [
        .target(name: "WorkoutCore", dependencies: ["Progression"]),
        .testTarget(name: "WorkoutCoreTests", dependencies: ["WorkoutCore"]),
    ]
)
