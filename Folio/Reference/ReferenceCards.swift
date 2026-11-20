import CoreGraphics
import FolioCore
import Foundation
import SwiftUI

/// 참고 스케치 겹침의 빛. 보기 화면(SwiftUI)과 카드 그림(CoreGraphics)이 같은 빛을 쓴다.
nonisolated enum ReferenceInk {
  typealias RGB = (r: Double, g: Double, b: Double)
  /// 지평선·소실점·원근선 — 스케치 자신의 가이드(파랑·청록)와 섞이지 않게 보라.
  static let violet: RGB = (0.72, 0.56, 1)
  /// 건물 선은 원근선과 가르려고 조금 따뜻한 빛으로.
  static let building: RGB = (1, 0.78, 0.42)
  /// 그림 속 사람의 왼쪽·오른쪽을 헷갈리지 않게 다른 빛으로.
  static let left: RGB = (0.42, 0.74, 1)
  static let right: RGB = (1, 0.56, 0.62)
  static let center: RGB = (1, 1, 1)
  /// 행동선은 장면 가이드의 행동선과 같은 빨간 색연필 빛.
  static let action: RGB = (GuideInk.pencilRed.0, GuideInk.pencilRed.1, GuideInk.pencilRed.2)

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
  /// 캐릭터 카드(사람 하나)의 긴 변(px). 13인치 가로 여섯 줄 카드(폭 190pt쯤)를 2배로 또렷하게.
  static let figureLongSide = 760
  /// 세계관·장면 카드(그림 전체)의 긴 변. 카드 폭 230pt쯤을 2배로.
  static let pictureLongSide = 720
  static let quality = 0.8

  // MARK: 캐릭터

  /// 사람마다 카드 하나(`figures.people` 순서). 못 만든 사람은 nil.
  static func figureCards(url: URL, figures: PictureFigures) -> [Data?] {
    let aspect = figures.aspect
    let boxes = figures.figures.map { figureCardBox($0.box, aspect: aspect) }
    guard !boxes.isEmpty else { return [] }
    // 가장 작게 잘리는 사람도 긴 변이 `figureLongSide`쯤 나오게 원본을 넉넉히 읽는다(원본보다 크게 늘리지는 않는다).
    let fraction =
      boxes.map { max($0.width * aspect, $0.height) / max(aspect, 1) }.min() ?? 1
    let side = min(max(Int(Double(figureLongSide) / max(fraction, 0.05)), 1024), 4096)
    guard let image = ReferenceImageIO.image(url: url, maxPixel: side) else {
      return boxes.map { _ in nil }
    }
    return zip(boxes, figures.people).map { box, person in
      figureCard(image, box: box, person: person)
    }
  }

  private static func figureCard(_ image: CGImage, box: CGRect, person: PoseReading) -> Data? {
    let (w, h) = (Double(image.width), Double(image.height))
    let crop = CGRect(
      x: box.minX * w, y: box.minY * h, width: box.width * w, height: box.height * h
    )
    .integral.intersection(CGRect(x: 0, y: 0, width: w, height: h))
    guard crop.width >= 2, crop.height >= 2, let cut = image.cropping(to: crop) else { return nil }
    let scale = min(1, Double(figureLongSide) / max(crop.width, crop.height))
    return render(cut, scale: scale) { ctx, size in
      let s = size.width / crop.width
      func map(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x * w - crop.minX) * s, y: (p.y * h - crop.minY) * s)
      }
      let unit = max(size.width, size.height) / 300
      drawHeights(ctx, person.marks, map: map, unit: unit)
      drawSkeleton(ctx, person.joints, map: map, width: 2.2 * unit)
      let line = person.actionLine.map(map)
      stroke(ctx, [line], ReferenceInk.cg(ReferenceInk.action), width: 3.2 * unit)
    }
  }

  /// 등신 눈금: 머리 끝~발바닥 세로 자, 머리 하나마다 작은 눈금, 표시 점마다 짧은 가로 눈금.
  private static func drawHeights(
    _ ctx: CGContext, _ marks: [HeightMark: CGPoint], map: (CGPoint) -> CGPoint, unit: Double
  ) {
    guard let top = marks[.headTop].map(map), let sole = marks[.sole].map(map) else { return }
    let white = CGColor(gray: 1, alpha: 0.85)
    stroke(ctx, [[top, sole]], white, width: 1.4 * unit)
    let length = hypot(sole.x - top.x, sole.y - top.y)
    if let chin = marks[.chin].map(map), length > 0 {
      let step = hypot(chin.x - top.x, chin.y - top.y)
      let (ux, uy) = ((sole.x - top.x) / length, (sole.y - top.y) / length)
      var ticks: [[CGPoint]] = []
      var d = step
      while step > 2, d < length - 1 {
        let p = CGPoint(x: top.x + ux * d, y: top.y + uy * d)
        ticks.append([CGPoint(x: p.x - 3 * unit, y: p.y), CGPoint(x: p.x + 3 * unit, y: p.y)])
        d += step
      }
      stroke(ctx, ticks, white, width: 1.2 * unit)
    }
    let marked = HeightMark.allCases.compactMap { marks[$0].map(map) }
      .map { [CGPoint(x: $0.x - 6 * unit, y: $0.y), CGPoint(x: $0.x + 6 * unit, y: $0.y)] }
    stroke(ctx, marked, white, width: 1.6 * unit)
  }

  // MARK: 세계관 · 장면

  /// 그림 전체 카드. 세계관은 지평선·소실점·원근선·건물 선, 장면은 구도선·지평선·주인공 자리·사람 뼈대.
  static func pictureCard(
    url: URL, kind: ReferenceKind, reading: CompositionReading, figures: PictureFigures?
  ) -> Data? {
    guard let image = ReferenceImageIO.image(url: url, maxPixel: pictureLongSide) else {
      return nil
    }
    let c = reading.current
    return render(image, scale: 1) { ctx, size in
      let unit = max(size.width, size.height) / 360
      func map(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }
      switch kind {
      case .world:
        // 근거가 퍼진 소실점만 부채를 긋는다. 원근선은 옅고 가늘게, 건물 선은 진하게, 지평선은 또렷하게 — 초보가 한눈에
        // 「어디로 모이는지」를 읽게.
        let perspective = referencePerspective(reading, canvasSize: size)
        stroke(
          ctx, perspective.rays, ReferenceInk.cg(ReferenceInk.violet, 0.35), width: 0.6 * unit,
          outline: false)
        stroke(
          ctx, perspective.buildings.map { [map($0.extended.0), map($0.extended.1)] },
          ReferenceInk.cg(ReferenceInk.building, 0.3), width: 0.7 * unit, outline: false)
        stroke(
          ctx, perspective.buildings.map { [map($0.found.0), map($0.found.1)] },
          ReferenceInk.cg(ReferenceInk.building), width: 1.6 * unit)
        drawHorizon(ctx, c, size: size, unit: unit)
        drawPoints(ctx, perspective.points, size: size, unit: unit)
      case .story:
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
      case .character, .mecha, .prop:
        break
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

  /// 소실점은 작은 동그라미(그림 안에 있을 때만).
  private static func drawPoints(
    _ ctx: CGContext, _ points: [CGPoint], size: CGSize, unit: Double
  ) {
    let r = 3.6 * unit
    for p in points where CGRect(origin: .zero, size: size).contains(p) {
      let dot = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
      ctx.setFillColor(ReferenceInk.cg(ReferenceInk.violet))
      ctx.fillEllipse(in: dot)
      ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
      ctx.setLineWidth(1.4 * unit)
      ctx.strokeEllipse(in: dot)
    }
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
