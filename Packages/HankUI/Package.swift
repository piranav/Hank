// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "HankUI",
  platforms: [.macOS(.v26)],
  products: [.library(name: "HankUI", targets: ["HankUI"])],
  dependencies: [
    .package(path: "../HankKernel"),
    .package(path: "../HankWindowing"),
    .package(path: "../HankAX"),
    .package(path: "../HankAI"),
  ],
  targets: [
    .target(
      name: "HankUI",
      dependencies: ["HankKernel", "HankWindowing", "HankAX", "HankAI"],
      swiftSettings: [.swiftLanguageMode(.v6)],
      linkerSettings: [
        .linkedFramework("AppKit"),
        .linkedFramework("SwiftUI"),
      ]
    ),
    .testTarget(
      name: "HankUITests",
      dependencies: ["HankUI", .product(name: "HankKernel", package: "HankKernel")],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
  ]
)
