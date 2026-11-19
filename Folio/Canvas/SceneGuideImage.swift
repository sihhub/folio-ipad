import CoreGraphics
import FolioCore

/// 장면의 구도 가이드 레이어를 캔버스 크기 RGBA(미리 곱한 알파)로 그린다.
/// 카메라를 끄는 동안 메인 스레드 밖에서 다시 그리므로 UIKit을 쓰지 않는다.
nonisolated enum SceneGuideImage {
  struct Style {
    var color: (r: Double, g: Double, b: Double)
    var alpha: Double
    /// 3840 px 캔버스 기준.
    var width: Double
  }

  private static let frameBlue = (r: 0.184, g: 0.365, b: 0.541)
  private static let floorTeal = (r: 0.153, g: 0.478, b: 0.459)
  private static let accent = (r: 0.851, g: 0.216, b: 0.31)
  private static let body = (r: 0.38, g: 0.333, b: 0.29)

  /// 명세 「깔리는 선」의 진하기 순서: 행동선 > 머리·얼굴 > 몸통 > 팔다리·관절 > 머리 세부 > 손 > 발.
  /// 세부는 가늘게 — 손가락·발가락 선이 팔다리 윤곽보다 굵으면 덩어리가 먼저 읽히지 않는다. 구도선·바닥은 밑에 옅게 깐다.
  static func style(_ kind: GuideStroke.Kind, behind: Bool) -> Style {
    var style: Style
    switch kind {
    case .composition: style = Style(color: frameBlue, alpha: 0.32, width: 3)
    case .horizon: style = Style(color: frameBlue, alpha: 0.7, width: 6)
    case .floor: style = Style(color: floorTeal, alpha: 0.4, width: 3)
    case .actionLine: style = Style(color: accent, alpha: 0.9, width: 16)
    case .head: style = Style(color: body, alpha: 0.85, width: 7)
    case .faceCross: style = Style(color: body, alpha: 0.8, width: 6)
    case .torso: style = Style(color: body, alpha: 0.8, width: 6)
    case .limb: style = Style(color: body, alpha: 0.75, width: 6)
    case .joint: style = Style(color: body, alpha: 0.75, width: 5)
    case .headDetail: style = Style(color: body, alpha: 0.68, width: 4.5)
    case .hand: style = Style(color: body, alpha: 0.64, width: 4)
    case .foot: style = Style(color: body, alpha: 0.6, width: 4)
    }
    if behind { style.alpha *= 0.4 }
    return style
  }

  /// 아래에 깔 것부터: 구도·지평선·바닥 → 몸 뒤쪽 → 몸 앞쪽 → 행동선(맨 위).
  private static func depth(_ stroke: GuideStroke) -> Int {
    switch stroke.kind {
    case .composition, .horizon, .floor: 0
    case .actionLine: 3
    default: stroke.isBehind ? 1 : 2
    }
  }

  /// `scale`만큼 줄인 크기로 그린다(1이면 캔버스 크기). 돌려주는 크기도 함께 준다.
  static func render(_ guide: SceneGuide, scale: Double = 1) -> (
    rgba: [UInt8], width: Int, height: Int
  ) {
    let w = Int((guide.canvasSize.width * scale).rounded())
    let h = Int((guide.canvasSize.height * scale).rounded())
    guard w > 0, h > 0 else { return ([], 0, 0) }
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    let unit = max(guide.canvasSize.width, guide.canvasSize.height) / 3840
    let ordered = guide.strokes.enumerated().sorted {
      (depth($0.element), $0.offset) < (depth($1.element), $1.offset)
    }.map(\.element)
    bytes.withUnsafeMutableBytes { buffer in
      guard
        let ctx = CGContext(
          data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return }
      // 획 좌표는 캔버스 px(위가 0)라서 CoreGraphics의 아래 원점을 뒤집어 맞춘다. 줄인 크기도 같은 변환으로 맞춘다.
      ctx.translateBy(x: 0, y: CGFloat(h))
      ctx.scaleBy(x: scale, y: -scale)
      ctx.setLineCap(.round)
      ctx.setLineJoin(.round)
      for stroke in ordered where stroke.points.count >= 2 {
        let style = style(stroke.kind, behind: stroke.isBehind)
        let width = style.width * unit
        ctx.setStrokeColor(
          CGColor(
            srgbRed: style.color.r, green: style.color.g, blue: style.color.b, alpha: style.alpha))
        ctx.setLineWidth(width)
        ctx.setLineDash(phase: 0, lengths: stroke.isBehind ? [width * 3, width * 2.5] : [])
        ctx.addLines(between: stroke.points)
        if stroke.closed { ctx.closePath() }
        ctx.strokePath()
      }
    }
    return (bytes, w, h)
  }
}
