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

/// 팔·손·발 길이의 기본값(머리 배수, `ProportionSet.defaults`가 읽는다). 애니메이션 비율이라 몸통 길이에 묶고,
/// 손발은 사람 비율보다 작게 잡는다.
struct Limbs {
  let upperArm: Double
  let reach: Double
  let hand: Double
  let foot: Double

  /// 어깨~손목 가운데 위팔이 차지하는 몫. 팔 길이를 고쳐도 팔꿈치가 같은 자리에 오게 비율로 둔다.
  static let upperArmShare = 0.56

  init(_ l: HeightLines) {
    let h = l.heads
    reach = (l.shoulder - l.crotch) * min(1.08, 1 + 0.04 * max(0, h - 5))
    upperArm = reach * Self.upperArmShare
    hand = h * 0.1
    foot = h * 0.11 + 0.05
  }
}

/// 어깨·고관절이 그 등신 기본 폭에서 옮겨 간 거리(머리 배수, 한쪽). 몸통·다리 윤곽을 관절과 함께 옮기는 데 쓴다 —
/// 관절만 옮기면 팔이 몸에서 떨어지거나 다리가 골반 밖으로 삐져나온다. 기본 폭이면 모두 0이라 윤곽이 그대로다.
struct JointShift: Sendable {
  let shoulder: Double
  let hip: Double
  let hipRatio: Double

  init(_ p: ProportionSet) {
    let base = ProportionSet.defaults(heads: p.heads)
    shoulder = (p.shoulderWidth - base.shoulderWidth) / 2
    hip = (p.hipWidth - base.hipWidth) / 2
    hipRatio = p.hipWidth / base.hipWidth
  }

  /// 몸통 높이 비율 `t`(0 = 가랑이, 1 = 어깨)에서 윤곽이 옮겨 갈 거리. 사이는 두 관절의 이동을 섞는다.
  func torso(at t: Double) -> Double {
    hip + (shoulder - hip) * min(max(t, 0), 1)
  }

  /// 다리는 굵기를 그대로 두고 고관절만큼 옆으로 옮긴다. 골반이 좁아지면 안쪽 선이 가운데를 넘지 않게
  /// 좁아진 비율만큼 모은 값보다 안으로 들어가지 않는다.
  func leg(_ x: Double) -> Double {
    max(x + hip, x * min(1, hipRatio))
  }
}

public struct ArmLine: Sendable, Equatable {
  public let shoulder: FigurePoint
  public let wrist: FigurePoint
}

public func armLine(view: PanelView, proportions p: ProportionSet) -> ArmLine {
  let rad = Format.armAngleDegrees * .pi / 180
  // 옆에서 보면 팔은 정면 평면 안에서 벌어지므로 세로로 줄어든 길이만 보인다.
  let shoulder = FigurePoint(x: view == .side ? 0.04 : p.shoulderWidth / 2, y: p.shoulder)
  let dx = view == .side ? 0 : sin(rad) * p.armReach
  return ArmLine(
    shoulder: shoulder,
    wrist: FigurePoint(x: shoulder.x + dx, y: shoulder.y - cos(rad) * p.armReach))
}

private func arm(view: PanelView, proportions p: ProportionSet, mirror: Bool) -> [FigurePoint] {
  let rad = Format.armAngleDegrees * .pi / 180
  let w = widthScale(p.heads)
  let start = armLine(view: view, proportions: p).shoulder
  let along = view == .side ? CGVector(dx: 0, dy: -cos(rad)) : CGVector(dx: sin(rad), dy: -cos(rad))
  let across = CGVector(dx: -along.dy, dy: along.dx)
  let wrist = p.armReach
  let stations: [(along: Double, halfWidth: Double)] = [
    (-0.1, 0.17 * w), (wrist * Limbs.upperArmShare, 0.12 * w), (wrist, 0.085 * w),
    (wrist + p.hand * 0.4, 0.12 * w), (wrist + p.hand, 0.03 * w),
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
private func frontBody(_ proportions: ProportionSet) -> [FigurePoint] {
  let l = proportions.lines
  let (c, s, cr, k) = (l.chin, l.shoulder, l.crotch, l.knee)
  let (chest, waist) = l.guide
  let (neck, torso, thigh) = (c - s, s - cr, cr - k)
  let ankle = k * 0.16
  let w = widthScale(l.heads)
  let shift = JointShift(proportions)
  let p = { (x: Double, y: Double) in FigurePoint(x: x * w, y: y) }
  let body = { (x: Double, y: Double) in
    FigurePoint(x: x * w + shift.torso(at: (y - cr) / torso), y: y)
  }
  let leg = { (x: Double, y: Double) in FigurePoint(x: shift.leg(x * w), y: y) }
  return mirrored(
    [
      p(0.16, c + 0.04), p(0.18, s + neck * 0.55), body(0.7, s + neck * 0.3),
      body(0.93, s - 0.02), body(0.85, s - (s - chest) * 0.5), body(0.72, chest),
      body(0.58, waist), body(0.75, cr + torso * 0.07), leg(0.68, cr - thigh * 0.29),
      leg(0.5, k), leg(0.5, k * 0.65), leg(0.36, ankle), leg(0.42, 0), leg(0.14, 0),
      leg(0.17, ankle), leg(0.2, k * 0.65), leg(0.17, k), leg(0.1, cr - thigh * 0.29),
    ], middle: p(0, cr))
}

private func sideBody(_ proportions: ProportionSet) -> [FigurePoint] {
  let l = proportions.lines
  let (c, s, cr, k) = (l.chin, l.shoulder, l.crotch, l.knee)
  let (chest, waist) = l.guide
  let (neck, torso, thigh) = (c - s, s - cr, cr - k)
  let ankle = k * 0.16
  let w = widthScale(l.heads)
  let foot = proportions.foot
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
public func silhouette(view: PanelView, proportions: ProportionSet) -> [FigureShape] {
  let h = proportions.heads
  if view == .side {
    return [
      .ellipse(center: FigurePoint(x: 0.06, y: h - 0.5), rx: 0.46, ry: 0.5),
      .polygon(sideBody(proportions)),
      .polygon(arm(view: .side, proportions: proportions, mirror: false)),
    ]
  }
  return [
    .ellipse(center: FigurePoint(x: 0, y: h - 0.5), rx: 0.4, ry: 0.5),
    .polygon(frontBody(proportions)),
    .polygon(arm(view: view, proportions: proportions, mirror: false)),
    .polygon(arm(view: view, proportions: proportions, mirror: true)),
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
