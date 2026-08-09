// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "HankAI",
  platforms: [.macOS(.v26)],
  products: [.library(name: "HankAI", targets: ["HankAI"])],
  dependencies: [.package(path: "../HankSecrets")],
  targets: [
    .target(
      name: "HankAI",
      dependencies: [.product(name: "HankSecrets", package: "HankSecrets")],
      linkerSettings: [.linkedFramework("FoundationModels")]
    ),
    .testTarget(name: "HankAITests", dependencies: ["HankAI", "HankSecrets"]),
  ]
)
