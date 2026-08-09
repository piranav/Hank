// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "HankEvents",
  platforms: [.macOS(.v26)],
  products: [.library(name: "HankEvents", targets: ["HankEvents"])],
  dependencies: [.package(path: "../HankKernel")],
  targets: [
    .target(
      name: "HankEvents",
      dependencies: ["HankKernel"],
      swiftSettings: [.swiftLanguageMode(.v6)],
      linkerSettings: [
        .linkedFramework("AppKit"),
        .linkedFramework("Carbon"),
      ]
    ),
    .testTarget(
      name: "HankEventsTests",
      dependencies: ["HankEvents"],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
  ]
)
