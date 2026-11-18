import CoreGraphics
import SketchCore
import UIKit

/// 기초선 레이어(높이선·칸·실루엣)를 캔버스 크기 RGBA(미리 곱한 알파)로 그린다.
enum GuideImage {
  private static let line = UIColor(red: 0.184, green: 0.365, blue: 0.541, alpha: 1)
  private static let guide = UIColor(red: 0.184, green: 0.365, blue: 0.541, alpha: 0.55)
  private static let panelLine = UIColor(red: 0.184, green: 0.365, blue: 0.541, alpha: 0.22)
  private static let figureFill = UIColor(red: 0.588, green: 0.549, blue: 0.49, alpha: 0.16)
  private static let figureLine = UIColor(red: 0.412, green: 0.373, blue: 0.333, alpha: 0.7)

  static func render(heads: Double) -> [UInt8] {
    let w = Format.canvasWidth
    let h = Format.canvasHeight
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    bytes.withUnsafeMutableBytes { buffer in
      guard
        let ctx = CGContext(
          data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return }
      // 캔버스 좌표(위가 0)로 그리고, UIKit 글자 그리기도 같은 방향을 쓰게 뒤집는다.
      ctx.translateBy(x: 0, y: CGFloat(h))
      ctx.scaleBy(x: 1, y: -1)
      UIGraphicsPushContext(ctx)
      defer { UIGraphicsPopContext() }
      let lines = HeightLines.defaults(heads: heads)
      for panel in Format.panels { drawFigure(ctx, panel: panel, lines: lines) }
      drawPanels(ctx)
      drawHeightLines(ctx, lines: lines)
    }
    return bytes
  }

  private static func drawPanels(_ ctx: CGContext) {
    ctx.setStrokeColor(panelLine.cgColor)
    ctx.setLineWidth(2)
    for panel in Format.panels {
      ctx.setLineDash(phase: 0, lengths: [])
      vertical(ctx, x: panel.left, from: 0, to: Double(Format.canvasHeight))
      ctx.setLineDash(phase: 0, lengths: [12, 12])
      vertical(ctx, x: panel.centerX, from: Format.headTopY, to: Format.soleY)
    }
    ctx.setLineDash(phase: 0, lengths: [])
    let font = UIFont.systemFont(ofSize: 40, weight: .semibold)
    for panel in Format.panels {
      (panel.label as NSString).draw(
        at: CGPoint(x: panel.left + 24, y: 70 - font.ascender),
        withAttributes: [.font: font, .foregroundColor: line])
    }
  }

  private static func drawHeightLines(_ ctx: CGContext, lines: HeightLines) {
    for item in lines.labeled {
      let y = Format.heightToY(item.height, heads: lines.heads)
      let isGuide = item.kind == .guide
      let color = isGuide ? guide : line
      ctx.setStrokeColor(color.cgColor)
      ctx.setLineWidth(item.kind == .edge ? 6 : isGuide ? 3 : 4)
      ctx.setLineDash(phase: 0, lengths: isGuide ? [20, 14] : [])
      ctx.move(to: CGPoint(x: 0, y: y))
      ctx.addLine(to: CGPoint(x: Double(Format.canvasWidth), y: y))
      ctx.strokePath()
      let font = UIFont.systemFont(ofSize: 32, weight: isGuide ? .regular : .semibold)
      let text = "\(item.name) \(formatHeight(item.height))" as NSString
      text.draw(
        in: CGRect(x: 16, y: y - 10 - font.ascender, width: Format.labelGutter - 24, height: 44),
        withAttributes: [.font: font, .foregroundColor: color])
    }
    ctx.setLineDash(phase: 0, lengths: [])
  }

  private static func drawFigure(_ ctx: CGContext, panel: Panel, lines: HeightLines) {
    let unit = Format.headPx(heads: lines.heads)
    let toPx = { (p: FigurePoint) in
      CGPoint(x: panel.centerX + p.x * unit, y: Format.heightToY(p.y, heads: lines.heads))
    }
    let shapes = silhouette(view: panel.view, lines: lines)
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
    ctx.setFillColor(figureFill.cgColor)
    ctx.setStrokeColor(figureLine.cgColor)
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
