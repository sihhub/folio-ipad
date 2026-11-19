import CoreGraphics
import CoreText
import FolioCore
import Foundation

/// 기초선 레이어(높이선·칸·실루엣)를 RGBA(미리 곱한 알파)로 그린다.
/// 비율 손잡이를 끄는 동안 메인 스레드 밖에서 다시 그리므로 UIKit을 쓰지 않는다.
nonisolated enum GuideImage {
  private static let blue = (r: 0.184, g: 0.365, b: 0.541)

  private static var line: CGColor { color(blue, 1) }
  private static var guide: CGColor { color(blue, 0.55) }
  private static var panelLine: CGColor { color(blue, 0.22) }
  private static var figureFill: CGColor { color((0.588, 0.549, 0.49), 0.16) }
  private static var figureLine: CGColor { color((0.412, 0.373, 0.333), 0.7) }

  private static func color(_ c: (Double, Double, Double), _ alpha: Double) -> CGColor {
    CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: alpha)
  }

  /// `scale`은 캔버스 px에 대한 배율이다. 1이면 캔버스 크기 그대로, 끄는 동안의 미리보기는 그보다 작게 그린다.
  static func render(proportions: ProportionSet, scale: Double = 1) -> (
    rgba: [UInt8], width: Int, height: Int
  ) {
    let w = Int((Double(Format.canvasWidth) * scale).rounded())
    let h = Int((Double(Format.canvasHeight) * scale).rounded())
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    bytes.withUnsafeMutableBytes { buffer in
      guard
        let ctx = CGContext(
          data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return }
      // 캔버스 좌표(위가 0)로 그린다.
      ctx.translateBy(x: 0, y: CGFloat(h))
      ctx.scaleBy(
        x: Double(w) / Double(Format.canvasWidth), y: -Double(h) / Double(Format.canvasHeight))
      for panel in Format.panels { drawFigure(ctx, panel: panel, proportions: proportions) }
      drawPanels(ctx)
      drawHeightLines(ctx, lines: proportions.lines)
    }
    return (bytes, w, h)
  }

  private static func drawPanels(_ ctx: CGContext) {
    ctx.setStrokeColor(panelLine)
    ctx.setLineWidth(2)
    for panel in Format.panels {
      ctx.setLineDash(phase: 0, lengths: [])
      vertical(ctx, x: panel.left, from: 0, to: Double(Format.canvasHeight))
      ctx.setLineDash(phase: 0, lengths: [12, 12])
      vertical(ctx, x: panel.centerX, from: Format.headTopY, to: Format.soleY)
    }
    ctx.setLineDash(phase: 0, lengths: [])
    for panel in Format.panels {
      drawText(
        ctx, panel.label, font: font(size: 40, semibold: true), color: line,
        baseline: CGPoint(x: panel.left + 24, y: 70), width: Format.panelWidth)
    }
  }

  private static func drawHeightLines(_ ctx: CGContext, lines: HeightLines) {
    let regular = font(size: 32, semibold: false)
    let semibold = font(size: 32, semibold: true)
    for item in lines.labeled {
      let y = Format.heightToY(item.height, heads: lines.heads)
      let isGuide = item.kind == .guide
      let color = isGuide ? guide : line
      ctx.setStrokeColor(color)
      ctx.setLineWidth(item.kind == .edge ? 6 : isGuide ? 3 : 4)
      ctx.setLineDash(phase: 0, lengths: isGuide ? [20, 14] : [])
      ctx.move(to: CGPoint(x: 0, y: y))
      ctx.addLine(to: CGPoint(x: Double(Format.canvasWidth), y: y))
      ctx.strokePath()
      drawText(
        ctx, "\(item.name) \(formatHeight(item.height))", font: isGuide ? regular : semibold,
        color: color, baseline: CGPoint(x: 16, y: y - 10), width: Format.labelGutter - 24)
    }
    ctx.setLineDash(phase: 0, lengths: [])
  }

  private static func font(size: CGFloat, semibold: Bool) -> CTFont {
    let base = CTFontCreateUIFontForLanguage(.system, size, nil)!
    guard semibold else { return base }
    // UIFont.Weight.semibold와 같은 값.
    let traits = [kCTFontWeightTrait: 0.3] as CFDictionary
    let descriptor = CTFontDescriptorCreateCopyWithAttributes(
      CTFontCopyFontDescriptor(base), [kCTFontTraitsAttribute: traits] as CFDictionary)
    return CTFontCreateWithFontDescriptor(descriptor, size, nil)
  }

  /// 선 이름 칸을 넘는 글자는 잘라 낸다 — 옆 칸의 그림 위로 번지지 않게.
  private static func drawText(
    _ ctx: CGContext, _ text: String, font: CTFont, color: CGColor, baseline: CGPoint,
    width: Double
  ) {
    let attributes: [NSAttributedString.Key: Any] = [
      NSAttributedString.Key(kCTFontAttributeName as String): font,
      NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
    ]
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(string: text, attributes: attributes))
    let size = CTFontGetSize(font)
    ctx.saveGState()
    ctx.clip(
      to: CGRect(x: baseline.x, y: baseline.y - size * 1.2, width: width, height: size * 1.6))
    // 캔버스 좌표는 아래로 늘어나므로 글자만 다시 뒤집어 바로 세운다.
    ctx.textMatrix = .identity
    ctx.translateBy(x: baseline.x, y: baseline.y)
    ctx.scaleBy(x: 1, y: -1)
    ctx.textPosition = .zero
    CTLineDraw(line, ctx)
    ctx.restoreGState()
  }

  private static func drawFigure(_ ctx: CGContext, panel: Panel, proportions: ProportionSet) {
    let heads = proportions.heads
    let unit = Format.headPx(heads: heads)
    let toPx = { (p: FigurePoint) in
      CGPoint(x: panel.centerX + p.x * unit, y: Format.heightToY(p.y, heads: heads))
    }
    let shapes = silhouette(view: panel.view, proportions: proportions)
    let head = CGMutablePath()
    let body = CGMutablePath()
    for shape in shapes {
      switch shape {
      case .ellipse(let c, let rx, let ry):
        let center = toPx(c)
        head.addEllipse(
          in: CGRect(
            x: center.x - rx * unit, y: center.y - ry * unit, width: rx * 2 * unit,
            height: ry * 2 * unit))
      case .polygon(let points):
        addSmoothClosed(body, clockwise(points.map(toPx)))
      }
    }
    ctx.saveGState()
    // 팔다리를 범위 끝까지 늘이면 칸을 넘을 수 있다 — 옆 칸 그림과 겹치지 않게 제 칸 안에만 그린다.
    ctx.clip(to: panel.rect)
    ctx.setFillColor(figureFill)
    ctx.setStrokeColor(figureLine)
    ctx.setLineWidth(4)
    ctx.setLineJoin(.round)
    ctx.addPath(head)
    ctx.drawPath(using: .fillStroke)
    // 목 윗부분이 얼굴 안에서 겹쳐 진해지거나 윤곽이 보이지 않게 머리 바깥만 칠한다.
    let outside = CGMutablePath()
    outside.addRect(Format.canvasRect)
    outside.addPath(head)
    ctx.addPath(outside)
    ctx.clip(using: .evenOdd)
    // 몸과 팔은 감는 방향을 맞춰 두어 한 번에 칠해야 겹친 곳이 진해지지 않는다.
    ctx.addPath(body)
    ctx.fillPath(using: .winding)
    ctx.addPath(body)
    ctx.strokePath()
    ctx.restoreGState()
  }

  /// 몸과 팔 다각형의 감는 방향을 하나로 맞춘다 — 방향이 다르면 겹친 곳이 구멍으로 남는다.
  private static func clockwise(_ points: [CGPoint]) -> [CGPoint] {
    var area = 0.0
    for i in points.indices {
      let a = points[i]
      let b = points[(i + 1) % points.count]
      area += a.x * b.y - b.x * a.y
    }
    return area >= 0 ? points : points.reversed()
  }

  /// 점 사이 중점을 지나는 2차 곡선 — 점들의 볼록 껍질을 벗어나지 않아 발바닥 0을 넘지 않는다.
  private static func addSmoothClosed(_ path: CGMutablePath, _ points: [CGPoint]) {
    let n = points.count
    func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
      CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }
    path.move(to: mid(points[n - 1], points[0]))
    for i in 0..<n {
      path.addQuadCurve(to: mid(points[i], points[(i + 1) % n]), control: points[i])
    }
    path.closeSubpath()
  }

  private static func vertical(_ ctx: CGContext, x: Double, from y0: Double, to y1: Double) {
    ctx.move(to: CGPoint(x: x, y: y0))
    ctx.addLine(to: CGPoint(x: x, y: y1))
    ctx.strokePath()
  }
}
