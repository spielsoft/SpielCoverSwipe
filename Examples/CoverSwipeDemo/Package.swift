// swift-tools-version: 6.0
// Copyright 2026 Ian Spielman
// SPDX-License-Identifier: Apache-2.0

import PackageDescription

// A macOS demo app for SpielCoverSwipe. Run it from the package root with
// `swift run --package-path Examples/CoverSwipeDemo`.
let package = Package(
    name: "CoverSwipeDemo",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../..")],
    targets: [
        .executableTarget(
            name: "CoverSwipeDemo",
            dependencies: [.product(name: "SpielCoverSwipe", package: "SpielCoverSwipe")]
        ),
    ]
)
