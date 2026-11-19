import CoreGraphics
import CoreText
import FolioCore
import Foundation

/// 원근 격자(명세 5단계 「원근 격자」)를 이미 그린 세계관 가이드 위에 얹는다. 가이드와 한 장으로 깔려야 가이드 줄 하나로
/// 함께 숨기고 불투명도를 바꿀 수 있다. 메인 스레드 밖에서 그리므로 UIKit을 쓰지 않는다.
nonisolated enum PerspectiveGridImage {
  /// `image`는 캔버스를 `image.width ÷ canvas.width` 배율로 줄인 RGBA(미리 곱한 알파).
  static func overlay(
    _ grid: PerspectiveGrid?, canvas: (width: Int, height: Int),
    on image: inout (rgba: [UInt8], width: Int, height: Int)
  ) {
    guard let grid, grid.isVisible, image.width > 0, image.height > 0, canvas.width > 0 else {
      return
    }
    let size = CGSize(width: canvas.width, height: canvas.height)
    let strokes = grid.strokes(canvasSize: size)
    let labels = grid.depthBandLabels(canvasSize: size)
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
      // 원근선을 먼저, 지평선·띠를 위에 — 구조선이 원근선에 묻히지 않게.
      let ordered = strokes.filter { $0.kind == .ray } + strokes.filter { $0.kind != .ray }
      for stroke in ordered where stroke.points.count >= 2 {
        var ink = stroke.ink
        ink.width *= unit
        GuidePencil.draw(ctx, stroke.points, closed: false, ink: ink)
      }
      for label in labels { draw(label.label, at: label.point, unit: unit, in: ctx) }
    }
  }

  /// 띠 이름. 캔버스 좌표(아래로 +)라 글자만 다시 뒤집어 세운다.
  private static func draw(_ text: String, at point: CGPoint, unit: Double, in ctx: CGContext) {
    let blue = GuideInk.pencilBlue
    let font = CTFontCreateUIFontForLanguage(.system, 42 * unit, nil)!
    let attributes: [NSAttributedString.Key: Any] = [
      NSAttributedString.Key(kCTFontAttributeName as String): font,
      NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(
        srgbRed: blue.0, green: blue.1, blue: blue.2, alpha: 0.6),
    ]
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(string: text, attributes: attributes))
    ctx.saveGState()
    ctx.textMatrix = .identity
    ctx.translateBy(x: point.x, y: point.y + 14 * unit)
    ctx.scaleBy(x: 1, y: -1)
    ctx.textPosition = .zero
    CTLineDraw(line, ctx)
    ctx.restoreGState()
  }
}
