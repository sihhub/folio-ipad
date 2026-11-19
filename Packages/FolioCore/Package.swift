// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "FolioCore",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [.library(name: "FolioCore", targets: ["FolioCore"])],
  targets: [
    .target(name: "FolioCore"),
    .testTarget(name: "FolioCoreTests", dependencies: ["FolioCore"]),
  ]
)
