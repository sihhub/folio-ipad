import CoreGraphics
import CoreText
import FolioCore
import Foundation

/// 메카·소품 설정의 기초선(명세 8단계)을 RGBA(미리 곱한 알파)로 그린다: 칸 경계 · 모눈 · 바닥선 · 가운데 선 · 크기 비교 사람(손)과
/// 칸 위 글자. 자리는 모두 FolioCore `DesignGuide`가 정하고 여기서는 칠하기만 한다. 썸네일도 쓰므로 UIKit을 쓰지 않는다.
nonisolated enum DesignGuideImage {
  private static let blue = (0.184, 0.365, 0.541)

  private static func color(_ alpha: Double) -> CGColor {
    CGColor(srgbRed: blue.0, green: blue.1, blue: blue.2, alpha: alpha)
  }

  /// 크기 비교 사람은 옅게 — 물건을 그리는 선보다 앞에 나서지 않게.
  static let figureAlpha = 0.55

  static func render(_ document: DesignDocument, scale: Double = 1) -> (
    rgba: [UInt8], width: Int, height: Int
  ) {
    let guide = DesignGuide(size: document.size)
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
      for kind in [DesignGuideLine.Kind.grid, .center, .floor, .border] {
        stroke(ctx, guide.panels.flatMap { $0.lines.filter { $0.kind == kind } }, kind: kind)
      }
      // 사람 선 굵기는 설정화 기초선(키 2160 px)에 견준 크기를 따른다 — 작은 사람에 설정화 굵기를 쓰면 선이 뭉친다.
      let widthScale = min(
        max(guide.scale * DesignGuide.personHeight / Format.figureHeight, 0.35), 2)
      for panel in guide.panels {
        drawFigure(ctx, panel, widthScale: widthScale)
        drawLabels(ctx, panel, gridLabel: guide.gridLabel)
      }
    }
    return (bytes, w, h)
  }

  private static func stroke(
    _ ctx: CGContext, _ lines: [DesignGuideLine], kind: DesignGuideLine.Kind
  ) {
    guard !lines.isEmpty else { return }
    let (alpha, width, dash): (Double, Double, [CGFloat]) =
      switch kind {
      case .grid: (0.16, 3, [])
      case .center: (0.45, 3, [16, 12])
      case .floor: (0.85, 6, [])
      case .border: (0.22, 2, [])
      }
    ctx.setStrokeColor(color(alpha))
    ctx.setLineWidth(width)
    ctx.setLineDash(phase: 0, lengths: dash)
    for line in lines {
      ctx.move(to: line.from)
      ctx.addLine(to: line.to)
    }
    ctx.strokePath()
    ctx.setLineDash(phase: 0, lengths: [])
  }

  private static func drawFigure(_ ctx: CGContext, _ panel: DesignPanelGuide, widthScale: Double) {
    let ordered = panel.figure.enumerated().sorted {
      (GuidePencil.layer($0.element.kind), $0.offset)
        < (GuidePencil.layer($1.element.kind), $1.offset)
    }.map(\.element)
    ctx.saveGState()
    ctx.clip(to: panel.rect)
    for stroke in ordered {
      var ink = GuideInk.of(stroke.kind)
      ink.width *= widthScale
      ink.alpha *= figureAlpha
      GuidePencil.draw(ctx, stroke.points, closed: stroke.closed, ink: ink)
    }
    ctx.restoreGState()
  }

  /// 칸 이름(왼쪽 위)과 모눈 간격(오른쪽 위). 화면에 맞춘 캔버스에서도 읽히게 설정화 칸 이름(40 px)보다 크게 — 모눈 간격을 읽어야
  /// 크기를 잴 수 있다. 위쪽 모눈 밖 자리(높이 120 px)에 들어간다.
  private static func drawLabels(_ ctx: CGContext, _ panel: DesignPanelGuide, gridLabel: String) {
    let baseline = 86.0
    drawText(
      ctx, panel.view.label, font: GuideImage.font(size: 56, semibold: true), color: color(1),
      at: CGPoint(x: panel.rect.minX + 28, y: baseline), alignRight: false)
    drawText(
      ctx, gridLabel, font: GuideImage.font(size: 52, semibold: true), color: color(0.85),
      at: CGPoint(x: panel.rect.maxX - 28, y: baseline), alignRight: true)
  }

  private static func drawText(
    _ ctx: CGContext, _ text: String, font: CTFont, color: CGColor, at point: CGPoint,
    alignRight: Bool
  ) {
    let attributes: [NSAttributedString.Key: Any] = [
      NSAttributedString.Key(kCTFontAttributeName as String): font,
      NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
    ]
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(string: text, attributes: attributes))
    let width = CTLineGetTypographicBounds(line, nil, nil, nil)
    ctx.saveGState()
    // 캔버스 좌표는 아래로 늘어나므로 글자만 다시 뒤집어 바로 세운다.
    ctx.textMatrix = .identity
    ctx.translateBy(x: alignRight ? point.x - width : point.x, y: point.y)
    ctx.scaleBy(x: 1, y: -1)
    ctx.textPosition = .zero
    CTLineDraw(line, ctx)
    ctx.restoreGState()
  }
}
