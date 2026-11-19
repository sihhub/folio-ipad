// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "FolioCore",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [.library(name: "FolioCore", targets: ["FolioCore"])],
  targets: [
    // 구도 읽기(직선 찾기·소실점)와 마네킹 계산은 최적화하지 않으면 그림 한 장에 몇 초씩 걸린다. iPad에 디버그로 설치해도
    // 바로 쓸 수 있게 이 패키지는 디버그에서도 최적화한다(앱 쪽 디버깅은 그대로다).
    .target(name: "FolioCore", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
    .testTarget(
      name: "FolioCoreTests", dependencies: ["FolioCore"], resources: [.copy("Fixtures")]),
  ]
)
