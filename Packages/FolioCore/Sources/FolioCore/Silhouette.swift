import CoreGraphics
import Foundation

/// x는 칸 중심에서 오른쪽(+), y는 발바닥에서 위로 잰 높이. 둘 다 머리 높이 배수.
public typealias FigurePoint = CGPoint

public enum FigureShape: Sendable, Equatable {
  case ellipse(center: FigurePoint, rx: Double, ry: Double)
  case polygon([FigurePoint])
}

/// 낮은 등신일수록 몸 폭을 좁힌다 — 머리 폭은 그대로라 데포르메 캐릭터처럼 머리가 도드라진다.
func widthScale(_ heads: Double) -> Double {
  min(1, 0.6 + 0.1 * (heads - 3))
}

/// 팔·손·발 길이(머리 배수). 애니메이션 비율이라 몸통 길이에 묶고, 손발은 사람 비율보다 작게 잡는다.
struct Limbs {
  let upperArm: Double
  let reach: Double
  let hand: Double
  let foot: Double

  init(_ l: HeightLines) {
    let h = l.heads
    reach = (l.shoulder - l.crotch) * min(1.08, 1 + 0.04 * max(0, h - 5))
    upperArm = reach * 0.56
    hand = h * 0.1
    foot = h * 0.11 + 0.05
  }
}

public struct ArmLine: Sendable, Equatable {
  public let shoulder: FigurePoint
  public let wrist: FigurePoint
}

public func armLine(view: PanelView, lines: HeightLines) -> ArmLine {
  let rad = Format.armAngleDegrees * .pi / 180
  let reach = Limbs(lines).reach
  // 옆에서 보면 팔은 정면 평면 안에서 벌어지므로 세로로 줄어든 길이만 보인다.
  let shoulder = FigurePoint(
    x: view == .side ? 0.04 : 0.75 * widthScale(lines.heads), y: lines.shoulder)
  let dx = view == .side ? 0 : sin(rad) * reach
  return ArmLine(
    shoulder: shoulder,
    wrist: FigurePoint(x: shoulder.x + dx, y: shoulder.y - cos(rad) * reach))
}

private func arm(view: PanelView, lines: HeightLines, mirror: Bool) -> [FigurePoint] {
  let rad = Format.armAngleDegrees * .pi / 180
  let limbs = Limbs(lines)
  let w = widthScale(lines.heads)
  let start = armLine(view: view, lines: lines).shoulder
  let along = view == .side ? CGVector(dx: 0, dy: -cos(rad)) : CGVector(dx: sin(rad), dy: -cos(rad))
  let across = CGVector(dx: -along.dy, dy: along.dx)
  let wrist = limbs.reach
  let stations: [(along: Double, halfWidth: Double)] = [
    (-0.1, 0.17 * w), (limbs.upperArm, 0.12 * w), (wrist, 0.085 * w),
    (wrist + limbs.hand * 0.4, 0.12 * w), (wrist + limbs.hand, 0.03 * w),
  ]
  func at(_ t: Double, _ halfWidth: Double) -> FigurePoint {
    FigurePoint(
      x: start.x + along.dx * t + across.dx * halfWidth,
      y: start.y + along.dy * t + across.dy * halfWidth)
  }
  let points =
    stations.map { at($0.along, $0.halfWidth) }
    + stations.reversed().map { at($0.along, -$0.halfWidth) }
  return mirror ? points.map { FigurePoint(x: -$0.x, y: $0.y) } : points
}

private func mirrored(_ rightHalf: [FigurePoint], middle: FigurePoint) -> [FigurePoint] {
  rightHalf + [middle] + rightHalf.reversed().map { FigurePoint(x: -$0.x, y: $0.y) }
}

// 세로 위치는 마디 길이(목·몸통·허벅지)에 대한 비율로 잡는다 — 등신이 낮아도 점 순서가 꼬이지 않게.
private func frontBody(_ l: HeightLines) -> [FigurePoint] {
  let (c, s, cr, k) = (l.chin, l.shoulder, l.crotch, l.knee)
  let (chest, waist) = l.guide
  let (neck, torso, thigh) = (c - s, s - cr, cr - k)
  let ankle = k * 0.16
  let w = widthScale(l.heads)
  let p = { (x: Double, y: Double) in FigurePoint(x: x * w, y: y) }
  return mirrored(
    [
      p(0.16, c + 0.04), p(0.18, s + neck * 0.55), p(0.7, s + neck * 0.3), p(0.93, s - 0.02),
      p(0.85, s - (s - chest) * 0.5), p(0.72, chest), p(0.58, waist), p(0.75, cr + torso * 0.07),
      p(0.68, cr - thigh * 0.29), p(0.5, k), p(0.5, k * 0.65), p(0.36, ankle), p(0.42, 0),
      p(0.14, 0), p(0.17, ankle), p(0.2, k * 0.65), p(0.17, k), p(0.1, cr - thigh * 0.29),
    ], middle: p(0, cr))
}

private func sideBody(_ l: HeightLines) -> [FigurePoint] {
  let (c, s, cr, k) = (l.chin, l.shoulder, l.crotch, l.knee)
  let (chest, waist) = l.guide
  let (neck, torso, thigh) = (c - s, s - cr, cr - k)
  let ankle = k * 0.16
  let w = widthScale(l.heads)
  let foot = Limbs(l).foot
  let heel = 0.24 * w
  let toe = heel - foot
  let p = { (x: Double, y: Double) in FigurePoint(x: x * w, y: y) }
  let q = { (x: Double, y: Double) in FigurePoint(x: x, y: y) }
  return [
    p(-0.12, c + 0.05), p(-0.14, s + neck * 0.3), p(-0.42, chest + torso * 0.07), p(-0.5, chest),
    p(-0.38, waist), p(-0.44, cr + torso * 0.14), p(-0.32, cr), p(-0.36, cr - thigh * 0.34),
    p(-0.26, k), p(-0.2, k * 0.5), p(-0.14, ankle), q(toe + foot * 0.24, ankle * 0.45),
    q(toe, 0.04), q(toe + foot * 0.05, 0), q(heel - 0.04 * w, 0), q(heel + 0.02 * w, 0.08),
    p(0.12, ankle + k * 0.086), p(0.3, k * 0.7), p(0.2, k), p(0.3, cr - thigh * 0.34),
    p(0.4, cr - thigh * 0.086), p(0.5, cr + torso * 0.07), p(0.3, waist),
    p(0.42, chest + torso * 0.05), p(0.42, s - torso * 0.05), p(0.22, s + neck * 0.75),
    p(0.18, c + 0.2),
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
