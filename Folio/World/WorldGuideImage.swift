import CoreGraphics
import FolioCore

/// 「이 구도로 그리기」: 지금 카메라 시점의 선(덩어리 윤곽·모서리, 거리에 따라 옅어지는 선, 지평선, 바닥 격자, 소실점
/// 원근선)을 캔버스 크기 RGBA(미리 곱한 알파)로 굳힌다. `Renderer.setGuide(rgba:width:height:)`에 그대로 넣는다.
/// 3840 px 캔버스 한 장에 iPad에서 0.1초 남짓 걸려서 메인 스레드 밖에서 부른다.
nonisolated enum WorldGuideImage {
  static func render(world: World, camera: WorldCameraState, canvasSize: CGSize, scale: Double = 1)
    -> (rgba: [UInt8], width: Int, height: Int)
  {
    WorldGuideRaster.render(worldGuide(world, camera: camera, canvasSize: canvasSize), scale: scale)
  }
}
