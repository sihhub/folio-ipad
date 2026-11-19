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
  private static var figureDetail: CGColor { color((0.412, 0.373, 0.333), 0.55) }
  /// 관절 표시는 윤곽과 다른 따뜻한 색으로 — 마디가 많은 손에서도 윤곽선과 섞이지 않게.
  private static var jointMark: CGColor { color((0.663, 0.388, 0.275), 0.8) }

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
      #if DEBUG
        zoomForDemo(ctx)
      #endif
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
    let details = CGMutablePath()
    let joints = CGMutablePath()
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
      case .detail(let points, let closed):
        if closed {
          addSmoothClosed(details, points.map(toPx))
        } else {
          addSmoothOpen(details, points.map(toPx))
        }
      case .joint(let c, let r):
        let center = toPx(c)
        joints.addEllipse(
          in: CGRect(
            x: center.x - r * unit, y: center.y - r * unit, width: 2 * r * unit,
            height: 2 * r * unit))
      }
    }
    ctx.saveGState()
    // 팔다리를 범위 끝까지 늘이면 칸을 넘을 수 있다 — 옆 칸 그림과 겹치지 않게 제 칸 안에만 그린다.
    ctx.clip(to: panel.rect)
    ctx.setFillColor(figureFill)
    ctx.setStrokeColor(figureLine)
    ctx.setLineWidth(4)
    ctx.setLineJoin(.round)
    ctx.setLineCap(.round)
    ctx.addPath(head)
    ctx.drawPath(using: .fillStroke)
    ctx.saveGState()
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
    // 세부 선은 머리 위에도 긋는다 — 옆 칸의 귀는 머리 윤곽 안에 있다.
    ctx.setLineWidth(2.5)
    ctx.setStrokeColor(figureDetail)
    ctx.addPath(details)
    ctx.strokePath()
    ctx.setStrokeColor(jointMark)
    ctx.addPath(joints)
    ctx.strokePath()
    ctx.restoreGState()
  }

  /// 열린 선도 닫힌 윤곽과 같은 2차 곡선으로 — 처음과 끝 점은 그대로 지난다.
  private static func addSmoothOpen(_ path: CGMutablePath, _ points: [CGPoint]) {
    guard let first = points.first, points.count > 1 else { return }
    path.move(to: first)
    if points.count > 2 {
      for i in 1..<(points.count - 1) {
        let next = points[i + 1]
        let end =
          i == points.count - 2
          ? next : CGPoint(x: (points[i].x + next.x) / 2, y: (points[i].y + next.y) / 2)
        path.addQuadCurve(to: end, control: points[i])
      }
    } else {
      path.addLine(to: points[1])
    }
  }

  #if DEBUG
    /// 시뮬레이터에서 손·발·머리를 크게 보려고: 실행 인자 `-guideZoom x,y,w,h`(캔버스 px)의 사각형을 캔버스에 꽉 채운다.
    private static func zoomForDemo(_ ctx: CGContext) {
      guard
        let text = UserDefaults.standard.string(forKey: "guideZoom"),
        case let v = text.split(separator: ",").compactMap({ Double($0) }), v.count == 4,
        v[2] > 0, v[3] > 0
      else { return }
      let (cw, ch) = (Double(Format.canvasWidth), Double(Format.canvasHeight))
      let s = min(cw / v[2], ch / v[3])
      ctx.translateBy(x: cw / 2, y: ch / 2)
      ctx.scaleBy(x: s, y: s)
      ctx.translateBy(x: -(v[0] + v[2] / 2), y: -(v[1] + v[3] / 2))
    }
  #endif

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
