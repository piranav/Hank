// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "HankSecrets",
  platforms: [.macOS(.v26)],
  products: [.library(name: "HankSecrets", targets: ["HankSecrets"])],
  targets: [
    .target(
      name: "HankSecrets",
      linkerSettings: [.linkedFramework("Security")]
    ),
    .testTarget(name: "HankSecretsTests", dependencies: ["HankSecrets"]),
  ]
)
