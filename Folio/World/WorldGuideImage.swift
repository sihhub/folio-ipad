import CoreGraphics
import FolioCore

/// 세계관 스케치의 가이드 레이어를 캔버스 크기 RGBA(미리 곱한 알파)로 그린다. 3840 px 한 장에 iPad에서 0.1초 남짓 걸려서
/// 메인 스레드 밖에서 부른다.
nonisolated enum WorldGuideImage {
  /// 한 시점의 3D 선(덩어리 윤곽·모서리, 거리에 따라 옅어지는 선, 지평선, 바닥 격자, 소실점 원근선) — 명세 5단계 「깔리는 선」.
  static func render(world: World, camera: WorldCameraState, canvasSize: CGSize, scale: Double = 1)
    -> (rgba: [UInt8], width: Int, height: Int)
  {
    WorldGuideRaster.render(worldGuide(world, camera: camera, canvasSize: canvasSize), scale: scale)
  }

  /// 문서의 가이드: 「이 구도로 그리기」로 고정한 3D 구도의 선 위에 고른 구도선. 3D로 구도를 잡지 않은 문서는 구도선만.
  /// 카메라 값이 같으면 늘 같은 그림이라 가이드 픽셀은 저장하지 않고 열 때 다시 그린다.
  static func render(_ document: WorldDocument, scale: Double = 1)
    -> (rgba: [UInt8], width: Int, height: Int)
  {
    var composition = SceneGuideImage.render(worldGuide(document), scale: scale)
    guard let block = document.blockWorld, composition.width > 0, composition.height > 0 else {
      return composition
    }
    // 줄인 크기로 바로 계산한다 — 썸네일에 3840 px 깊이 버퍼를 쓰지 않게. 선 굵기는 캔버스 크기에 비례한다.
    let size = CGSize(width: composition.width, height: composition.height)
    let lines = WorldGuideRaster.render(
      worldGuide(block.resolvedWorld, camera: block.camera, canvasSize: size))
    guard lines.width == composition.width, lines.height == composition.height else {
      return composition
    }
    // 구도선을 3D 선 위에 얹는다(미리 곱한 알파의 over).
    for i in stride(from: 0, to: lines.rgba.count, by: 4) {
      let keep = 255 - Int(composition.rgba[i + 3])
      for c in 0..<4 {
        let under = Int(lines.rgba[i + c]) * keep / 255
        composition.rgba[i + c] = UInt8(min(255, Int(composition.rgba[i + c]) + under))
      }
    }
    return composition
  }
}
