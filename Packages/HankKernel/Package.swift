// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "HankKernel",
  platforms: [.macOS(.v26)],
  products: [.library(name: "HankKernel", targets: ["HankKernel"])],
  targets: [
    .target(name: "HankKernel", swiftSettings: [.swiftLanguageMode(.v6)]),
    .testTarget(
      name: "HankKernelTests",
      dependencies: ["HankKernel"],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
  ]
)
