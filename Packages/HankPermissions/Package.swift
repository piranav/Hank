// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "HankPermissions",
  platforms: [.macOS(.v26)],
  products: [.library(name: "HankPermissions", targets: ["HankPermissions"])],
  dependencies: [.package(path: "../HankKernel")],
  targets: [
    .target(
      name: "HankPermissions",
      dependencies: ["HankKernel"],
      swiftSettings: [.swiftLanguageMode(.v6)],
      linkerSettings: [
        .linkedFramework("AppKit"),
        .linkedFramework("AVFoundation"),
        .linkedFramework("ApplicationServices"),
        .linkedFramework("Speech"),
      ]
    ),
    .testTarget(
      name: "HankPermissionsTests",
      dependencies: ["HankPermissions"],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
  ]
)
