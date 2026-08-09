// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "HankStore",
  platforms: [.macOS(.v26)],
  products: [.library(name: "HankStore", targets: ["HankStore"])],
  dependencies: [
    .package(path: "../HankKernel"),
    .package(path: "../HankAX"),
    .package(path: "../HankAI"),
    .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.11.1"),
  ],
  targets: [
    .target(
      name: "HankStore",
      dependencies: [
        .product(name: "HankKernel", package: "HankKernel"),
        .product(name: "HankAX", package: "HankAX"),
        .product(name: "HankAI", package: "HankAI"),
        .product(name: "GRDB", package: "GRDB.swift"),
      ],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
    .testTarget(
      name: "HankStoreTests",
      dependencies: [
        "HankStore",
        .product(name: "HankKernel", package: "HankKernel"),
        .product(name: "HankAX", package: "HankAX"),
        .product(name: "HankAI", package: "HankAI"),
      ],
      swiftSettings: [.swiftLanguageMode(.v6)]
    ),
  ]
)
