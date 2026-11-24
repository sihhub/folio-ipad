import CoreGraphics
import FolioCore
import Foundation
import SwiftUI

/// 참고 스케치 겹침의 빛. 보기 화면(SwiftUI)과 카드 그림(CoreGraphics)이 같은 빛을 쓴다.
nonisolated enum ReferenceInk {
  typealias RGB = (r: Double, g: Double, b: Double)
  /// 지평선 — 스케치 자신의 가이드(파랑·청록)와 섞이지 않게 보라.
  static let violet: RGB = (0.72, 0.56, 1)
  /// 그림 속 사람의 왼쪽·오른쪽을 헷갈리지 않게 다른 빛으로.
  static let left: RGB = (0.42, 0.74, 1)
  static let right: RGB = (1, 0.56, 0.62)
  static let center: RGB = (1, 1, 1)

  static func of(_ joint: PoseJoint) -> RGB {
    joint.isLeft ? left : joint.isRight ? right : center
  }

  /// 뼈 하나의 빛: 한쪽 팔다리면 그쪽 빛, 몸통(목·골반을 잇는 뼈)은 흰빛.
  static func bone(_ a: PoseJoint, _ b: PoseJoint) -> RGB {
    a.isLeft || b.isLeft ? left : a.isRight || b.isRight ? right : center
  }

  static func color(_ c: RGB, _ alpha: Double = 1) -> Color {
    Color(red: c.r, green: c.g, blue: c.b).opacity(alpha)
  }

  static func cg(_ c: RGB, _ alpha: Double = 1) -> CGColor {
    CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: alpha)
  }
}

/// 참고 스케치 카드 그림: 원본 위에 그 탭의 가이드 선을 그려 둔 작은 JPEG(명세 「참고 스케치」 — 카드의 선은 늘 그려 둔다).
/// 그림 폴더에 캐시해 두고, 손으로 고치면 다시 그린다.
nonisolated enum ReferenceCards {
  /// 장면 카드(그림 전체)의 긴 변. 카드 폭 230pt쯤을 2배로.
  static let pictureLongSide = 720
  static let quality = 0.8

  // MARK: 장면

  /// 그림 전체 카드: 구도선·지평선·주인공 자리·사람 뼈대.
  static func sceneCard(
    url: URL, reading: CompositionReading, figures: PictureFigures?
  ) -> Data? {
    guard let image = ReferenceImageIO.image(url: url, maxPixel: pictureLongSide) else {
      return nil
    }
    let c = reading.current
    return render(image, scale: 1) { ctx, size in
      let unit = max(size.width, size.height) / 360
      func map(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }
      let grid = compositionLines(c.grid, size: size).map { [$0.0, $0.1] }
      stroke(ctx, grid, CGColor(gray: 1, alpha: 0.8), width: 1.1 * unit)
      drawHorizon(ctx, c, size: size, unit: unit)
      for figure in figures?.figures ?? [] {
        drawSkeleton(ctx, figure.joints, map: map, width: 1.8 * unit)
      }
      if let subject = c.subject.map(map) {
        let r = 7 * unit
        let ring = CGRect(x: subject.x - r, y: subject.y - r, width: 2 * r, height: 2 * r)
        ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.45))
        ctx.setLineWidth(3.6 * unit)
        ctx.strokeEllipse(in: ring)
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
        ctx.setLineWidth(1.8 * unit)
        ctx.strokeEllipse(in: ring)
      }
    }
  }

  /// 지평선은 그림 끝에서 끝까지 점선으로.
  private static func drawHorizon(
    _ ctx: CGContext, _ c: ReadComposition, size: CGSize, unit: Double
  ) {
    let strokes = referenceGuideStrokes(
      ReferenceGuide(name: "", composition: c, shows: [.horizon]), canvasSize: size)
    stroke(
      ctx, strokes.filter { $0.kind == .horizon }.map(\.points),
      ReferenceInk.cg(ReferenceInk.violet), width: 2.4 * unit, dash: [8 * unit, 4 * unit])
  }

  // MARK: 그리기

  private static func drawSkeleton(
    _ ctx: CGContext, _ joints: [PoseJoint: CGPoint], map: (CGPoint) -> CGPoint, width: Double
  ) {
    for (a, b) in PoseJoint.bones {
      guard let p = joints[a], let q = joints[b] else { continue }
      stroke(ctx, [[map(p), map(q)]], ReferenceInk.cg(ReferenceInk.bone(a, b), 0.95), width: width)
    }
  }

  /// 사진 위에서도 보이게 어두운 테두리를 먼저 긋는다. 옅게 깔리는 선은 테두리 없이 — 테두리가 더 눈에 띄어 엉켜 보인다.
  private static func stroke(
    _ ctx: CGContext, _ lines: [[CGPoint]], _ color: CGColor, width: Double,
    dash: [CGFloat] = [], outline: Bool = true
  ) {
    let paths = lines.filter { $0.count >= 2 }
    guard !paths.isEmpty else { return }
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setLineDash(phase: 0, lengths: dash)
    let passes =
      outline ? [(CGColor(gray: 0, alpha: 0.45), width + 2), (color, width)] : [(color, width)]
    for (c, w) in passes {
      ctx.setStrokeColor(c)
      ctx.setLineWidth(w)
      for line in paths {
        ctx.beginPath()
        ctx.addLines(between: line)
        ctx.strokePath()
      }
    }
    ctx.setLineDash(phase: 0, lengths: [])
  }

  /// 그림을 `scale`로 줄여 깔고, 위가 0인 좌표로 겹침을 그린 JPEG.
  private static func render(
    _ image: CGImage, scale: Double, overlay: (CGContext, CGSize) -> Void
  ) -> Data? {
    let width = max(1, Int((Double(image.width) * scale).rounded()))
    let height = max(1, Int((Double(image.height) * scale).rounded()))
    guard
      let ctx = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    let size = CGSize(width: width, height: height)
    // 투명한 곳은 캔버스 종이처럼 흰색으로.
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(CGRect(origin: .zero, size: size))
    ctx.interpolationQuality = .high
    ctx.draw(image, in: CGRect(origin: .zero, size: size))
    ctx.translateBy(x: 0, y: size.height)
    ctx.scaleBy(x: 1, y: -1)
    overlay(ctx, size)
    return ctx.makeImage().flatMap { ReferenceImageIO.jpeg($0, quality: quality) }
  }
}
