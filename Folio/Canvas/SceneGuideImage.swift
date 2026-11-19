import CoreGraphics
import FolioCore

/// 장면의 구도 가이드 레이어를 캔버스 크기 RGBA(미리 곱한 알파)로 그린다.
/// 카메라를 끄는 동안 메인 스레드 밖에서 다시 그리므로 UIKit을 쓰지 않는다.
nonisolated enum SceneGuideImage {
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
    // 굵기는 긴 변 3840 px 캔버스 기준이다.
    let unit = max(guide.canvasSize.width, guide.canvasSize.height) / 3840
    let ordered = guide.strokes.enumerated().sorted {
      (depth($0.element), GuidePencil.layer($0.element.kind), $0.offset)
        < (depth($1.element), GuidePencil.layer($1.element.kind), $1.offset)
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
      for stroke in ordered where stroke.points.count >= 2 {
        var ink = GuideInk.of(stroke.kind, isBehind: stroke.isBehind)
        ink.width *= unit
        GuidePencil.draw(ctx, stroke.points, closed: stroke.closed, ink: ink)
      }
    }
    return (bytes, w, h)
  }
}

/// 설정화 기초선과 장면 구도 가이드가 같이 쓰는 연필 획 그리기.
nonisolated enum GuidePencil {
  /// 같은 깊이 안에서 아래에 깔 것부터: 머리카락·안쪽 보조선·관절 → 얼굴 세부 → 손발 → 팔다리·몸통 → 머리 윤곽.
  /// 굵은 윤곽이 가는 보조선 위에 오게 한다.
  static func layer(_ kind: GuideStroke.Kind) -> Int {
    switch kind {
    case .composition, .horizon, .floor: 0
    case .hair, .construction, .joint: 1
    case .faceCross, .headDetail: 2
    case .hand, .foot: 3
    case .limb, .torso: 4
    case .head: 5
    case .actionLine: 6
    }
  }

  /// 연필 선은 굵기가 변하는 윤곽을 칠하고, 점선과 자로 그은 선(구도선·바닥)은 고른 굵기로 긋는다.
  static func draw(_ ctx: CGContext, _ points: [CGPoint], closed: Bool, ink: GuideInk) {
    guard points.count >= 2 else { return }
    let color = CGColor(srgbRed: ink.red, green: ink.green, blue: ink.blue, alpha: ink.alpha)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    if ink.dashed {
      ctx.setStrokeColor(color)
      ctx.setLineWidth(ink.width * 0.85)
      let dash = ink.dash
      for piece in dashSegments(points, closed: closed, on: dash.on, off: dash.off) {
        ctx.addLines(between: piece)
      }
      ctx.strokePath()
    } else if ink.pencil {
      let outline = pencilOutline(points, closed: closed, width: ink.width)
      guard outline.count >= 3 else { return }
      ctx.setFillColor(color)
      ctx.addLines(between: outline)
      ctx.closePath()
      // 닫힌 선의 띠는 안팎 두 겹이라, 감는 수로 칠해야 가운데가 비고 띠만 칠해진다.
      ctx.fillPath(using: .winding)
    } else {
      ctx.setStrokeColor(color)
      ctx.setLineWidth(ink.width)
      ctx.addLines(between: points)
      if closed { ctx.closePath() }
      ctx.strokePath()
    }
  }
}
