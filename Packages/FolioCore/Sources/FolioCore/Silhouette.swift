import CoreGraphics
import Foundation

/// x는 칸 중심에서 오른쪽(+), y는 발바닥에서 위로 잰 높이. 둘 다 머리 높이 배수.
public typealias FigurePoint = CGPoint

/// 설정화 기초선 한 획. 종류는 장면 구도 가이드와 같은 것을 써서 두 가이드가 같은 선 느낌으로 그려지게 한다.
public struct FigureStroke: Sendable, Equatable {
  public var kind: GuideStroke.Kind
  public var points: [FigurePoint]
  public var closed: Bool

  public init(kind: GuideStroke.Kind, points: [FigurePoint], closed: Bool = false) {
    self.kind = kind
    self.points = points
    self.closed = closed
  }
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

/// 어깨·고관절이 그 등신 「보통」 기본 폭에서 옮겨 간 거리(머리 배수, 한쪽). 몸통 덩어리(가슴·허리·골반)를 관절과 함께
/// 넓히고 좁히는 데 쓴다 — 관절만 옮기면 팔이 몸통에서 떨어지거나 다리가 골반 밖으로 삐져나온다. 기본 폭이면 모두 0이다.
struct JointShift: Sendable {
  let shoulder: Double
  let hip: Double

  init(_ p: ProportionSet) {
    let base = ProportionSet.defaults(heads: p.heads)
    shoulder = (p.shoulderWidth - base.shoulderWidth) / 2
    hip = (p.hipWidth - base.hipWidth) / 2
  }

  /// 몸통 높이 비율 `t`(0 = 가랑이, 1 = 어깨)에서 윤곽이 옮겨 갈 거리. 사이는 두 관절의 이동을 섞는다.
  func torso(at t: Double) -> Double {
    hip + (shoulder - hip) * min(max(t, 0), 1)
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

// MARK: - 설정화

/// 설정화의 A자 자세: 쉬는 자세(T자)에서 팔을 60° 내려 몸통 세로선과 30°(명세)로 벌리고, 손바닥이 앞(정면 칸 쪽)을 보고
/// 엄지가 몸 바깥을 향하게 손을 긴 축으로 돌린다(해부학 자세) — 정면·뒤 칸에서 다섯 손가락이 겹치지 않고 다 보이게.
func sheetBody(_ proportions: ProportionSet) -> PosedBody {
  let down = 90 - Format.armAngleDegrees
  return Skeleton(proportions: proportions).posed([
    .leftUpperArm: rotation(z: -down), .rightUpperArm: rotation(z: down),
    .leftHand: rotation(x: -90), .rightHand: rotation(x: -90),
  ])
}

extension PanelView {
  /// 칸에서 보는 사람 쪽 방향(마네킹 좌표). 옆 칸은 Blender Right 뷰처럼 캐릭터 왼쪽(+x)에서 본다.
  var toward: Vec3 {
    switch self {
    case .front: Vec3(0, 0, 1)
    case .side: Vec3(1, 0, 0)
    case .back: Vec3(0, 0, -1)
    }
  }

  /// 마네킹 좌표 → 칸 좌표(칸 중심에서 오른쪽 +, 발바닥에서 위로 +). 옆 칸은 앞(+z)이 화면 왼쪽이다.
  func flat(_ p: Vec3) -> FigurePoint {
    switch self {
    case .front: FigurePoint(x: p.x, y: p.y)
    case .side: FigurePoint(x: -p.z, y: p.y)
    case .back: FigurePoint(x: -p.x, y: p.y)
    }
  }
}

/// 세 칸의 기초선. 3D 몸 덩어리를 한 번 만들고 칸마다 정사영으로 그린다.
public func sheetFigures(proportions: ProportionSet) -> [PanelView: [FigureStroke]] {
  let forms = BodyFormsCache.shared.forms(.init(motion: nil, proportions: proportions)) {
    BodyForms(sheetBody(proportions), hands: [.left: .open, .right: .open])
  }
  var result: [PanelView: [FigureStroke]] = [:]
  for view in PanelView.allCases {
    result[view] = sheetFigure(view: view, forms: forms)
  }
  return result
}

/// 칸 하나의 기초선(명세 「가이드 그림체」의 작화 밑그림). 가려진 선은 긋지 않는다 — 옆 칸의 먼 쪽 팔다리·귀 같은 것.
public func sheetFigure(view: PanelView, proportions: ProportionSet) -> [FigureStroke] {
  sheetFigure(
    view: view, forms: BodyForms(sheetBody(proportions), hands: [.left: .open, .right: .open]))
}

// 명세의 맨몸 기준대로 머리 끝·발바닥에 정확히 닿아야 기초선과 높이선이 같은 뜻이 된다. 머리 원은 정사영 윤곽의 첫 점이
// 머리 끝이다. 발바닥 면에서 찾은 윤곽은 격자 사이를 이어 찾느라 바닥에서 머리 1e-6쯤 뜨거나 가라앉으므로, 그만큼(1e-4 안)은
// 바닥에 붙인다. 머리카락 부피는 맨몸 밖이라 머리 끝 위로 나간다.
func sheetFigure(view: PanelView, forms: BodyForms) -> [FigureStroke] {
  let heads = forms.body.skeleton.lines.heads
  let lines = ConstructionDrawing(forms: forms, view: .orthographic(toward: view.toward)).lines
  return lines.filter { !$0.isBehind }.map { line in
    var points = line.points.map(view.flat)
    if line.kind != .hair {
      points = points.map { p in
        FigurePoint(x: p.x, y: p.y < floorSnap ? 0 : min(p.y, heads))
      }
    }
    return FigureStroke(kind: line.kind, points: points, closed: line.closed)
  }
}

/// 바닥에 붙이는 높이(머리 배수).
let floorSnap = 1e-4

/// 몸(머리카락 부피를 뺀 맨몸)이 차지하는 사각형.
public func bounds(of strokes: [FigureStroke], includingHair: Bool = false) -> CGRect {
  let points = strokes.filter { includingHair || $0.kind != .hair }.flatMap(\.points)
  guard let first = points.first else { return .null }
  var (minX, maxX, minY, maxY) = (first.x, first.x, first.y, first.y)
  for p in points {
    minX = min(minX, p.x)
    maxX = max(maxX, p.x)
    minY = min(minY, p.y)
    maxY = max(maxY, p.y)
  }
  return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
}
