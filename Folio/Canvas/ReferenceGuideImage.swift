import CoreGraphics
import FolioCore

/// 참고 구도(명세 6단계 「이 구도로 시작하기」)를 이미 그린 가이드 그림 위에 얹는다. 가이드와 한 장으로 깔려야
/// 가이드 줄 하나로 함께 숨기고 불투명도를 바꿀 수 있다. 메인 스레드 밖에서 그리므로 UIKit을 쓰지 않는다.
nonisolated enum ReferenceGuideImage {
  /// `image`는 캔버스를 `image.width ÷ canvas.width` 배율로 줄인 RGBA(미리 곱한 알파).
  static func overlay(
    _ guide: ReferenceGuide?, canvas: (width: Int, height: Int),
    on image: inout (rgba: [UInt8], width: Int, height: Int)
  ) {
    guard let guide, guide.isVisible, image.width > 0, image.height > 0, canvas.width > 0 else {
      return
    }
    let size = CGSize(width: canvas.width, height: canvas.height)
    let strokes = referenceGuideStrokes(guide, canvasSize: size)
    guard !strokes.isEmpty else { return }
    let (w, h) = (image.width, image.height)
    let scale = Double(w) / Double(canvas.width)
    // 굵기는 긴 변 3840 px 캔버스 기준이다(장면 가이드와 같다).
    let unit = Double(max(canvas.width, canvas.height)) / 3840
    image.rgba.withUnsafeMutableBytes { buffer in
      guard
        let ctx = CGContext(
          data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return }
      ctx.translateBy(x: 0, y: CGFloat(h))
      ctx.scaleBy(x: scale, y: -scale)
      for stroke in strokes where stroke.points.count >= 2 {
        var ink = stroke.ink
        ink.width *= unit
        GuidePencil.draw(ctx, stroke.points, closed: stroke.closed, ink: ink)
      }
    }
  }
}
