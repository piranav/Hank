// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "HankWindowing",
  platforms: [.macOS(.v26)],
  products: [.library(name: "HankWindowing", targets: ["HankWindowing"])],
  dependencies: [.package(path: "../HankKernel")],
  targets: [
    .target(
      name: "HankWindowing",
      dependencies: ["HankKernel"],
      swiftSettings: [.swiftLanguageMode(.v6)],
      linkerSettings: [
        .linkedFramework("AppKit"),
        .linkedFramework("Carbon"),
        .linkedFramework("OSLog"),
      ]
    ),
    .testTarget(
      name: "HankWindowingTests",
      dependencies: ["HankWindowing", .product(name: "HankKernel", package: "HankKernel")],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
  ]
)
