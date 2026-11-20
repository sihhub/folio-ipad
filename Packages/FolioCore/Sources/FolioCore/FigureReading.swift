import CoreGraphics
import Foundation
import simd

// 명세 6단계 「캐릭터 그림 읽기」. 사람 자세를 찾는 일(Vision)은 앱이 하고, 여기서는 관절·표시 점만 받아
// 등신과 선 높이, 행동선, 가장 가까운 모션을 계산한다. 저장 형식은 앱 내부용이라 약속에 들지 않는다.

/// 그림 속 사람의 관절(Vision 사람 자세와 같은 점). 왼쪽·오른쪽은 그림 속 사람 몸의 왼쪽·오른쪽이다.
public enum PoseJoint: String, CaseIterable, Codable, Sendable {
  case nose, neck
  case leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist
  case root, leftHip, rightHip, leftKnee, rightKnee, leftAnkle, rightAnkle

  public var label: String {
    switch self {
    case .nose: "얼굴"
    case .neck: "목"
    case .leftShoulder: "왼쪽 어깨"
    case .rightShoulder: "오른쪽 어깨"
    case .leftElbow: "왼쪽 팔꿈치"
    case .rightElbow: "오른쪽 팔꿈치"
    case .leftWrist: "왼쪽 손목"
    case .rightWrist: "오른쪽 손목"
    case .root: "골반 가운데"
    case .leftHip: "왼쪽 고관절"
    case .rightHip: "오른쪽 고관절"
    case .leftKnee: "왼쪽 무릎"
    case .rightKnee: "오른쪽 무릎"
    case .leftAnkle: "왼쪽 발목"
    case .rightAnkle: "오른쪽 발목"
    }
  }

  /// 그림 속 사람의 왼쪽 관절인지(겹쳐 그릴 때 좌우를 다른 빛으로 가르려고).
  public var isLeft: Bool { rawValue.hasPrefix("left") }
  public var isRight: Bool { rawValue.hasPrefix("right") }

  /// 뼈로 잇는 관절 쌍.
  public static let bones: [(PoseJoint, PoseJoint)] = [
    (.nose, .neck), (.neck, .leftShoulder), (.neck, .rightShoulder),
    (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist),
    (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
    (.neck, .root), (.root, .leftHip), (.root, .rightHip),
    (.leftHip, .leftKnee), (.leftKnee, .leftAnkle),
    (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
  ]
}

/// 등신 재기에서 찍는 점(명세: 머리 끝·턱·어깨·가랑이·무릎·발바닥). 뜻은 명세 「높이선마다 기준」과 같다.
public enum HeightMark: String, CaseIterable, Codable, Sendable {
  case headTop, chin, shoulder, crotch, knee, sole

  public var label: String {
    switch self {
    case .headTop: "머리 끝"
    case .chin: "턱"
    case .shoulder: "어깨"
    case .crotch: "가랑이"
    case .knee: "무릎"
    case .sole: "발바닥"
    }
  }
}

/// 인물 겹침 — 각각 켜고 끈다.
public enum FigureOverlay: String, CaseIterable, Codable, Sendable {
  case skeleton, actionLine, heights

  public var label: String {
    switch self {
    case .skeleton: "자세 뼈대"
    case .actionLine: "행동선"
    case .heights: "등신 재기"
    }
  }
}

/// 참고 그림 하나의 인물 읽기. 자리는 모두 그림 폭·높이에 대한 비율(왼쪽 위 0)이다. 그림 옆에 저장한다.
public struct PoseReading: Codable, Equatable, Sendable {
  /// 읽는 규칙을 바꾸면 올린다 — 낮은 것은 다시 읽는다.
  /// 2: 빈 관절을 가장 가까운 포즈·방향으로 채우고, 코를 못 찾으면 귀·눈으로 머리 자리를 잡는다.
  /// 3: 통째로 못 찾은 팔다리는 맞춘 포즈가 아니라 같은 방향에서 본 차렷처럼 내려 둔다.
  /// 4: 두 눈이 보이는 사람은 뒤쪽 방향으로 맞추지 않고, 다리가 훨씬 굽은 사람은 곧은 다리의 포즈로 맞추지 않는다.
  public static let currentVersion = 4

  public var version: Int
  /// 그림 가로 ÷ 세로.
  public var aspect: Double
  /// Vision이 찾은 관절. 코를 못 찾았으면 귀·눈으로 잡은 머리 자리가 `.nose`에 있다(`DetectedPerson.joints`).
  /// 사람을 못 찾았으면 비어 있다.
  public var detected: [PoseJoint: CGPoint]
  /// 처음 깐 관절과 표시 점 — 「자동으로 되돌리기」가 여기로 돌아간다.
  public var initialJoints: [PoseJoint: CGPoint]
  public var initialMarks: [HeightMark: CGPoint]
  /// 보이고 쓰는 값. 끌어 고치면 여기만 바뀐다.
  public var joints: [PoseJoint: CGPoint]
  public var marks: [HeightMark: CGPoint]
  public var hiddenOverlays: Set<FigureOverlay>
  /// 두 눈이 보이는 사람인지(`DetectedPerson.showsFace`) — 뒤쪽 방향으로 맞추지 않는다. 버전 4 전에 읽은 것에는 없다.
  public var showsFace: Bool?

  /// 찾은 관절로 시작한다. 못 찾은 관절은 가장 가까운 포즈를 그렇게 보이는 방향에서 본 자리로 채우고(`completedJoints`),
  /// 등신 표시 점은 관절에서 짐작해 몸 왼쪽에 세로로 놓는다 — 손으로 고칠 출발점이다. `facingAway`는 얼굴은 못 찾고 귀만
  /// 찾은 사람(뒷모습)이고, `showsFace`는 두 눈을 찾은 사람이다.
  public init(
    detected: [PoseJoint: CGPoint], aspect: Double, facingAway: Bool = false,
    showsFace: Bool = false
  ) {
    version = Self.currentVersion
    self.aspect = aspect
    self.detected = detected
    self.showsFace = showsFace
    let joints = completedJoints(
      detected, aspect: aspect, facingAway: facingAway, showsFace: showsFace)
    let marks = estimatedMarks(
      joints, aspect: aspect, heads: estimatedHeads(detected, aspect: aspect))
    initialJoints = joints
    initialMarks = marks
    self.joints = joints
    self.marks = marks
    hiddenOverlays = []
  }

  public var foundPerson: Bool { !detected.isEmpty }

  public var isEdited: Bool { joints != initialJoints || marks != initialMarks }

  public func shows(_ overlay: FigureOverlay) -> Bool { !hiddenOverlays.contains(overlay) }

  public mutating func reset() {
    joints = initialJoints
    marks = initialMarks
  }

  public var measurement: HeightMeasurement? { measureHeights(marks, aspect: aspect) }

  /// 읽은 줄에 쓰는 등신: 눈금을 손으로 고쳤으면 잰 값, 아니면 찾은 관절에서 짐작한 값.
  /// 다리나 목을 못 찾아 짐작할 수 없었으면 nil(처음 깐 7등신 눈금은 손으로 맞출 출발점일 뿐이다).
  public var heads: Double? {
    guard marks != initialMarks || estimatedHeads(detected, aspect: aspect) != nil else {
      return nil
    }
    return measurement?.heads
  }

  /// 카드 아래 「약 N등신」에 쓰는 등신: 눈금을 손으로 고쳐 잰 값만. 관절에서 짐작한 등신은 믿을 만한 경우를 가를 수 없다.
  ///
  /// 손으로 머리 끝·턱·발바닥을 찍은 정답 44명(사용자 참고 그림 423장에서 몸 전체가 보이고 선 사람 — 애니 36·만화 8,
  /// 정면·옆 29·뒤 15)과 견줬다. 짐작한 등신은 |오차| 중앙값 1.0, ±0.5 안 35%, ±1 안 49%로, 작은 아이를 7~8등신으로,
  /// 어른을 5등신으로 읽는다. 머리 하나로 쓰는 코~목이 정답 머리 단위로 0.4~1.0(중앙 0.70)만큼 흔들려서다.
  /// - 귀·눈으로 잡은 머리 자리로 다시 재고 셋의 가운데를 써도 |오차| 중앙 0.8, ±1 안 53%다. 셋이 서로 맞아도 함께 틀린다
  ///   (목과 다리를 같이 쓰므로).
  /// - 사람 윤곽(Vision 사람 분할, 사람 둘레를 잘라 읽음)은 44명 중 22명만 머리 끝을 찾고 머리카락만큼 위로 잡는다. 머리 끝을
  ///   정답으로 줘도 머리 끝~목으로 잰 등신은 ±0.5 안 57%다. 얼굴 상자는 44명 중 8명만 찾는다.
  /// - 방향·맞춘 포즈·관절 믿음·세 값이 맞는 정도로 갈라 봐도 열 명 넘게 남는 묶음은 ±1 안이 67%를 넘지 않았다(다리 관절
  ///   믿음 0.7 이상 15명). 코·목까지 0.7 이상으로 좁히면 6명만 남아(±1 안 83%, ±0.5 안 50%) 기준으로 삼을 수 없다.
  public var measuredHeads: Double? {
    marks != initialMarks ? measurement?.heads : nil
  }

  public var actionLine: [CGPoint] { FolioCore.actionLine(joints, aspect: aspect) }
}

// MARK: - 등신 재기

/// 잰 등신과 선 높이(머리 배수, 발바닥 = 0). 턱은 늘 등신 − 1이다(머리 하나가 단위이므로).
public struct HeightMeasurement: Equatable, Sendable {
  public var heads: Double
  public var shoulder: Double
  public var crotch: Double
  public var knee: Double

  public init(heads: Double, shoulder: Double, crotch: Double, knee: Double) {
    self.heads = heads
    self.shoulder = shoulder
    self.crotch = crotch
    self.knee = knee
  }

  public var chin: Double { heads - 1 }
}

/// 표시 점으로 등신을 잰다. 높이는 발바닥에서 머리 끝으로 가는 몸 축 위로 내려 잰다 — 몸이 조금 기울어도 맞게.
/// 머리 하나(단위)는 머리 끝에서 턱까지다. 머리 끝·턱·발바닥이 없거나 순서가 뒤집혔으면 잴 수 없다(nil).
public func measureHeights(_ marks: [HeightMark: CGPoint], aspect: Double) -> HeightMeasurement? {
  func p(_ m: HeightMark) -> CGPoint? {
    marks[m].map { CGPoint(x: $0.x * aspect, y: $0.y) }
  }
  guard let top = p(.headTop), let chin = p(.chin), let sole = p(.sole) else { return nil }
  let axis = CGPoint(x: top.x - sole.x, y: top.y - sole.y)
  let length = hypot(axis.x, axis.y)
  guard length > 1e-9 else { return nil }
  let u = CGPoint(x: axis.x / length, y: axis.y / length)
  func height(_ q: CGPoint) -> Double { (q.x - sole.x) * u.x + (q.y - sole.y) * u.y }
  let unit = length - height(chin)
  guard unit > 1e-9 else { return nil }
  let heads = length / unit
  func line(_ m: HeightMark, default value: Double) -> Double {
    p(m).map { height($0) / unit } ?? value
  }
  // 찍지 않은 선은 그 등신의 기본값으로 둔다.
  let base = HeightLines.defaults(heads: min(max(heads, 3), 9))
  return HeightMeasurement(
    heads: heads, shoulder: line(.shoulder, default: base.shoulder),
    crotch: line(.crotch, default: base.crotch), knee: line(.knee, default: base.knee))
}

extension ProportionSet {
  /// 잰 비율로 만든 캐릭터 비율과, 범위 규칙(명세 3단계) 때문에 끌어당긴 값의 설명.
  ///
  /// 등신은 메뉴 값(3~9, 0.5 단위)으로 맞추고, 선은 잰 값에 (맞춘 등신 ÷ 잰 등신)을 곱한다 — 설정화는 키를 늘 같은 높이로
  /// 그리므로, 키에 견준 선의 자리를 지켜야 잰 그림과 같은 몸으로 보인다. 그다음 선 순서·0.1 간격을 지키게 위에서부터
  /// 끌어당긴다. 폭·팔·손·발은 잴 수 없어 `build`(체형)의 그 등신 기본값이다 — 그림 한 장으로는 마른 몸이 정면을 본 것과
  /// 넓은 몸이 돌아선 것을 가를 수 없어서, 사람이 겹쳐 보고 체형을 고른다(명세 6단계).
  /// 선은 체형이 다리를 늘리는 몫을 얹지 않고 잰 값 그대로다.
  public static func measured(_ m: HeightMeasurement, build: Build = .standard) -> (
    proportions: ProportionSet, pulled: [String]
  ) {
    let heads = nearestHeads(m.heads)
    let scale = m.heads > 0 ? heads / m.heads : 1
    var raw = defaults(heads: heads, build: build)
    raw.shoulder = m.shoulder * scale
    raw.crotch = m.crotch * scale
    raw.knee = m.knee * scale
    let result = raw.normalized()
    var pulled: [String] = []
    if abs(heads - m.heads) > 0.0005 {
      pulled.append("등신 \(formatHeight(m.heads)) → \(formatHeight(heads))")
    }
    for measure in [Measure.shoulder, .crotch, .knee]
    where abs(result[measure] - raw[measure]) > 0.0005 {
      pulled.append(
        "\(measure.label) \(formatHeight(raw[measure])) → \(formatHeight(result[measure]))")
    }
    return (result, pulled)
  }
}

// MARK: - 행동선

/// 행동선(명세 「깔리는 선」): 머리에서 척추를 지나 디딤발까지 잇는 한 줄의 곡선. 그림 비율 좌표로 돌려준다.
/// 디딤발은 더 낮은(화면 아래) 발목이고, 두 발목 높이가 몸 길이의 3% 안으로 비슷하면 골반 아래에 더 가까운 발이다 —
/// 체중이 실린 발이 무게 중심 밑에 온다.
public func actionLine(_ joints: [PoseJoint: CGPoint], aspect: Double) -> [CGPoint] {
  func p(_ j: PoseJoint) -> CGPoint? { joints[j].map { CGPoint(x: $0.x * aspect, y: $0.y) } }
  guard let head = p(.nose), let neck = p(.neck),
    let root = p(.root) ?? midpoint(p(.leftHip), p(.rightHip))
  else { return [] }
  var control = [head, neck, root]
  let ankles = [p(.leftAnkle), p(.rightAnkle)].compactMap { $0 }
  if let foot = supportFoot(ankles, root: root, head: head) { control.append(foot) }
  return catmullRom(control, samples: 12).map { CGPoint(x: $0.x / aspect, y: $0.y) }
}

private func midpoint(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? {
  guard let a, let b else { return a ?? b }
  return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
}

private func supportFoot(_ ankles: [CGPoint], root: CGPoint, head: CGPoint) -> CGPoint? {
  guard let first = ankles.first else { return nil }
  guard ankles.count == 2 else { return first }
  let (a, b) = (ankles[0], ankles[1])
  let body = max(abs(max(a.y, b.y) - head.y), 1e-9)
  if abs(a.y - b.y) > body * 0.03 { return a.y > b.y ? a : b }
  return abs(a.x - root.x) <= abs(b.x - root.x) ? a : b
}

/// 점들을 모두 지나는 부드러운 곡선(구심 Catmull–Rom). 끝점은 그대로 지난다.
func catmullRom(_ points: [CGPoint], samples: Int) -> [CGPoint] {
  guard points.count >= 3 else { return points }
  let first = points[0]
  let last = points[points.count - 1]
  // 양 끝에 가상의 점을 덧대 끝 구간도 같은 식으로 그린다.
  let extended =
    [CGPoint(x: 2 * first.x - points[1].x, y: 2 * first.y - points[1].y)] + points
    + [
      CGPoint(
        x: 2 * last.x - points[points.count - 2].x, y: 2 * last.y - points[points.count - 2].y)
    ]
  var result: [CGPoint] = [first]
  for i in 1..<(extended.count - 2) {
    let (p0, p1, p2, p3) = (extended[i - 1], extended[i], extended[i + 1], extended[i + 2])
    func knot(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> Double {
      t + max(pow(hypot(b.x - a.x, b.y - a.y), 0.5), 1e-6)
    }
    let t0 = 0.0
    let t1 = knot(p0, p1, t0)
    let t2 = knot(p1, p2, t1)
    let t3 = knot(p2, p3, t2)
    for s in 1...samples {
      let t = t1 + (t2 - t1) * Double(s) / Double(samples)
      func lerp(_ a: CGPoint, _ b: CGPoint, _ ta: Double, _ tb: Double) -> CGPoint {
        let w = (t - ta) / (tb - ta)
        return CGPoint(x: a.x + (b.x - a.x) * w, y: a.y + (b.y - a.y) * w)
      }
      let a1 = lerp(p0, p1, t0, t1)
      let a2 = lerp(p1, p2, t1, t2)
      let a3 = lerp(p2, p3, t2, t3)
      let b1 = lerp(a1, a2, t0, t2)
      let b2 = lerp(a2, a3, t1, t3)
      result.append(lerp(b1, b2, t1, t2))
    }
  }
  return result
}

// MARK: - 가장 가까운 모션

/// 그림 속 자세에 가장 가까운 모션과, 그렇게 보이는 카메라 방향(장면 카메라의 방향과 같은 뜻, 도).
public struct MotionMatch: Equatable, Sendable {
  public var motion: Motion
  public var direction: Double
  /// 맞춘 뒤 남은 차이(몸 크기를 1로 둔 관절 거리 제곱의 평균). 0이면 똑같다.
  public var distance: Double
  /// 찾은 다리가 이 포즈·방향의 마네킹보다 훨씬 굽었는지(`legsBentAgainst`) — 앉은 사람을 서기 포즈로 맞춘 것이다.
  public var legsBent = false

  /// 맞춘 포즈가 이 사람을 설명하지 못하는지(「그 밖의 자세」).
  public var isOther: Bool { distance > otherPoseDistance || legsBent }
}

/// 사람을 보는 방향의 이름(명세 「가장 가까운 포즈」). 정면(0°)에서 떨어진 각으로 나눈다 — 360°에 가까운 쪽도 같은 거리로.
public enum ViewDirection: String, CaseIterable, Sendable {
  case front, threeQuarter, side, backThreeQuarter, back

  public init(degrees: Double) {
    let a = normalizedDegrees(degrees)
    switch min(a, 360 - a) {
    case ...22.5: self = .front
    case ...67.5: self = .threeQuarter
    case ...112.5: self = .side
    case ...157.5: self = .backThreeQuarter
    default: self = .back
    }
  }

  public var label: String {
    switch self {
    case .front: "정면"
    case .threeQuarter: "3/4"
    case .side: "옆"
    case .backThreeQuarter: "뒤 3/4"
    case .back: "뒤"
    }
  }

  /// 얼굴이 카메라 반대쪽으로 돌아간 방향인지(옆보다 뒤).
  var isAway: Bool { self == .backThreeQuarter || self == .back }
}

/// 방향을 이름과 각도로 쓴다(예: 「뒤 160°」). 각도는 0~359°의 정수로 접는다 — 이름도 그 각도로 붙여 둘이 어긋나지 않게.
public func directionLabel(_ degrees: Double) -> String {
  let d = Int(normalizedDegrees(degrees.rounded())) % 360
  return "\(ViewDirection(degrees: Double(d)).label) \(d)°"
}

/// 방향을 이만큼씩 돌려 본다(도).
let matchDirectionStep = 10.0
/// 이보다 적은 관절로는 자세를 견주지 않는다.
let minimumMatchedJoints = 8

/// 찾은 다리가 이보다 굽었으면(무릎 각, 도) 곧은 다리로 선 포즈가 아니다 — 맞춘 마네킹의 그 다리가 그 방향에서
/// `kneeBendMargin`보다 더 곧게 보일 때.
///
/// 실제 애니·만화 그림으로 맞췄다(macOS Vision, 사용자 참고 그림 423장). 서기 포즈로 맞춰진 사람(차이 0.07 이하) 중
/// 고관절·무릎·발목을 다 찾은 112명은 곧은 쪽 무릎이 거의 다 150° 넘고, 145° 아래는 사다리 오르기·웅크림처럼 서기 포즈가
/// 아닌 사람뿐이었다. 옆·3/4에서 본 앉은 사람(버섯에 앉은 사람, 책상·탁자 앞 의자)은 119~137°였다.
/// 정면에서 본 앉은 사람(허벅지가 짧게 보임)과 다리가 가려진 사람은 무릎 각으로 가를 수 없어 그대로 맞춘다.
/// 맞춘 차이(`otherPoseDistance`)로는 가를 수 없었다: 서기 포즈로 맞춰진 앉은 사람 20명의 차이 중앙값 0.028은 선 사람
/// 166명의 0.019와 겹쳐, 경계를 0.04로 낮추면 앉은 사람 6명을 가르는 동안 선 사람 36명을 잃는다.
///
/// 이 규칙으로 후보를 빼고 다시 고르면, 그 다리가 굽어 보이는 다른 방향의 서기 포즈를 찾아 「허리에 손」처럼 부른다.
/// 그래서 가장 가까운 포즈는 그대로 고르고, 그 포즈와 다리가 어긋나면 「그 밖의 자세」로 가른다(`MotionMatch.isOther`).
let bentKneeAngle = 145.0
/// 콘트라포스토의 노는 다리처럼 맞춘 포즈도 무릎을 굽혔으면 그만큼은 봐준다.
let kneeBendMargin = 20.0

/// 모션마다(`Motion.allCases` — 모션이 늘어도 그대로 돈다) 마네킹을 세우고 카메라 방향을 10°씩 돌려 본 관절 자리를
/// 그림 속 관절과 견준다. 위치와 크기는 맞춘 뒤(가운데를 겹치고 몸 크기를 같게) 남은 차이로 고른다 — 등신이나 그림 속
/// 크기가 달라도 자세만 견주려고. 카메라 높이각과 기울기는 구도 읽기가 짐작한 값을 받아, 기울기는 그림 쪽에서 되돌린다.
/// 모션마다 가장 잘 맞는 방향 하나씩, 가까운 것부터 돌려준다. 관절이 8개보다 적으면 빈 배열.
///
/// 관절 자리만 견주면 놓치는 두 가지(명세 「가장 가까운 포즈」):
/// - `showsFace`(두 눈이 보이는 사람)이면 뒤쪽 방향(뒤 3/4·뒤)은 견주지 않는다.
/// - 찾은 다리가 고른 방향의 마네킹보다 훨씬 굽었으면 `legsBent`를 단다 — 앉은 사람을 서기 포즈로 부르지 않으려고.
public func motionMatches(
  _ joints: [PoseJoint: CGPoint], aspect: Double, pitch: Double = 0, roll: Double = 0,
  proportions: ProportionSet = .defaults(heads: Format.headsDefault), showsFace: Bool = false
) -> [MotionMatch] {
  let keys = PoseJoint.allCases.filter { joints[$0] != nil }
  guard keys.count >= minimumMatchedJoints else { return [] }
  let read = keys.map { CGPoint(x: joints[$0]!.x * aspect, y: joints[$0]!.y) }
  let r = -roll * .pi / 180
  let level = read.map {
    CGPoint(x: $0.x * cos(r) - $0.y * sin(r), y: $0.x * sin(r) + $0.y * cos(r))
  }
  guard let target = normalizedShape(level) else { return [] }
  let knees = kneeAngles { joints[$0].map { CGPoint(x: $0.x * aspect, y: $0.y) } }
  let steps = Int((360 / matchDirectionStep).rounded())
  let up = cameraUp(pitch: pitch)
  var matches: [MotionMatch] = []
  for (motion, body) in zip(Motion.allCases, posedFigures(proportions)) {
    let points = keys.map { body[$0]! }
    var best: MotionMatch?
    for i in 0..<steps {
      let direction = Double(i) * matchDirectionStep
      if showsFace && ViewDirection(degrees: direction).isAway { continue }
      let turn = cameraTurn(direction: direction)
      guard let shape = normalizedShape(points.map { screenPoint($0, turn: turn, up: up) }) else {
        continue
      }
      var d = 0.0
      for (a, b) in zip(shape, target) {
        d += (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)
      }
      d /= Double(keys.count)
      if d < (best?.distance ?? .infinity) {
        best = MotionMatch(motion: motion, direction: direction, distance: d)
      }
    }
    if var best {
      let turn = cameraTurn(direction: best.direction)
      best.legsBent = legsBentAgainst(
        knees, kneeAngles { body[$0].map { screenPoint($0, turn: turn, up: up) } })
      matches.append(best)
    }
  }
  return matches.sorted { $0.distance < $1.distance }
}

/// 고관절·무릎·발목이 다 있는 다리마다 무릎 각(도, 곧으면 180), 곧은 것부터. 자리는 픽셀 비율이 맞는 좌표로 받는다.
private func kneeAngles(_ p: (PoseJoint) -> CGPoint?) -> [Double] {
  [
    (PoseJoint.leftHip, PoseJoint.leftKnee, PoseJoint.leftAnkle),
    (.rightHip, .rightKnee, .rightAnkle),
  ]
  .compactMap { hip, knee, ankle -> Double? in
    guard let h = p(hip), let k = p(knee), let a = p(ankle) else { return nil }
    let (ux, uy, vx, vy) = (h.x - k.x, h.y - k.y, a.x - k.x, a.y - k.y)
    let lengths = hypot(ux, uy) * hypot(vx, vy)
    guard lengths > 1e-12 else { return nil }
    return Double(acos(max(-1, min(1, (ux * vx + uy * vy) / lengths)))) * 180 / .pi
  }
  .sorted(by: >)
}

/// 그림 속 다리가 맞춘 마네킹의 다리보다 훨씬 굽었는지. 곧은 쪽끼리 견준다 — 서기 포즈는 디딤발 하나는 곧고, 앉은 사람은
/// 두 다리가 다 굽는다. 다리를 하나만 찾았으면 마네킹의 더 굽은 다리와 견준다(어느 쪽인지 모르므로 너그럽게).
private func legsBentAgainst(_ found: [Double], _ model: [Double]) -> Bool {
  guard let straighter = found.first, model.count == 2 else { return false }
  let partner = model[found.count >= 2 ? 0 : 1]
  return straighter < bentKneeAngle && straighter < partner - kneeBendMargin
}

extension PoseReading {
  /// 모션과 견줄 관절: 찾았거나 손으로 옮긴 관절. 못 찾아 채워 둔 관절까지 견주면 채울 때 고른 포즈 쪽으로 끌리므로
  /// 뺀다. 그렇게 남은 관절이 8개보다 적으면 채운 관절까지 모두 쓴다 — 손으로 맞출 출발점에도 가까운 모션을 보이려고.
  public var matchingJoints: [PoseJoint: CGPoint] {
    let real = joints.filter { detected[$0.key] != nil || initialJoints[$0.key] != $0.value }
    return real.count >= minimumMatchedJoints ? real : joints
  }

  /// 견줄 마네킹의 비율 — 등신 표시 점을 손으로 찍었으면 잰 비율, 아니면 기본 등신. 처음 짐작한 표시 점은 7등신 마네킹에
  /// 관절 높이를 얹은 것이라, 앉거나 웅크린 사람에서는 가랑이와 무릎이 겹쳐 엉뚱한 비율이 나오고 맞추기가 틀어진다.
  public var matchingProportions: ProportionSet {
    guard marks != initialMarks, let measurement else {
      return .defaults(heads: Format.headsDefault)
    }
    return ProportionSet.measured(measurement).proportions
  }

  /// 가장 가까운 모션. 보기 화면의 「가까운 모션」과 그림 포즈 카드가 같은 값을 보이도록 둘 다 이것을 쓴다.
  /// 카메라 높이각·기울기는 구도 읽기가 짐작한 값(없으면 0).
  public func motionMatch(pitch: Double = 0, roll: Double = 0) -> MotionMatch? {
    motionMatches(
      matchingJoints, aspect: aspect, pitch: pitch, roll: roll, proportions: matchingProportions,
      showsFace: showsFace == true
    ).first
  }
}

/// 가운데를 0에 두고 관절이 가운데에서 떨어진 거리의 제곱 평균이 1이 되게 줄인다.
private func normalizedShape(_ points: [CGPoint]) -> [CGPoint]? {
  guard !points.isEmpty else { return nil }
  let n = Double(points.count)
  let cx = points.reduce(0) { $0 + $1.x } / n
  let cy = points.reduce(0) { $0 + $1.y } / n
  let spread = (points.reduce(0) { $0 + ($1.x - cx) * ($1.x - cx) + ($1.y - cy) * ($1.y - cy) } / n)
    .squareRoot()
  guard spread > 1e-9 else { return nil }
  return points.map { CGPoint(x: ($0.x - cx) / spread, y: ($0.y - cy) / spread) }
}

/// 마네킹 관절을 장면 카메라 방향·높이각으로 본 화면 자리(정사영, 머리 배수, 아래 +). 원근은 몸 하나 크기에서는 작아서 뺀다.
/// 방향 d로 보는 것은 몸을 d만큼 돌려 정면 카메라로 보는 것과 같다(`PosedBody.turned`).
func projectedJoints(_ body: PosedBody, direction: Double, pitch: Double) -> [PoseJoint: CGPoint] {
  let turn = cameraTurn(direction: direction)
  let up = cameraUp(pitch: pitch)
  return figurePoints(body).mapValues { screenPoint($0, turn: turn, up: up) }
}

private func cameraTurn(direction: Double) -> Rotation { rotationY(-direction * .pi / 180) }

private func cameraUp(pitch: Double) -> Vec3 {
  let p = pitch * .pi / 180
  return Vec3(0, cos(p), sin(p))
}

private func screenPoint(_ v: Vec3, turn: Rotation, up: Vec3) -> CGPoint {
  let w = turn * v
  return CGPoint(x: w.x, y: -simd_dot(w, up))
}

/// 모션마다 자세를 잡은 마네킹의 관절(`Motion.allCases` 순서). 방향과 상관없어 한 번만 구해 두고 방향마다 돌리기만 한다 —
/// 그림 수백 장의 사람을 맞출 때 사람마다 모션 40개 × 방향 36개를 돌기 때문이다. 대부분 같은 기본 비율로 맞추므로
/// 마지막 비율 하나의 것을 쥐고 있다(여러 스레드에서 맞출 수 있어 잠근다).
private func posedFigures(_ proportions: ProportionSet) -> [[PoseJoint: Vec3]] {
  if let cached = PosedFigureCache.shared.lookup(proportions) { return cached }
  let skeleton = Skeleton(proportions: proportions)
  let bodies = Motion.allCases.map { figurePoints(skeleton.pose($0)) }
  PosedFigureCache.shared.store(bodies, for: proportions)
  return bodies
}

private final class PosedFigureCache: @unchecked Sendable {
  static let shared = PosedFigureCache()
  private let lock = NSLock()
  private var last: (proportions: ProportionSet, bodies: [[PoseJoint: Vec3]])?

  func lookup(_ proportions: ProportionSet) -> [[PoseJoint: Vec3]]? {
    lock.withLock { last?.proportions == proportions ? last?.bodies : nil }
  }

  func store(_ bodies: [[PoseJoint: Vec3]], for proportions: ProportionSet) {
    lock.withLock { last = (proportions, bodies) }
  }
}

/// 마네킹에서 Vision 관절과 같은 자리(장면 3D 좌표).
private func figurePoints(_ body: PosedBody) -> [PoseJoint: Vec3] {
  let s = body.skeleton
  // Vision의 「코」는 얼굴 앞면, 머리 가운데보다 조금 아래다.
  let nose = body.attached(
    Vec3(0, s.lines.heads - s.headRadius * 1.3, s.headRadius * 0.9), to: .head)
  let points: [PoseJoint: Vec3] = [
    .nose: nose, .neck: body.joint(.neck),
    .leftShoulder: body.joint(.leftUpperArm), .rightShoulder: body.joint(.rightUpperArm),
    .leftElbow: body.joint(.leftLowerArm), .rightElbow: body.joint(.rightLowerArm),
    .leftWrist: body.joint(.leftHand), .rightWrist: body.joint(.rightHand),
    .root: (body.joint(.leftUpperLeg) + body.joint(.rightUpperLeg)) / 2,
    .leftHip: body.joint(.leftUpperLeg), .rightHip: body.joint(.rightUpperLeg),
    .leftKnee: body.joint(.leftLowerLeg), .rightKnee: body.joint(.rightLowerLeg),
    .leftAnkle: body.joint(.leftFoot), .rightAnkle: body.joint(.rightFoot),
  ]
  return points
}

/// 시험·기본 자세용: 마네킹을 그 방향으로 본 관절을 그림 비율 좌표에 놓는다. 몸(코~발목)이 그림 높이의 `height`만큼,
/// 가운데가 `center`에 온다.
public func figureJoints(
  _ motion: Motion, direction: Double, pitch: Double = 0, aspect: Double,
  center: CGPoint = CGPoint(x: 0.5, y: 0.5), height: Double = 0.7,
  proportions: ProportionSet = .defaults(heads: Format.headsDefault)
) -> [PoseJoint: CGPoint] {
  let body = Skeleton(proportions: proportions).pose(motion)
  let projected = projectedJoints(body, direction: direction, pitch: pitch)
  let ys = projected.values.map(\.y)
  let xs = projected.values.map(\.x)
  let (top, bottom) = (ys.min() ?? 0, ys.max() ?? 1)
  let scale = height / max(bottom - top, 1e-9)
  let (mx, my) = (((xs.min() ?? 0) + (xs.max() ?? 0)) / 2, (top + bottom) / 2)
  return projected.mapValues {
    CGPoint(x: center.x + ($0.x - mx) * scale / aspect, y: center.y + ($0.y - my) * scale)
  }
}

// MARK: - 처음 깔 값

/// 못 찾은 관절을 채운다(명세 「자세 뼈대」): 그 사람의 가장 가까운 포즈를 그렇게 보이는 방향에서 본 마네킹을 찾은 관절에
/// 위치·크기만 맞춰 놓고, 빈 관절은 그 마네킹 자리로 채운다. 정면 마네킹으로 채우면 뒷모습에서 채운 팔다리가 몸을 가로지른다.
/// - 찾은 관절이 8개 이상이면 가장 가까운 모션과 방향(`motionMatches`의 첫 결과).
/// - 그보다 적으면 차렷을 36방향으로 돌려 찾은 관절에 가장 잘 맞는 방향. 얼굴은 못 찾고 귀만 찾았으면(`facingAway`)
///   옆보다 뒤인 방향 안에서 고른다.
/// - 두 눈을 찾았으면(`showsFace`) 어느 쪽이든 뒤쪽 방향은 고르지 않는다.
/// - 2개보다 적으면 맞출 수 없어 그림 가운데에 선 차렷(뒷모습이면 뒤에서 본 차렷)으로 둔다.
///
/// 팔이나 다리 하나를 통째로 못 찾았으면(팔꿈치·손목, 또는 무릎·발목 모두) 그 팔다리(못 찾은 어깨·고관절까지)는 같은 방향에서
/// 본 차렷처럼 내려 둔다 — 맞춘 포즈는 그 팔다리를 보지 않고 고른 것이라, 그 팔다리를 가져오면 턱을 괸 팔·꼰 다리처럼 몸 앞을
/// 근거 없이 가로지른다. 끝 관절 하나만 없으면 남은 마디가 포즈를 받쳐 주므로 맞춘 포즈로 채운다.
///
/// 빈 관절은 뼈로 가장 가까이 이어진 찾은 관절에 매단다(그 관절에서 마네킹의 뼈 모양만큼 떨어뜨린다) — 몸 전체로 맞춘 자리에
/// 두면 찾은 어깨와 채운 팔꿈치 사이가 끊겨 보인다. 찾은 관절은 그대로 둔다.
func completedJoints(
  _ detected: [PoseJoint: CGPoint], aspect: Double, facingAway: Bool = false,
  showsFace: Bool = false
) -> [PoseJoint: CGPoint] {
  let found = PoseJoint.allCases.filter { detected[$0] != nil }
  guard found.count >= 2 else {
    let standing = figureJoints(.attention, direction: facingAway ? 180 : 0, aspect: aspect)
    return detected.merging(standing) { a, _ in a }
  }
  let iso = { (p: CGPoint) in CGPoint(x: p.x * aspect, y: p.y) }
  let pose = fillingPose(detected, aspect: aspect, facingAway: facingAway, showsFace: showsFace)
  let skeleton = Skeleton(proportions: .defaults(heads: Format.headsDefault))
  let model = projectedJoints(skeleton.pose(pose.motion), direction: pose.direction, pitch: 0)
  let hanging = projectedJoints(skeleton.pose(.attention), direction: pose.direction, pitch: 0)
  let hidden = Set(
    limbChains.filter { detected[$0[1]] == nil && detected[$0[2]] == nil }.joined())
  let dr = spread(found.map { iso(detected[$0]!) }).radius
  let mr = spread(found.map { model[$0]! }).radius
  // 찾은 관절이 한 점에 몰렸으면 크기를 잴 수 없어 몸이 그림 높이의 70%인 크기로 둔다(아무것도 못 찾았을 때와 같다).
  let ys = model.values.map(\.y)
  let fallback = 0.7 / max((ys.max() ?? 1) - (ys.min() ?? 0), 1e-9)
  let scale = mr > 1e-9 && dr > 1e-9 ? dr / mr : fallback
  var result = detected
  for joint in PoseJoint.allCases where detected[joint] == nil {
    let source = hidden.contains(joint) ? hanging : model
    let anchors = nearestFound(joint, in: detected)
    var sum = CGPoint.zero
    for a in anchors {
      let p = iso(detected[a]!)
      sum.x += p.x + (source[joint]!.x - source[a]!.x) * scale
      sum.y += p.y + (source[joint]!.y - source[a]!.y) * scale
    }
    let n = Double(anchors.count)
    result[joint] = CGPoint(x: sum.x / n / aspect, y: sum.y / n)
  }
  return result
}

/// 팔다리 하나의 관절(뿌리 → 끝).
private let limbChains: [[PoseJoint]] = [
  [.leftShoulder, .leftElbow, .leftWrist], [.rightShoulder, .rightElbow, .rightWrist],
  [.leftHip, .leftKnee, .leftAnkle], [.rightHip, .rightKnee, .rightAnkle],
]

/// 빈 관절을 채울 포즈와 방향: 가장 가까운 모션, 견줄 수 없으면 가장 잘 맞는 방향의 차렷.
private func fillingPose(
  _ detected: [PoseJoint: CGPoint], aspect: Double, facingAway: Bool, showsFace: Bool
) -> (motion: Motion, direction: Double) {
  if let match = motionMatches(detected, aspect: aspect, showsFace: showsFace).first {
    return (match.motion, match.direction)
  }
  let body = Skeleton(proportions: .defaults(heads: Format.headsDefault)).pose(.attention)
  let keys = PoseJoint.allCases.filter { detected[$0] != nil }
  let target = normalizedShape(
    keys.map { CGPoint(x: detected[$0]!.x * aspect, y: detected[$0]!.y) })
  // 같은 만큼 맞으면(가운데 관절만 찾았을 때처럼) 정면, 뒷모습이면 바로 뒤에 가까운 방향을 먼저 고른다.
  let preferred: Double = facingAway ? 180 : 0
  func away(_ d: Double) -> Double { abs(normalizedDegrees(d - preferred + 180) - 180) }
  let steps = Int((360 / matchDirectionStep).rounded())
  let directions: [Double] = (0..<steps).map { Double($0) * matchDirectionStep }
    .filter {
      let away = ViewDirection(degrees: $0).isAway
      return (!facingAway || away) && (!showsFace || !away)
    }
    .sorted { away($0) < away($1) }
  var best: (direction: Double, distance: Double)?
  for direction in directions {
    let projected = projectedJoints(body, direction: direction, pitch: 0)
    guard let target, let shape = normalizedShape(keys.map { projected[$0]! }) else { continue }
    var d = 0.0
    for (a, b) in zip(shape, target) {
      let (dx, dy) = (a.x - b.x, a.y - b.y)
      d += dx * dx + dy * dy
    }
    if d < (best?.distance ?? .infinity) - 1e-12 { best = (direction, d) }
  }
  return (.attention, best?.direction ?? preferred)
}

/// 점들의 가운데와, 가운데에서 떨어진 거리의 제곱 평균의 제곱근.
private func spread(_ points: [CGPoint]) -> (center: CGPoint, radius: Double) {
  let n = Double(max(points.count, 1))
  let c = CGPoint(x: points.reduce(0) { $0 + $1.x } / n, y: points.reduce(0) { $0 + $1.y } / n)
  let r =
    (points.reduce(0) { $0 + ($1.x - c.x) * ($1.x - c.x) + ($1.y - c.y) * ($1.y - c.y) } / n)
    .squareRoot()
  return (c, r)
}

/// 빈 관절에서 뼈를 따라 가장 가까이 있는 찾은 관절들(같은 거리면 모두). 뼈대는 목에서 뻗는 나무라 늘 닿는다.
private func nearestFound(_ joint: PoseJoint, in detected: [PoseJoint: CGPoint]) -> [PoseJoint] {
  var seen: Set<PoseJoint> = [joint]
  var level = [joint]
  while !level.isEmpty {
    let next = level.flatMap { jointNeighbors[$0] ?? [] }.filter { !seen.contains($0) }
    seen.formUnion(next)
    let hits = PoseJoint.allCases.filter { next.contains($0) && detected[$0] != nil }
    if !hits.isEmpty { return hits }
    level = next
  }
  return []
}

private let jointNeighbors: [PoseJoint: [PoseJoint]] = {
  var map: [PoseJoint: [PoseJoint]] = [:]
  for (a, b) in PoseJoint.bones {
    map[a, default: []].append(b)
    map[b, default: []].append(a)
  }
  return map
}()

// MARK: - 머리 자리

/// Vision이 찾은 얼굴 점(그림 비율, 위가 0). `PoseJoint`에 넣지 않고, 코를 못 찾은 사람의 머리 자리를 잡는 데만 쓴다.
public struct FacePoints: Equatable, Sendable {
  public var leftEye: CGPoint?
  public var rightEye: CGPoint?
  public var leftEar: CGPoint?
  public var rightEar: CGPoint?
  /// 두 눈의 믿음(Vision, 0~1). 얼굴이 이쪽을 보는지 가를 때만 쓴다(`DetectedPerson.showsFace`). 점만 주면 1로 본다.
  public var leftEyeConfidence: Double
  public var rightEyeConfidence: Double

  public init(
    leftEye: CGPoint? = nil, rightEye: CGPoint? = nil, leftEar: CGPoint? = nil,
    rightEar: CGPoint? = nil, leftEyeConfidence: Double = 1, rightEyeConfidence: Double = 1
  ) {
    self.leftEye = leftEye
    self.rightEye = rightEye
    self.leftEar = leftEar
    self.rightEar = rightEar
    self.leftEyeConfidence = leftEyeConfidence
    self.rightEyeConfidence = rightEyeConfidence
  }
}

/// 두 눈을 다 이만큼 믿고 찾았으면 얼굴이 이쪽을 본다 — 뒤쪽 방향(112.5°~247.5°)으로 맞추지 않는다.
///
/// 실제 그림으로 정했다(macOS Vision, 사용자 참고 그림 423장 + 지브리 장면 1,228장). 뒤쪽 방향으로 맞춰진 카드 사람 중
/// 얼굴 점(코·눈 믿음 0.3 이상)이 있는 사람(423장 14명, 지브리 24명 — 같은 장면이 겹친다)을 눈으로 보았다.
/// - 대부분은 정말 등을 보이며 뺨·옆얼굴이 보이는 사람이었다(라퓨타 4의 소녀, 하울 38의 소피 등). 이들은 코와 한쪽 눈만 찾아,
///   코나 한쪽 눈을 기준으로 삼으면 바르게 읽은 뒷모습을 망친다.
/// - 두 눈을 다 0.5 이상으로 찾은 사람은 423장 2명·지브리 2명이고(한 장면이 겹친다) 얼굴이 이쪽을 보았다(추억은 방울방울
///   30의 밀짚모자 남자 등). 나머지 둘은 칸·군중을 이은 뼈대라 어차피 「그 밖의 자세」다.
/// - 0.3으로 낮추면 어깨 너머로 돌아보는 뒷모습(귀를 기울이면 29, 오른 눈 0.38)이 들어와 망가진다.
let faceEyeConfidence = 0.5

/// Vision이 찾은 사람 하나: 관절과 얼굴 점.
public struct DetectedPerson: Equatable, Sendable {
  public var joints: [PoseJoint: CGPoint]
  public var face: FacePoints

  public init(joints: [PoseJoint: CGPoint], face: FacePoints = FacePoints()) {
    self.joints = joints
    self.face = face
  }

  /// 두 눈을 다 또렷이 찾았는지(`faceEyeConfidence`) — 얼굴이 이쪽을 본다. 귀만 찾은 사람은 정면일 수도 있어 따지지 않는다.
  public var showsFace: Bool {
    face.leftEye != nil && face.rightEye != nil
      && min(face.leftEyeConfidence, face.rightEyeConfidence) >= faceEyeConfidence
  }

  /// 얼굴(코·눈)은 못 찾고 귀만 찾았는지 — 뒷모습이다(Vision은 뒤통수에서 귀를 잘 찾는다).
  public var facingAway: Bool {
    joints[.nose] == nil && face.leftEye == nil && face.rightEye == nil
      && (face.leftEar != nil || face.rightEar != nil)
  }

  /// 읽을 관절: 코를 못 찾았으면 귀나 눈으로 잡은 머리 자리를 `.nose`에 둔다(`headPoint`).
  public func readJoints(aspect: Double) -> [PoseJoint: CGPoint] {
    guard joints[.nose] == nil, let head = headPoint(joints, face: face, aspect: aspect) else {
      return joints
    }
    return joints.merging([.nose: head]) { a, _ in a }
  }
}

/// 귀 가운데에서 코까지를 목 → 귀 가운데 방향으로 잰 거리 ÷ 목 → 귀 가운데 길이. 음수라 코는 귀보다 조금 목 쪽(아래)이다.
/// 실제 그림으로 쟀다(macOS Vision, 앱과 같은 긴 변 1024, 코·두 귀·목 모두 믿음 0.5 이상인 사람):
/// 사용자 참고 그림 423장의 66명은 중앙값 −0.074(가운데 절반 −0.137 ~ −0.019), 지브리 장면 1,228장을 더한 172명은 −0.063.
/// 옆으로 비킨 몫은 중앙값 0.01 아래라 두지 않는다.
let earToNoseRatio = -0.07
/// 눈 가운데에서 코까지, 같은 식. 코·두 눈·목을 찾은 626명(같은 두 묶음)의 중앙값 −0.155(가운데 절반 −0.197 ~ −0.124).
let eyeToNoseRatio = -0.155

/// 코를 못 찾은 사람의 머리 자리(명세 「자세 뼈대」 — 뒷모습). 뒤에서 본 숨은 코는 마네킹을 그 방향에서 본 코 자리와 같아서,
/// 이 점을 코로 두면 모션 견주기와 등신 짐작(`estimatedHeads`)이 그대로 돈다.
/// - 두 눈이 있으면 눈 가운데, 두 귀가 있으면 귀 가운데에서 목 반대쪽으로 잰 비(`eyeToNoseRatio`·`earToNoseRatio`)만큼 옮긴다.
/// - 한쪽 귀(없으면 한쪽 눈)만 있으면 그 점을 몸 축(골반 → 목, 없으면 세로)으로 내려 놓고 같은 비로 옮긴다 — 두 귀를 찾은
///   사람의 귀 가운데는 몸 축에서 거의 비키지 않는다(같은 172명 중 몸통까지 찾은 62명, 중앙값 −0.02).
/// - 목이 없으면 두 어깨 가운데를 목으로 본다. 그것도 없으면 얼굴 점을 그대로 쓴다.
/// 코가 있거나 얼굴 점이 하나도 없으면 nil.
public func headPoint(_ joints: [PoseJoint: CGPoint], face: FacePoints, aspect: Double) -> CGPoint?
{
  guard joints[.nose] == nil else { return nil }
  let iso = { (p: CGPoint) in CGPoint(x: p.x * aspect, y: p.y) }
  func mid(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? {
    guard let a, let b else { return nil }
    return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
  }
  let neck = joints[.neck].map(iso) ?? mid(joints[.leftShoulder], joints[.rightShoulder]).map(iso)
  let both: (CGPoint, Double)? =
    mid(face.leftEye, face.rightEye).map { (iso($0), eyeToNoseRatio) }
    ?? mid(face.leftEar, face.rightEar).map { (iso($0), earToNoseRatio) }
  let one: (CGPoint, Double)? =
    (face.leftEar ?? face.rightEar).map { (iso($0), earToNoseRatio) }
    ?? (face.leftEye ?? face.rightEye).map { (iso($0), eyeToNoseRatio) }
  guard let cue = both ?? one else { return nil }
  var point = cue.0
  let ratio = cue.1
  guard let neck else { return CGPoint(x: point.x / aspect, y: point.y) }
  if both == nil {
    let root =
      joints[.root].map(iso) ?? mid(joints[.leftHip], joints[.rightHip]).map(iso)
    var up = CGPoint(x: 0, y: -1)
    if let root, hypot(neck.x - root.x, neck.y - root.y) > 1e-9 {
      let l = hypot(neck.x - root.x, neck.y - root.y)
      up = CGPoint(x: (neck.x - root.x) / l, y: (neck.y - root.y) / l)
    }
    let h = (point.x - neck.x) * up.x + (point.y - neck.y) * up.y
    point = CGPoint(x: neck.x + up.x * h, y: neck.y + up.y * h)
  }
  let head = CGPoint(
    x: point.x + (point.x - neck.x) * ratio, y: point.y + (point.y - neck.y) * ratio)
  return CGPoint(x: head.x / aspect, y: head.y)
}

// MARK: - 등신 짐작

/// 몇 등신인지 관절에서 짐작한다(명세 「등신 재기」). 머리가 클수록(등신이 작을수록) 코~목이 몸에 견줘 길다:
/// 머리 하나는 코~목 거리로, 몸은 코·목·골반·다리 관절을 이은 길이로 재고, 그 비를 우리 마네킹(차렷, 3~9등신)에서 같은 식으로
/// 잰 비와 견준다. 코~목은 몸 축(목→골반) 방향 성분만 잰다 — 옆모습에서 코가 앞으로 나온 만큼은 머리 크기가 아니라서.
/// 다리는 접혀도 길이가 같도록 마디 길이를 더하고, 긴 쪽 다리를 쓴다. 코·목·골반(또는 고관절)·한쪽 다리(고관절·무릎·발목)가
/// 없으면 짐작하지 않는다(nil).
public func estimatedHeads(_ joints: [PoseJoint: CGPoint], aspect: Double) -> Double? {
  guard let body = bodyLengths(joints.mapValues { CGPoint(x: $0.x * aspect, y: $0.y) }) else {
    return nil
  }
  return HeadsTable.shared.heads(ratio: body.length / body.head)
}

/// 머리 하나(코~목, 몸 축 성분)와 몸(코부터 발목까지 이은) 길이.
private func bodyLengths(_ p: [PoseJoint: CGPoint]) -> (head: Double, length: Double)? {
  func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
  let hips = [p[.leftHip], p[.rightHip]].compactMap { $0 }
  let root =
    p[.root]
    ?? (hips.count == 2
      ? CGPoint(x: (hips[0].x + hips[1].x) / 2, y: (hips[0].y + hips[1].y) / 2) : nil)
  guard let nose = p[.nose], let neck = p[.neck], let root else { return nil }
  let torso = distance(neck, root)
  guard torso > 1e-9 else { return nil }
  let axis = CGPoint(x: (root.x - neck.x) / torso, y: (root.y - neck.y) / torso)
  let head = (neck.x - nose.x) * axis.x + (neck.y - nose.y) * axis.y
  let legs = [
    (PoseJoint.leftHip, PoseJoint.leftKnee, PoseJoint.leftAnkle),
    (.rightHip, .rightKnee, .rightAnkle),
  ]
  .compactMap { hip, knee, ankle -> Double? in
    guard let h = p[hip], let k = p[knee], let a = p[ankle] else { return nil }
    return distance(h, k) + distance(k, a)
  }
  guard head > 1e-9, let leg = legs.max() else { return nil }
  return (Double(head), Double(head) + torso + leg)
}

/// 우리 마네킹(차렷, 정면)을 3~9등신으로 세워 잰 몸÷머리 비와, 머리 끝·발바닥 자리.
private final class HeadsTable: Sendable {
  static let shared = HeadsTable()

  struct Row: Sendable {
    var heads: Double
    var ratio: Double
    /// 코~목(몸 축 성분, 머리 배수) — 그림의 머리 하나 길이를 이것으로 나눠 머리 단위를 얻는다.
    var head: Double
    /// 머리 끝이 코보다 위에 있는 거리(머리 배수).
    var top: Double
  }

  let rows: [Row]

  init() {
    rows = stride(from: 3.0, through: 9.0, by: 0.5).compactMap { heads in
      let body = Skeleton(proportions: .defaults(heads: heads)).pose(.attention)
      let points = projectedJoints(body, direction: 0, pitch: 0)
      guard let lengths = bodyLengths(points) else { return nil }
      let topY = -simd_dot(body.headTop, Vec3(0, 1, 0))
      return Row(
        heads: heads, ratio: lengths.length / lengths.head, head: lengths.head,
        top: points[.nose]!.y - topY)
    }
  }

  /// 비에 맞는 줄(이웃한 두 줄 사이는 곧게 잇는다). 마네킹 범위(3~9등신) 밖은 끝 값으로 둔다.
  func row(ratio: Double) -> Row {
    let sorted = rows.sorted { $0.ratio < $1.ratio }
    guard let first = sorted.first, let last = sorted.last else {
      return Row(heads: Format.headsDefault, ratio: ratio, head: 1, top: 0.5)
    }
    if ratio <= first.ratio { return first }
    if ratio >= last.ratio { return last }
    let i = sorted.firstIndex { $0.ratio >= ratio }!
    let (a, b) = (sorted[i - 1], sorted[i])
    let t = (ratio - a.ratio) / (b.ratio - a.ratio)
    func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
    return Row(
      heads: mix(a.heads, b.heads), ratio: ratio, head: mix(a.head, b.head), top: mix(a.top, b.top))
  }

  func heads(ratio: Double) -> Double { row(ratio: ratio).heads }
}

/// 관절에서 등신 표시 점을 짐작한다: 어깨·가랑이(고관절)·무릎은 좌우 관절 높이의 가운데에 놓는다.
/// 등신을 짐작했으면(`estimatedHeads`) 머리 하나를 코~목 길이로 재어 머리 끝·턱을 놓고, 발바닥은 머리 끝에서 그 등신만큼
/// 아래에 둔다 — 앉거나 웅크린 사람도 눈금이 짐작한 등신을 그대로 보이게. 짐작하지 못했으면 머리 끝·턱·발바닥은 7등신 마네킹에서
/// 코·발목과의 거리 비를 빌려 온다. 점은 몸 왼쪽(화면)에 세로로 줄 세운다 — 관절 손잡이와 겹치지 않게.
func estimatedMarks(_ joints: [PoseJoint: CGPoint], aspect: Double, heads: Double? = nil)
  -> [HeightMark: CGPoint]
{
  if let heads, let marks = scaledMarks(joints, aspect: aspect, heads: heads) { return marks }
  let body = Skeleton(proportions: .defaults(heads: 7)).pose(.attention)
  let model = projectedJoints(body, direction: 0, pitch: 0)
  let modelNose = model[.nose]!.y
  let modelAnkle = (model[.leftAnkle]!.y + model[.rightAnkle]!.y) / 2
  let span = max(modelAnkle - modelNose, 1e-9)
  // 화면 아래가 +라 머리 끝은 −heads, 발바닥은 0이다.
  let topRatio = (-body.skeleton.lines.heads - modelNose) / span
  let chinRatio = (-body.skeleton.lines.chin - modelNose) / span
  let soleRatio = (0 - modelNose) / span

  func y(_ a: PoseJoint, _ b: PoseJoint) -> Double? {
    switch (joints[a], joints[b]) {
    case (let p?, let q?): (p.y + q.y) / 2
    case (let p?, nil), (nil, let p?): p.y
    default: nil
    }
  }
  guard let nose = joints[.nose]?.y, let ankle = y(.leftAnkle, .rightAnkle) else { return [:] }
  let s = ankle - nose
  let left = markColumn(joints, aspect: aspect)
  var marks: [HeightMark: CGPoint] = [
    .headTop: CGPoint(x: left, y: nose + topRatio * s),
    .chin: CGPoint(x: left, y: nose + chinRatio * s),
    .sole: CGPoint(x: left, y: nose + soleRatio * s),
  ]
  if let v = y(.leftShoulder, .rightShoulder) { marks[.shoulder] = CGPoint(x: left, y: v) }
  if let v = y(.leftHip, .rightHip) { marks[.crotch] = CGPoint(x: left, y: v) }
  if let v = y(.leftKnee, .rightKnee) { marks[.knee] = CGPoint(x: left, y: v) }
  return marks
}

/// 표시 점을 세로로 줄 세울 자리: 몸 왼쪽(화면)에 몸 높이의 12%만큼 띄운다. 작은 사람도 카드(몸 둘레 20% 여백)
/// 안에 눈금이 들어오게 그림이 아니라 몸 크기에 견준다.
private func markColumn(_ joints: [PoseJoint: CGPoint], aspect: Double) -> Double {
  let xs = joints.values.map(\.x)
  let ys = joints.values.map(\.y)
  let height = (ys.max() ?? 0) - (ys.min() ?? 0)
  return max((xs.min() ?? 0.5) - 0.12 * height / aspect, 0.01)
}

/// 짐작한 등신으로 놓은 표시 점. 머리 단위는 그림의 코~목(몸 축 성분)을 그 등신 마네킹의 코~목으로 나눈 것이다.
private func scaledMarks(_ joints: [PoseJoint: CGPoint], aspect: Double, heads: Double)
  -> [HeightMark: CGPoint]?
{
  guard let nose = joints[.nose],
    let body = bodyLengths(joints.mapValues { CGPoint(x: $0.x * aspect, y: $0.y) })
  else { return nil }
  let row = HeadsTable.shared.row(ratio: body.length / body.head)
  let unit = body.head / row.head
  let top = nose.y - row.top * unit
  let left = markColumn(joints, aspect: aspect)
  func y(_ a: PoseJoint, _ b: PoseJoint) -> Double? {
    switch (joints[a], joints[b]) {
    case (let p?, let q?): (p.y + q.y) / 2
    case (let p?, nil), (nil, let p?): p.y
    default: nil
    }
  }
  var marks: [HeightMark: CGPoint] = [
    .headTop: CGPoint(x: left, y: top),
    .chin: CGPoint(x: left, y: top + unit),
    .sole: CGPoint(x: left, y: top + heads * unit),
  ]
  if let v = y(.leftShoulder, .rightShoulder) { marks[.shoulder] = CGPoint(x: left, y: v) }
  if let v = y(.leftHip, .rightHip) { marks[.crotch] = CGPoint(x: left, y: v) }
  if let v = y(.leftKnee, .rightKnee) { marks[.knee] = CGPoint(x: left, y: v) }
  return marks
}
