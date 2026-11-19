import CoreGraphics
import Foundation

/// x는 칸 중심에서 오른쪽(+), y는 발바닥에서 위로 잰 높이. 둘 다 머리 높이 배수.
public typealias FigurePoint = CGPoint

public enum FigureShape: Sendable, Equatable {
  /// 머리.
  case ellipse(center: FigurePoint, rx: Double, ry: Double)
  /// 칠하는 덩어리(몸·팔과 손·귀). 머리 안쪽에 든 부분은 머리에 가려진다.
  case polygon([FigurePoint])
  /// 칠하지 않는 세부 선(귀 안쪽, 발가락, 발가락 관절선, 손톱, 손금, 뒤꿈치). 머리 위에도 그린다.
  case detail([FigurePoint], closed: Bool)
  /// 관절 표시 — 어깨·팔꿈치·손목·손가락 마디·고관절·무릎·발목의 작은 원.
  case joint(center: FigurePoint, radius: Double)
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

// MARK: - 2D 점 계산

private func + (a: FigurePoint, b: FigurePoint) -> FigurePoint {
  FigurePoint(x: a.x + b.x, y: a.y + b.y)
}

private func - (a: FigurePoint, b: FigurePoint) -> FigurePoint {
  FigurePoint(x: a.x - b.x, y: a.y - b.y)
}

private func * (a: FigurePoint, s: Double) -> FigurePoint {
  FigurePoint(x: a.x * s, y: a.y * s)
}

private func unit(_ a: FigurePoint) -> FigurePoint {
  let n = hypot(a.x, a.y)
  return n > 1e-12 ? a * (1 / n) : FigurePoint(x: 0, y: 1)
}

/// 반시계로 90° 돌린 방향. 칸 오른쪽 팔에서 손의 긴 축을 이렇게 돌리면 엄지 쪽(몸 바깥)이 된다.
private func turnLeft(_ a: FigurePoint) -> FigurePoint { FigurePoint(x: -a.y, y: a.x) }

private func mix(_ a: FigurePoint, _ b: FigurePoint, _ t: Double) -> FigurePoint {
  a + (b - a) * t
}

private func mirroredX(_ points: [FigurePoint]) -> [FigurePoint] {
  points.map { FigurePoint(x: -$0.x, y: $0.y) }
}

private func mirroredX(_ shape: FigureShape) -> FigureShape {
  switch shape {
  case .ellipse(let c, let rx, let ry):
    .ellipse(center: FigurePoint(x: -c.x, y: c.y), rx: rx, ry: ry)
  case .polygon(let p): .polygon(mirroredX(p))
  case .detail(let p, let closed): .detail(mirroredX(p), closed: closed)
  case .joint(let c, let r): .joint(center: FigurePoint(x: -c.x, y: c.y), radius: r)
  }
}

// MARK: - 손

/// 설정화의 손. A자 자세에서 **손바닥이 앞(정면 칸 쪽)을 보고 엄지가 몸 바깥을 향한다**(해부학 자세).
/// 그래야 정면·뒤 칸에서 다섯 손가락과 마디가 겹치지 않고 다 보인다 — 손바닥이 허벅지를 보면 정면 칸에서 손이 옆으로
/// 서서 손가락이 한 겹으로 포개진다. 옆 칸에서는 손이 옆으로 서고, 엄지가 보는 사람 쪽에 온다.
/// 3D 손(`HandAnatomy`, 편 손)을 칸에 정사영한 것이라 장면 마네킹의 손과 같은 비율이다. 칸 오른쪽 팔 기준이고 왼쪽은 뒤집는다.
struct SheetHand {
  let anatomy: HandAnatomy
  /// 손목 관절 중심.
  let origin: FigurePoint
  /// 손 로컬 축(a 손끝 쪽, t 엄지 쪽, n 손바닥 쪽)이 칸에서 가리키는 방향.
  let axes: (a: FigurePoint, t: FigurePoint, n: FigurePoint)
  /// `Finger.allCases` 순서, 편 손의 마디 중심 넷(밑동·관절 둘·끝).
  let local: [[Vec3]]

  init(view: PanelView, proportions p: ProportionSet) {
    let w = widthScale(p.heads)
    let rad = Format.armAngleDegrees * .pi / 180
    let wrist = armLine(view: view, proportions: p).wrist
    anatomy = HandAnatomy(
      HandSize(length: p.hand, wristWidth: 2 * Self.wristHalfWidth * w, heads: p.heads))
    origin = wrist
    if view == .side {
      // 손바닥(앞)은 화면 왼쪽, 엄지(바깥)는 보는 사람 쪽 — 엄지 쪽 축은 팔이 벌어진 만큼 위로 기울어 보인다.
      axes = (
        FigurePoint(x: 0, y: -cos(rad)), FigurePoint(x: 0, y: sin(rad)), FigurePoint(x: -1, y: 0)
      )
    } else {
      let along = FigurePoint(x: sin(rad), y: -cos(rad))
      axes = (along, turnLeft(along), FigurePoint(x: 0, y: 0))
    }
    let pose = HandShape.open.pose
    let anatomy = anatomy
    local = Finger.allCases.map { anatomy.joints($0, pose: pose) }
  }

  /// 아래팔 끝(손목)의 반폭 ÷ 폭 비율 — 팔 다각형과 같은 값.
  static let wristHalfWidth = 0.085

  func point(_ v: Vec3) -> FigurePoint {
    origin + axes.a * v.x + axes.t * v.y + axes.n * v.z
  }

  func joints(_ finger: Finger) -> [FigurePoint] { local[finger.rawValue].map(point) }

  func tip(_ finger: Finger) -> FigurePoint { joints(finger)[3] }

  /// 손가락 윤곽을 낼 자리: 마디 중심과 마디 사이 가운데(조금 가늘게), 그 자리의 반지름과 방향.
  /// `s`는 밑동에서 잰 마디 수(0 = 밑동, 1 = 첫 관절 …)다.
  struct Station {
    let point: FigurePoint
    let radius: Double
    let direction: FigurePoint
    let s: Double
  }

  func stations(_ finger: Finger, thickness: Double = 1) -> [Station] {
    let j = joints(finger)
    let r = anatomy.spec(finger).radii.map { $0 * thickness }
    let dirs = (0..<3).map { unit(j[$0 + 1] - j[$0]) }
    var result: [Station] = []
    for k in 0..<3 {
      let incoming = k == 0 ? dirs[0] : unit(dirs[k - 1] + dirs[k])
      result.append(Station(point: j[k], radius: r[k], direction: incoming, s: Double(k)))
      result.append(
        Station(
          point: mix(j[k], j[k + 1], 0.5), radius: (r[k] + r[k + 1]) / 2 * 0.94,
          direction: dirs[k], s: Double(k) + 0.5))
    }
    return result
  }

  /// 손가락 한쪽 옆선. `side` +1이면 엄지 쪽(옆 칸에서는 손등 쪽).
  func edge(_ finger: Finger, side: Double, from s: Double = 0, thickness: Double = 1)
    -> [FigurePoint]
  {
    stations(finger, thickness: thickness).filter { $0.s >= s }.map {
      $0.point + turnLeft($0.direction) * ($0.radius * side)
    }
  }

  /// 손가락 끝의 반원: 엄지 쪽 옆선 끝에서 끝을 돌아 반대쪽 옆선으로. 반원의 맨 끝이 마디 끝점에 닿는다.
  func cap(_ finger: Finger, thickness: Double = 1) -> [FigurePoint] {
    let j = joints(finger)
    let r = anatomy.spec(finger).radii[3] * thickness
    let u = unit(j[3] - j[2])
    let v = turnLeft(u)
    let center = j[3] - u * r
    return (0...6).map { i in
      let a = Double(i) / 6 * .pi
      return center + v * (r * cos(a)) + u * (r * sin(a))
    }
  }

  /// 이웃한 두 손가락 사이 갈퀴(물갈퀴): 첫마디 밑에서 0.3쯤, 두 옆선의 가운데.
  func web(_ lateral: Finger, _ medial: Finger) -> FigurePoint {
    func at(_ finger: Finger, side: Double) -> FigurePoint {
      let s = stations(finger)
      let p = mix(s[0].point, s[2].point, 0.3)
      let r = s[0].radius + (s[2].radius - s[0].radius) * 0.3
      return p + turnLeft(s[1].direction) * (r * side)
    }
    return mix(at(lateral, side: -1), at(medial, side: 1), 0.5)
  }

  /// 정면·뒤 칸의 손 윤곽: 손목 엄지 쪽 → 엄지두덩 → 엄지 → 검지 … 새끼 → 새끼두덩 → 손목 새끼 쪽.
  var palmOutline: [FigurePoint] {
    let a = anatomy
    let (b, palm, wrist) = (a.breadth, a.palmLength, a.wristHalfWidth)
    let thumbInside = edge(.thumb, side: -1, from: 1).reversed()
    let indexBase = edge(.index, side: 1)[0]
    let thumbWeb = mix(Array(thumbInside).last!, indexBase, 0.5)
    var points = [point(Vec3(0, wrist, 0))]
    points += edge(.thumb, side: 1) + cap(.thumb) + thumbInside + [thumbWeb]
    points += edge(.index, side: 1) + cap(.index) + edge(.index, side: -1, from: 0.5).reversed()
    points.append(web(.index, .middle))
    points += edge(.middle, side: 1, from: 0.5) + cap(.middle)
    points += edge(.middle, side: -1, from: 0.5).reversed()
    points.append(web(.middle, .ring))
    points += edge(.ring, side: 1, from: 0.5) + cap(.ring)
    points += edge(.ring, side: -1, from: 0.5).reversed()
    points.append(web(.ring, .little))
    points += edge(.little, side: 1, from: 0.5) + cap(.little)
    points += edge(.little, side: -1).reversed()
    // 새끼두덩: 손바닥 새끼 쪽이 손목보다 불룩하다.
    let little = a.spec(.little)
    let edge = little.base.y - little.radii[0]
    points += [
      point(Vec3(palm * 0.55, edge - b * 0.02, 0)),
      point(Vec3(palm * 0.2, min(-wrist, edge * 0.86), 0)), point(Vec3(0, -wrist, 0)),
    ]
    return points
  }

  /// 옆 칸의 손 윤곽(손등 → 가운뎃손가락 → 손바닥). 다른 손가락·엄지는 따로 겹쳐 그린다.
  var sideOutline: [FigurePoint] {
    let a = anatomy
    let (h, palm) = (a.length, a.palmLength)
    let t = a.spec(.middle).base.y
    let (tw, tk) = (a.thickness.wrist / 2, a.thickness.knuckle / 2)
    var points = [
      point(Vec3(0, t, -tw)), point(Vec3(h * 0.3, t, -(tw + tk) / 2 - h * 0.01)),
      point(Vec3(palm * 0.97, t, -tk - h * 0.01)),
    ]
    points +=
      edge(.middle, side: 1, from: 0.5, thickness: Self.depth) + cap(.middle, thickness: Self.depth)
    points += edge(.middle, side: -1, from: 0.5, thickness: Self.depth).reversed()
    // 손바닥 쪽은 엄지두덩이 불룩하다(엄지는 그 앞에 따로 겹쳐 그린다).
    points += [
      point(Vec3(palm, t, tk + h * 0.02)), point(Vec3(h * 0.42, t, tk + h * 0.03)),
      point(Vec3(h * 0.22, t, tw + h * 0.035)), point(Vec3(h * 0.06, t, tw * 1.05)),
      point(Vec3(0, t, tw)),
    ]
    return points
  }

  /// 손가락을 옆에서 본 굵기 ÷ 폭 — 손가락은 위아래로 조금 납작하다.
  static let depth = 0.9

  /// 한 손가락의 닫힌 윤곽(옆 칸에서 겹쳐 그리는 손가락·엄지). `from`은 밑동에서 잰 마디 수 —
  /// 엄지는 손허리뼈가 손바닥(엄지두덩) 안에 묻혀 있으므로 첫마디부터 그린다.
  func fingerOutline(_ finger: Finger, from s: Double = 0, thickness: Double = 1) -> [FigurePoint] {
    edge(finger, side: 1, from: s, thickness: thickness) + cap(finger, thickness: thickness)
      + edge(finger, side: -1, from: s, thickness: thickness).reversed()
  }

  /// 마디마다 관절 표시. 엄지는 첫마디·끝마디 사이(MCP·IP)만 — 명세의 엄지 2마디.
  func knuckles(_ fingers: [Finger]) -> [FigureShape] {
    fingers.flatMap { finger -> [FigureShape] in
      let j = joints(finger)
      let r = anatomy.spec(finger).radii
      return (finger == .thumb ? [1, 2] : [0, 1, 2]).map {
        .joint(center: j[$0], radius: r[$0] * 0.55)
      }
    }
  }

  /// 뒤 칸(손등)의 손톱: 끝마디 위의 둥근 사각형.
  var nails: [FigureShape] {
    Finger.allCases.map { finger in
      let j = joints(finger)
      let r = anatomy.spec(finger).radii[3]
      let u = unit(j[3] - j[2])
      let v = turnLeft(u)
      let base = mix(j[2], j[3], 0.35)
      let end = j[3] - u * (r * 0.45)
      let half = r * 0.62
      return .detail(
        [
          base + v * half, mix(base, end, 0.6) + v * half, end + v * (half * 0.8),
          end + u * (r * 0.25), end - v * (half * 0.8), mix(base, end, 0.6) - v * half,
          base - v * half,
        ], closed: true)
    }
  }

  /// 정면 칸(손바닥)의 엄지두덩 손금 — 엄지 밑동의 불룩한 덩어리를 읽게 한다.
  var thenarCrease: FigureShape {
    let a = anatomy
    let index = a.spec(.index).base
    return .detail(
      [
        point(Vec3(index.x * 0.88, index.y * 0.95, 0)),
        point(Vec3(index.x * 0.6, index.y * 0.35, 0)),
        point(Vec3(a.length * 0.22, a.breadth * 0.02, 0)),
        point(Vec3(a.length * 0.06, a.breadth * 0.08, 0)),
      ], closed: false)
  }
}

// MARK: - 팔

/// 칸 오른쪽 팔 하나: 팔과 손을 한 윤곽으로 잇고(손목에서 끊긴 선이 생기지 않게), 세부 선과 관절 표시를 붙인다.
private func arm(view: PanelView, proportions p: ProportionSet) -> (
  polygon: [FigurePoint], extra: [FigureShape]
) {
  let rad = Format.armAngleDegrees * .pi / 180
  let w = widthScale(p.heads)
  let line = armLine(view: view, proportions: p)
  let start = line.shoulder
  let along = view == .side ? CGVector(dx: 0, dy: -cos(rad)) : CGVector(dx: sin(rad), dy: -cos(rad))
  let across = CGVector(dx: -along.dy, dy: along.dx)
  let hand = SheetHand(view: view, proportions: p)
  // 아래팔은 손목 조금 앞에서 끝내고 손 윤곽이 손목에서 이어 받는다.
  let stations: [(along: Double, halfWidth: Double)] = [
    (-0.1, 0.17 * w), (p.armReach * Limbs.upperArmShare, 0.12 * w),
    (p.armReach - p.hand * 0.12, SheetHand.wristHalfWidth * w),
  ]
  func at(_ t: Double, _ halfWidth: Double) -> FigurePoint {
    FigurePoint(
      x: start.x + along.dx * t + across.dx * halfWidth,
      y: start.y + along.dy * t + across.dy * halfWidth)
  }
  let handOutline = view == .side ? hand.sideOutline : hand.palmOutline
  let polygon =
    stations.map { at($0.along, $0.halfWidth) } + handOutline
    + stations.reversed().map { at($0.along, -$0.halfWidth) }

  let elbow = at(p.armReach * Limbs.upperArmShare, 0)
  var extra: [FigureShape] = [
    .joint(center: start, radius: 0.1 * w), .joint(center: elbow, radius: 0.075 * w),
    .joint(center: line.wrist, radius: 0.06 * w),
  ]
  switch view {
  case .front:
    extra += hand.knuckles(Finger.allCases) + [hand.thenarCrease]
  case .back:
    extra += hand.knuckles(Finger.allCases) + hand.nails
  case .side:
    // 보는 사람 쪽부터: 엄지, 검지는 윤곽째, 그 뒤 약지·새끼는 끝만 보이므로 가는 선으로.
    let depth = SheetHand.depth
    extra += [
      .polygon(hand.fingerOutline(.thumb, from: 1)),
      .polygon(hand.fingerOutline(.index, thickness: depth)),
      .detail(hand.fingerOutline(.ring, thickness: depth), closed: false),
      .detail(hand.fingerOutline(.little, thickness: depth), closed: false),
    ]
    // 엄지는 보는 사람 쪽을 향해 짧아 보이므로 손톱을 그려 끝이라는 걸 읽게 한다.
    extra += hand.knuckles([.thumb, .index]) + [hand.nails[Finger.thumb.rawValue]]
  }
  return (polygon, extra)
}

// MARK: - 발

/// 정면·뒤 칸의 발 위치: 발목 가운데와 발볼 폭(머리 배수). 몸 윤곽과 세부가 같이 쓴다.
private struct FrontFoot {
  let center: Double
  let ankle: Double
  let anatomy: FootAnatomy

  init(_ p: ProportionSet) {
    let l = p.lines
    let w = widthScale(l.heads)
    let shift = JointShift(p)
    center = (shift.leg(0.36 * w) + shift.leg(0.17 * w)) / 2
    ankle = l.knee * 0.16
    anatomy = FootAnatomy(length: p.foot, heads: l.heads).fitted(ankleHeight: ankle)
  }

  /// 발 바깥(+)·안쪽(−) 가장자리. 안쪽은 가운데 선을 넘지 않는다 — 두 발이 엇갈리지 않게.
  func edge(_ side: Double) -> Double {
    let b = anatomy.breadth
    return side > 0 ? center + b * 0.52 : max(center - b * 0.5, 0.01)
  }

  func toeX(_ toe: ToeSpec) -> (center: Double, half: Double) {
    let b = anatomy.breadth
    let x = center + toe.center * b
    // 안쪽 가장자리를 끌어당겼을 때도 엄지발가락이 발 밖으로 나가지 않게 함께 좁힌다.
    let inner = edge(-1)
    let half = toe.width * b / 2 * 0.92
    let left = max(x - half, inner + 0.004)
    return ((left + x + half) / 2, (x + half - left) / 2)
  }

  /// 정면 칸: 발가락 다섯(엄지발가락은 크게)의 앞모습과, 그 위 발가락 밑동 관절선.
  var toeDetails: [FigureShape] {
    let a = anatomy
    var shapes: [FigureShape] = []
    var jointLine: [FigurePoint] = [FigurePoint(x: edge(-1), y: a.jointHeight * 1.05)]
    for toe in a.toes {
      let (x, half) = toeX(toe)
      // 앞에서는 발가락 끝의 둥근 면과 발톱이 같이 보여 두께보다 조금 높아 보인다.
      let height =
        (toe.number == 1 ? a.bigToeHeight : a.toeHeight * (1 - 0.07 * Double(toe.number - 2)))
        * 1.3
      shapes.append(
        .detail(
          [
            FigurePoint(x: x - half, y: 0.002), FigurePoint(x: x - half, y: height * 0.6),
            FigurePoint(x: x - half * 0.55, y: height), FigurePoint(x: x + half * 0.55, y: height),
            FigurePoint(x: x + half, y: height * 0.6), FigurePoint(x: x + half, y: 0.002),
          ], closed: false))
      jointLine.append(FigurePoint(x: x, y: height + a.jointHeight * 0.18))
    }
    jointLine.append(FigurePoint(x: edge(1), y: a.toeHeight * 1.45))
    shapes.append(.detail(jointLine, closed: false))
    // 엄지발가락은 두 마디라 마디 선을 하나 더 긋는다.
    let (bx, bh) = toeX(a.toes[0])
    shapes.append(
      .detail(
        [
          FigurePoint(x: bx - bh * 0.6, y: a.bigToeHeight * 0.8),
          FigurePoint(x: bx + bh * 0.6, y: a.bigToeHeight * 0.8),
        ], closed: false))
    return shapes
  }

  /// 뒤 칸: 발가락은 가려지고 뒤꿈치의 둥근 바닥과 아킬레스힘줄이 보인다.
  func heelDetails(knee: Double) -> [FigureShape] {
    let half = anatomy.breadth * 0.3
    let x = center + anatomy.breadth * 0.02
    let top = ankle * 0.6
    return [
      .detail(
        [
          FigurePoint(x: x - half, y: top), FigurePoint(x: x - half * 1.05, y: top * 0.4),
          FigurePoint(x: x - half * 0.8, y: 0.004), FigurePoint(x: x + half * 0.8, y: 0.004),
          FigurePoint(x: x + half * 1.05, y: top * 0.4), FigurePoint(x: x + half, y: top),
        ], closed: false),
      .detail(
        [FigurePoint(x: x - half * 0.28, y: top), FigurePoint(x: x - half * 0.4, y: knee * 0.34)],
        closed: false),
      .detail(
        [FigurePoint(x: x + half * 0.28, y: top), FigurePoint(x: x + half * 0.4, y: knee * 0.34)],
        closed: false),
    ]
  }
}

/// 옆 칸의 발(화면 왼쪽이 발끝). 뒤꿈치 끝이 x = 0.24 × 폭 비율, 발끝이 거기서 발 크기만큼 앞이다.
struct SideFoot {
  let heel: Double
  let length: Double
  let ankle: Double
  let anatomy: FootAnatomy

  init(_ p: ProportionSet) {
    let w = widthScale(p.heads)
    heel = 0.24 * w
    length = p.foot
    ankle = p.knee * 0.16
    anatomy = FootAnatomy(length: p.foot, heads: p.heads).fitted(ankleHeight: ankle)
  }

  var toe: Double { heel - length }

  /// 뒤꿈치에서 잰 발 길이의 몫 → x.
  func x(_ fraction: Double) -> Double { heel - fraction * length }

  /// 발목 앞 → 발등 → 엄지발가락 끝 → 발볼 → 아치 → 뒤꿈치 → 아킬레스힘줄 밑. 발목 앞 점은 몸 윤곽이 넣는다.
  func outline(ankleFront: Double) -> [FigurePoint] {
    let a = anatomy
    let joint = 0.73
    // 발이 아주 짧으면 발목 앞이 발등보다 앞으로 나오지 않게 발등 시작을 뒤로 물린다.
    let start = min((heel - ankleFront) / length, 0.62)
    let instep = (start + joint) / 2
    return [
      FigurePoint(x: x(instep), y: ankle * 0.55 + a.jointHeight * 0.45),
      FigurePoint(x: x(joint), y: a.jointHeight),
      FigurePoint(x: x(0.84), y: a.bigToeHeight * 1.1),
      FigurePoint(x: x(0.94), y: a.bigToeHeight),
      FigurePoint(x: x(0.985), y: a.bigToeHeight * 0.8),
      FigurePoint(x: toe, y: a.bigToeHeight * 0.45),
      FigurePoint(x: x(0.99), y: a.bigToeHeight * 0.1),
      FigurePoint(x: x(0.95), y: 0),
      FigurePoint(x: x(0.8), y: 0), FigurePoint(x: x(0.68), y: 0),
      FigurePoint(x: x(0.48), y: length * 0.03),
      FigurePoint(x: x(0.16), y: 0), FigurePoint(x: x(0.03), y: length * 0.035),
      FigurePoint(x: heel, y: length * 0.11), FigurePoint(x: x(0.015), y: length * 0.2),
    ]
  }

  /// 발가락 밑동 관절선, 바깥에서 보이는 새끼·넷째 발가락 끝, 엄지발가락 마디 선.
  var details: [FigureShape] {
    let a = anatomy
    let th = a.toeHeight
    var shapes: [FigureShape] = [
      .detail(
        [
          FigurePoint(x: x(0.73), y: a.jointHeight * 0.95),
          FigurePoint(x: x(0.715), y: a.jointHeight * 0.5), FigurePoint(x: x(0.69), y: 0.004),
        ], closed: false),
      .detail(
        [
          FigurePoint(x: x(0.885), y: a.bigToeHeight * 1.02),
          FigurePoint(x: x(0.88), y: a.bigToeHeight * 0.62),
        ], closed: false),
    ]
    // 바깥에서는 새끼·넷째 발가락 끝이 엄지발가락 뒤로 계단처럼 보인다.
    for toe in a.toes.suffix(2) {
      shapes.append(
        .detail(
          [
            FigurePoint(x: x(toe.tip - 0.05), y: th * 1.05),
            FigurePoint(x: x(toe.tip - 0.01), y: th * 0.85),
            FigurePoint(x: x(toe.tip), y: th * 0.45), FigurePoint(x: x(toe.tip - 0.015), y: 0.004),
          ], closed: false))
    }
    return shapes
  }
}

// MARK: - 몸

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
  let foot = FrontFoot(proportions)
  let p = { (x: Double, y: Double) in FigurePoint(x: x * w, y: y) }
  let body = { (x: Double, y: Double) in
    FigurePoint(x: x * w + shift.torso(at: (y - cr) / torso), y: y)
  }
  let leg = { (x: Double, y: Double) in FigurePoint(x: shift.leg(x * w), y: y) }
  let footHeight = foot.anatomy.jointHeight
  // 복사뼈: 안쪽이 바깥쪽보다 높다.
  return mirrored(
    [
      p(0.16, c + 0.04), p(0.18, s + neck * 0.55), body(0.7, s + neck * 0.3),
      body(0.93, s - 0.02), body(0.85, s - (s - chest) * 0.5), body(0.72, chest),
      body(0.58, waist), body(0.75, cr + torso * 0.07), leg(0.68, cr - thigh * 0.29),
      leg(0.5, k), leg(0.5, k * 0.65), leg(0.36, ankle * 0.9),
      FigurePoint(x: foot.edge(1), y: min(footHeight * 0.75, ankle * 0.5)),
      FigurePoint(x: foot.edge(1), y: footHeight * 0.12), FigurePoint(x: foot.edge(1), y: 0),
      FigurePoint(x: foot.edge(-1), y: 0), FigurePoint(x: foot.edge(-1), y: footHeight * 0.15),
      FigurePoint(x: foot.edge(-1), y: min(footHeight * 1.1, ankle * 0.6)),
      leg(0.17, ankle * 1.1), leg(0.2, k * 0.65), leg(0.17, k), leg(0.1, cr - thigh * 0.29),
    ], middle: p(0, cr))
}

private func sideBody(_ proportions: ProportionSet) -> [FigurePoint] {
  let l = proportions.lines
  let (c, s, cr, k) = (l.chin, l.shoulder, l.crotch, l.knee)
  let (chest, waist) = l.guide
  let (neck, torso, thigh) = (c - s, s - cr, cr - k)
  let ankle = k * 0.16
  let w = widthScale(l.heads)
  let foot = SideFoot(proportions)
  let p = { (x: Double, y: Double) in FigurePoint(x: x * w, y: y) }
  let ankleFront = -0.14 * w
  return [
    p(-0.12, c + 0.05), p(-0.14, s + neck * 0.3), p(-0.42, chest + torso * 0.07), p(-0.5, chest),
    p(-0.38, waist), p(-0.44, cr + torso * 0.14), p(-0.32, cr), p(-0.36, cr - thigh * 0.34),
    p(-0.26, k), p(-0.2, k * 0.5), FigurePoint(x: max(ankleFront, foot.x(0.62)), y: ankle),
  ]
    + foot.outline(ankleFront: ankleFront)
    + [
      p(0.12, ankle + k * 0.086), p(0.3, k * 0.7), p(0.2, k), p(0.3, cr - thigh * 0.34),
      p(0.4, cr - thigh * 0.086), p(0.5, cr + torso * 0.07), p(0.3, waist),
      p(0.42, chest + torso * 0.05), p(0.42, s - torso * 0.05), p(0.22, s + neck * 0.75),
      p(0.18, c + 0.2),
    ]
}

/// 다리 관절 표시(칸 오른쪽 다리 또는 옆 칸의 보이는 다리): 고관절·무릎·발목.
private func legJoints(view: PanelView, proportions p: ProportionSet) -> [FigureShape] {
  let l = p.lines
  let w = widthScale(l.heads)
  let ankle = l.knee * 0.16
  if view == .side {
    return [
      .joint(center: FigurePoint(x: 0.04 * w, y: l.crotch), radius: 0.12 * w),
      .joint(center: FigurePoint(x: -0.03 * w, y: l.knee), radius: 0.085 * w),
      .joint(center: FigurePoint(x: 0.0, y: ankle), radius: 0.065 * w),
    ]
  }
  let shift = JointShift(p)
  let knee = (shift.leg(0.5 * w) + shift.leg(0.17 * w)) / 2
  return [
    .joint(center: FigurePoint(x: p.hipWidth / 2, y: l.crotch), radius: 0.12 * w),
    .joint(center: FigurePoint(x: knee, y: l.knee), radius: 0.085 * w),
    .joint(center: FigurePoint(x: FrontFoot(p).center, y: ankle), radius: 0.065 * w),
  ]
}

// MARK: - 귀

/// 머리 타원(정면·뒤 칸) 위 높이 `y`에서의 반폭.
private func headHalfWidth(_ y: Double, heads: Double) -> Double {
  let t = (y - (heads - 0.5)) / 0.5
  return 0.4 * max(0, 1 - t * t).squareRoot()
}

/// 설정화의 귀. 위 끝은 눈높이, 아래 끝(귓불)은 코 밑 높이(`HeadAnatomy`)다.
struct SheetEar {
  let eye: Double
  let nose: Double

  init(heads: Double) {
    let a = HeadAnatomy(heads: heads)
    eye = heads - a.eye
    nose = heads - a.nose
  }

  var height: Double { eye - nose }

  /// 정면·뒤 칸, 칸 오른쪽 귀: 머리 옆에 붙어 비스듬히 나온 귓바퀴.
  func front(heads: Double) -> (outline: [FigurePoint], inner: [FigurePoint]) {
    func place(_ u: Double, _ out: Double) -> FigurePoint {
      let y = nose + u * height
      return FigurePoint(x: headHalfWidth(y, heads: heads) + out * height, y: y)
    }
    return (
      HeadAnatomy.earFront.map { place($0.u, $0.out) },
      HeadAnatomy.earFrontInner.map { place($0.u, $0.out) }
    )
  }

  /// 옆 칸: 머리 가운데 조금 뒤(턱 뒤쪽), 위가 뒤로 기운 귀.
  func side(heads: Double) -> (outline: [FigurePoint], inner: [[FigurePoint]]) {
    let front = 0.06 + 0.04
    let width = height * HeadAnatomy.earAspect
    func place(_ u: Double, _ v: Double) -> FigurePoint {
      FigurePoint(x: front + v * width + u * HeadAnatomy.earTilt * height, y: nose + u * height)
    }
    return (
      HeadAnatomy.earOutline.map { place($0.u, $0.v) },
      HeadAnatomy.earInner.map { line in line.map { place($0.u, $0.v) } }
    )
  }
}

// MARK: - 실루엣

// 명세의 맨몸 기준대로 머리 끝·발바닥에 정확히 닿아야 실루엣과 높이선이 같은 뜻이 된다.
// 모양 순서: 머리, 몸, 칸 오른쪽 팔, (정면·뒤) 왼쪽 팔, 귀, 그다음 겹쳐 그리는 손가락·세부 선·관절 표시.
public func silhouette(view: PanelView, proportions: ProportionSet) -> [FigureShape] {
  let h = proportions.heads
  let ear = SheetEar(heads: h)
  let right = arm(view: view, proportions: proportions)
  if view == .side {
    let (outline, inner) = ear.side(heads: h)
    let foot = SideFoot(proportions)
    let polygons = right.extra.filter { if case .polygon = $0 { true } else { false } }
    let rest = right.extra.filter { if case .polygon = $0 { false } else { true } }
    return [
      .ellipse(center: FigurePoint(x: 0.06, y: h - 0.5), rx: 0.46, ry: 0.5),
      .polygon(sideBody(proportions)),
      .polygon(right.polygon),
    ] + polygons + [.detail(outline, closed: true)] + inner.map { .detail($0, closed: false) }
      + foot.details + rest + legJoints(view: .side, proportions: proportions)
  }
  let (earOutline, earInner) = ear.front(heads: h)
  let foot = FrontFoot(proportions)
  let feet =
    view == .front ? foot.toeDetails : foot.heelDetails(knee: proportions.knee)
  let half: [FigureShape] =
    [.detail(earInner, closed: false)] + feet + right.extra
    + legJoints(view: view, proportions: proportions)
  return [
    .ellipse(center: FigurePoint(x: 0, y: h - 0.5), rx: 0.4, ry: 0.5),
    .polygon(frontBody(proportions)),
    .polygon(right.polygon),
    .polygon(mirroredX(right.polygon)),
    .polygon(earOutline),
    .polygon(mirroredX(earOutline)),
  ] + half + half.map(mirroredX)
}

public func bounds(of shapes: [FigureShape]) -> CGRect {
  var points: [FigurePoint] = []
  for shape in shapes {
    switch shape {
    case .ellipse(let c, let rx, let ry):
      points += [FigurePoint(x: c.x - rx, y: c.y - ry), FigurePoint(x: c.x + rx, y: c.y + ry)]
    case .polygon(let p), .detail(let p, _):
      points += p
    case .joint(let c, let r):
      points += [FigurePoint(x: c.x - r, y: c.y - r), FigurePoint(x: c.x + r, y: c.y + r)]
    }
  }
  let xs = points.map(\.x)
  let ys = points.map(\.y)
  guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else {
    return .null
  }
  return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
}
