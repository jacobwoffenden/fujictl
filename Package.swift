// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "fujictl",
  platforms: [.macOS(.v14)],
  products: [.library(name: "FujiKit", targets: ["FujiKit"])],
  dependencies: [
    .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.5.0"),
    .package(url: "https://github.com/jpsim/Yams.git", from: "6.0.0"),
  ],
  targets: [
    .target(name: "FujiKit", dependencies: ["Yams"]),
    .executableTarget(
      name: "fujictl",
      dependencies: [
        "FujiKit", .product(name: "ArgumentParser", package: "swift-argument-parser"),
      ]),
    .testTarget(name: "FujiKitTests", dependencies: ["FujiKit", "Yams"]),
  ]
)
