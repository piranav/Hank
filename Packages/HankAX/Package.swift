// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "HankAX",
  platforms: [.macOS(.v26)],
  products: [.library(name: "HankAX", targets: ["HankAX"])],
  dependencies: [.package(path: "../HankKernel")],
  targets: [
    .target(
      name: "HankAX",
      dependencies: ["HankKernel"],
      swiftSettings: [.swiftLanguageMode(.v6)],
      linkerSettings: [
        .linkedFramework("AppKit"),
        .linkedFramework("ApplicationServices"),
        .linkedFramework("CoreGraphics"),
        .linkedFramework("Carbon"),
        .linkedFramework("OSLog"),
      ]
    ),
    .testTarget(
      name: "HankAXTests",
      dependencies: ["HankAX"],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
  ]
)
