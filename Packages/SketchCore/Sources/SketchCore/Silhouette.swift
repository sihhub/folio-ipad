import CoreGraphics
import Foundation

/// x는 칸 중심에서 오른쪽(+), y는 발바닥에서 위로 잰 높이. 둘 다 머리 높이 배수.
public typealias FigurePoint = CGPoint

public enum FigureShape: Sendable, Equatable {
  case ellipse(center: FigurePoint, rx: Double, ry: Double)
  case polygon([FigurePoint])
}

// 키에 대한 팔 마디 길이 비율 — 사람 평균에 가깝게 잡은 그리기 보조값.
private let upperArm = 0.186
private let forearm = 0.146
private let hand = 0.108

public struct ArmLine: Sendable, Equatable {
  public let shoulder: FigurePoint
  public let wrist: FigurePoint
}

public func armLine(view: PanelView, lines: HeightLines) -> ArmLine {
  let rad = Format.armAngleDegrees * .pi / 180
  let reach = (upperArm + forearm) * lines.heads
  // 옆에서 보면 팔은 정면 평면 안에서 벌어지므로 세로로 줄어든 길이만 보인다.
  let shoulder = FigurePoint(x: view == .side ? 0.04 : 0.75, y: lines.shoulder)
  let dx = view == .side ? 0 : sin(rad) * reach
  return ArmLine(
    shoulder: shoulder,
    wrist: FigurePoint(x: shoulder.x + dx, y: shoulder.y - cos(rad) * reach))
}

private func arm(view: PanelView, lines: HeightLines, mirror: Bool) -> [FigurePoint] {
  let rad = Format.armAngleDegrees * .pi / 180
  let h = lines.heads
  let start = armLine(view: view, lines: lines).shoulder
  let along = view == .side ? CGVector(dx: 0, dy: -cos(rad)) : CGVector(dx: sin(rad), dy: -cos(rad))
  let across = CGVector(dx: -along.dy, dy: along.dx)
  let wrist = (upperArm + forearm) * h
  let stations: [(along: Double, halfWidth: Double)] = [
    (-0.1, 0.17), (upperArm * h, 0.12), (wrist, 0.085), (wrist + hand * h * 0.4, 0.12),
    (wrist + hand * h, 0.03),
  ]
  func at(_ t: Double, _ w: Double) -> FigurePoint {
    FigurePoint(
      x: start.x + along.dx * t + across.dx * w, y: start.y + along.dy * t + across.dy * w)
  }
  let points =
    stations.map { at($0.along, $0.halfWidth) }
    + stations.reversed().map { at($0.along, -$0.halfWidth) }
  return mirror ? points.map { FigurePoint(x: -$0.x, y: $0.y) } : points
}

private func mirrored(_ rightHalf: [FigurePoint], middle: FigurePoint) -> [FigurePoint] {
  rightHalf + [middle] + rightHalf.reversed().map { FigurePoint(x: -$0.x, y: $0.y) }
}

private func frontBody(_ l: HeightLines) -> [FigurePoint] {
  let (c, s, cr, k) = (l.chin, l.shoulder, l.crotch, l.knee)
  let (chest, waist) = l.guide
  let ankle = l.heads * 0.04
  let p = { (x: Double, y: Double) in FigurePoint(x: x, y: y) }
  return mirrored(
    [
      p(0.16, c + 0.04), p(0.18, s + 0.22), p(0.7, s + 0.12), p(0.93, s - 0.02),
      p(0.85, s - (s - chest) * 0.5), p(0.72, chest), p(0.58, waist), p(0.75, cr + 0.15),
      p(0.68, cr - 0.5), p(0.5, k), p(0.5, k * 0.65), p(0.36, ankle), p(0.42, 0), p(0.14, 0),
      p(0.17, ankle), p(0.2, k * 0.65), p(0.17, k), p(0.1, cr - 0.5),
    ], middle: p(0, cr))
}

private func sideBody(_ l: HeightLines) -> [FigurePoint] {
  let (c, s, cr, k) = (l.chin, l.shoulder, l.crotch, l.knee)
  let (chest, waist) = l.guide
  let ankle = l.heads * 0.04
  let heel = 0.24
  let toe = heel - l.heads * 0.15
  let p = { (x: Double, y: Double) in FigurePoint(x: x, y: y) }
  return [
    p(-0.12, c + 0.05), p(-0.14, s + 0.12), p(-0.42, chest + 0.15), p(-0.5, chest),
    p(-0.38, waist), p(-0.44, cr + 0.3), p(-0.32, cr), p(-0.36, cr - 0.6), p(-0.26, k),
    p(-0.2, k * 0.5), p(-0.14, ankle), p(toe + 0.25, ankle * 0.45), p(toe, 0.04),
    p(toe + 0.05, 0), p(heel - 0.04, 0), p(heel + 0.02, 0.08), p(0.12, ankle + 0.15),
    p(0.3, k * 0.7), p(0.2, k), p(0.3, cr - 0.6), p(0.4, cr - 0.15), p(0.5, cr + 0.15),
    p(0.3, waist), p(0.42, chest + 0.1), p(0.42, s - 0.1), p(0.22, s + 0.3), p(0.18, c + 0.2),
  ]
}

// 명세의 맨몸 기준대로 머리 끝·발바닥에 정확히 닿아야 실루엣과 높이선이 같은 뜻이 된다.
public func silhouette(view: PanelView, lines: HeightLines) -> [FigureShape] {
  let h = lines.heads
  if view == .side {
    return [
      .ellipse(center: FigurePoint(x: 0.06, y: h - 0.5), rx: 0.46, ry: 0.5),
      .polygon(sideBody(lines)),
      .polygon(arm(view: .side, lines: lines, mirror: false)),
    ]
  }
  return [
    .ellipse(center: FigurePoint(x: 0, y: h - 0.5), rx: 0.4, ry: 0.5),
    .polygon(frontBody(lines)),
    .polygon(arm(view: view, lines: lines, mirror: false)),
    .polygon(arm(view: view, lines: lines, mirror: true)),
  ]
}

public func bounds(of shapes: [FigureShape]) -> CGRect {
  var points: [FigurePoint] = []
  for shape in shapes {
    switch shape {
    case .ellipse(let c, let rx, let ry):
      points += [FigurePoint(x: c.x - rx, y: c.y - ry), FigurePoint(x: c.x + rx, y: c.y + ry)]
    case .polygon(let p):
      points += p
    }
  }
  let xs = points.map(\.x)
  let ys = points.map(\.y)
  guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else {
    return .null
  }
  return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
}
