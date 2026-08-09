// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "HankWorkspace",
  platforms: [.macOS(.v26)],
  products: [
    .executable(name: "Hank", targets: ["HankApp"]),
    .executable(name: "HankChecks", targets: ["HankChecks"]),
  ],
  dependencies: [
    .package(path: "Packages/HankKernel"),
    .package(path: "Packages/HankStore"),
    .package(path: "Packages/HankBuiltins"),
    .package(path: "Packages/HankWindowing"),
    .package(path: "Packages/HankUI"),
    .package(path: "Packages/HankPermissions"),
    .package(path: "Packages/HankEvents"),
    .package(path: "Packages/HankAX"),
    .package(path: "Packages/HankSecrets"),
    .package(path: "Packages/HankAI"),
  ],
  targets: [
    .executableTarget(
      name: "HankApp",
      dependencies: [
        .product(name: "HankKernel", package: "HankKernel"),
        .product(name: "HankStore", package: "HankStore"),
        .product(name: "HankBuiltins", package: "HankBuiltins"),
        .product(name: "HankWindowing", package: "HankWindowing"),
        .product(name: "HankUI", package: "HankUI"),
        .product(name: "HankPermissions", package: "HankPermissions"),
        .product(name: "HankEvents", package: "HankEvents"),
        .product(name: "HankAX", package: "HankAX"),
        .product(name: "HankSecrets", package: "HankSecrets"),
        .product(name: "HankAI", package: "HankAI"),
      ],
      path: "App/Sources",
      swiftSettings: [.swiftLanguageMode(.v6)],
      linkerSettings: [
        .linkedFramework("AppKit"),
        .linkedFramework("ServiceManagement"),
        .linkedFramework("CoreWLAN"),
        .linkedFramework("IOBluetooth"),
        .linkedFramework("CoreAudio"),
        .linkedFramework("AVFoundation"),
        .linkedFramework("Speech"),
        .linkedFramework("ScreenCaptureKit"),
        .linkedFramework("IOKit"),
      ]
    ),
    .executableTarget(
      name: "HankChecks",
      dependencies: [
        .product(name: "HankKernel", package: "HankKernel"),
        .product(name: "HankStore", package: "HankStore"),
        .product(name: "HankBuiltins", package: "HankBuiltins"),
        .product(name: "HankAX", package: "HankAX"),
        .product(name: "HankAI", package: "HankAI"),
      ],
      path: "Tools/HankChecks",
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
    .testTarget(
      name: "HankIntegrationTests",
      dependencies: [
        .product(name: "HankKernel", package: "HankKernel"),
        .product(name: "HankStore", package: "HankStore"),
        .product(name: "HankBuiltins", package: "HankBuiltins"),
        .product(name: "HankAX", package: "HankAX"),
        .product(name: "HankAI", package: "HankAI"),
      ],
      path: "Tests/HankIntegrationTests",
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
  ]
)
