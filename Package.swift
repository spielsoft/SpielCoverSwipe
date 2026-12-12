// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SpielCoverSwipe",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "SpielCoverSwipe", targets: ["SpielCoverSwipe"])],
    targets: [
        .target(name: "SpielCoverSwipe"),
        .testTarget(name: "SpielCoverSwipeTests", dependencies: ["SpielCoverSwipe"])
    ]
)
