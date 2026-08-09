// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "HankBuiltins",
  platforms: [.macOS(.v26)],
  products: [.library(name: "HankBuiltins", targets: ["HankBuiltins"])],
  dependencies: [
    .package(path: "../HankKernel"),
    .package(path: "../HankStore"),
    .package(path: "../HankAX"),
  ],
  targets: [
    .target(
      name: "HankBuiltins",
      dependencies: ["HankKernel", "HankStore", "HankAX"],
      resources: [.process("Resources")],
      swiftSettings: [.swiftLanguageMode(.v6)],
      linkerSettings: [
        .linkedFramework("AppKit"),
        .linkedFramework("CoreServices"),
        .linkedFramework("QuickLookUI"),
        .linkedFramework("Vision"),
        .linkedFramework("IOBluetooth"),
        .linkedFramework("CoreAudio"),
        .linkedFramework("CoreWLAN"),
        .linkedFramework("IOKit"),
      ]
    ),
    .testTarget(
      name: "HankBuiltinsTests",
      dependencies: [
        "HankBuiltins",
        .product(name: "HankKernel", package: "HankKernel"),
        .product(name: "HankAX", package: "HankAX"),
      ],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
  ]
)
