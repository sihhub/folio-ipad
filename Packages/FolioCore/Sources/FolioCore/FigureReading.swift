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
  public static let currentVersion = 1

  public var version: Int
  /// 그림 가로 ÷ 세로.
  public var aspect: Double
  /// Vision이 찾은 관절. 사람을 못 찾았으면 비어 있다.
  public var detected: [PoseJoint: CGPoint]
  /// 처음 깐 관절과 표시 점 — 「자동으로 되돌리기」가 여기로 돌아간다.
  public var initialJoints: [PoseJoint: CGPoint]
  public var initialMarks: [HeightMark: CGPoint]
  /// 보이고 쓰는 값. 끌어 고치면 여기만 바뀐다.
  public var joints: [PoseJoint: CGPoint]
  public var marks: [HeightMark: CGPoint]
  public var hiddenOverlays: Set<FigureOverlay>

  /// 찾은 관절로 시작한다. 못 찾은 관절은 기본 서기 자세를 찾은 관절에 맞춰 놓은 자리로 채우고(아무것도 못 찾았으면
  /// 그림 가운데에 서 있게), 등신 표시 점은 관절에서 짐작해 몸 왼쪽에 세로로 놓는다 — 손으로 고칠 출발점이다.
  public init(detected: [PoseJoint: CGPoint], aspect: Double) {
    version = Self.currentVersion
    self.aspect = aspect
    self.detected = detected
    let joints = completedJoints(detected, aspect: aspect)
    let marks = estimatedMarks(joints, aspect: aspect)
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
  /// 끌어당긴다. 폭·팔·손·발은 잴 수 없어 그 등신의 기본값이다.
  public static func measured(_ m: HeightMeasurement) -> (
    proportions: ProportionSet, pulled: [String]
  ) {
    let heads = nearestHeads(m.heads)
    let scale = m.heads > 0 ? heads / m.heads : 1
    var raw = defaults(heads: heads)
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
}

/// 방향을 이만큼씩 돌려 본다(도).
let matchDirectionStep = 10.0
/// 이보다 적은 관절로는 자세를 견주지 않는다.
let minimumMatchedJoints = 8

/// 모션마다(`Motion.allCases` — 모션이 늘어도 그대로 돈다) 마네킹을 세우고 카메라 방향을 10°씩 돌려 본 관절 자리를
/// 그림 속 관절과 견준다. 위치와 크기는 맞춘 뒤(가운데를 겹치고 몸 크기를 같게) 남은 차이로 고른다 — 등신이나 그림 속
/// 크기가 달라도 자세만 견주려고. 카메라 높이각과 기울기는 구도 읽기가 짐작한 값을 받아, 기울기는 그림 쪽에서 되돌린다.
/// 모션마다 가장 잘 맞는 방향 하나씩, 가까운 것부터 돌려준다. 관절이 8개보다 적으면 빈 배열.
public func motionMatches(
  _ joints: [PoseJoint: CGPoint], aspect: Double, pitch: Double = 0, roll: Double = 0,
  proportions: ProportionSet = .defaults(heads: Format.headsDefault)
) -> [MotionMatch] {
  let keys = PoseJoint.allCases.filter { joints[$0] != nil }
  guard keys.count >= minimumMatchedJoints else { return [] }
  let read = keys.map { CGPoint(x: joints[$0]!.x * aspect, y: joints[$0]!.y) }
  let r = -roll * .pi / 180
  let level = read.map {
    CGPoint(x: $0.x * cos(r) - $0.y * sin(r), y: $0.x * sin(r) + $0.y * cos(r))
  }
  guard let target = normalizedShape(level) else { return [] }
  let steps = Int((360 / matchDirectionStep).rounded())
  let up = cameraUp(pitch: pitch)
  var matches: [MotionMatch] = []
  for (motion, body) in zip(Motion.allCases, posedFigures(proportions)) {
    let points = keys.map { body[$0]! }
    var best: MotionMatch?
    for i in 0..<steps {
      let direction = Double(i) * matchDirectionStep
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
    if let best { matches.append(best) }
  }
  return matches.sorted { $0.distance < $1.distance }
}

extension PoseReading {
  /// 모션과 견줄 관절: 찾았거나 손으로 옮긴 관절. 못 찾아 기본 서기 자세로 채워 둔 관절까지 견주면 서 있는 자세 쪽으로
  /// 끌리므로 뺀다. 그렇게 남은 관절이 8개보다 적으면 채운 관절까지 모두 쓴다 — 손으로 맞출 출발점에도 가까운 모션을 보이려고.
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
      matchingJoints, aspect: aspect, pitch: pitch, roll: roll, proportions: matchingProportions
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

/// 못 찾은 관절을 채운다: 기본 서기 자세(정면)를 찾은 관절에 위치·크기만 맞춰 놓고 그 자리를 쓴다.
func completedJoints(_ detected: [PoseJoint: CGPoint], aspect: Double) -> [PoseJoint: CGPoint] {
  let standing = figureJoints(.attention, direction: 0, aspect: aspect)
  let common = PoseJoint.allCases.filter { detected[$0] != nil }
  guard common.count >= 2 else {
    return detected.isEmpty ? standing : detected.merging(standing) { a, _ in a }
  }
  func stats(_ points: [CGPoint]) -> (CGPoint, Double) {
    let n = Double(points.count)
    let c = CGPoint(x: points.reduce(0) { $0 + $1.x } / n, y: points.reduce(0) { $0 + $1.y } / n)
    let r =
      (points.reduce(0) { $0 + ($1.x - c.x) * ($1.x - c.x) + ($1.y - c.y) * ($1.y - c.y) } / n)
      .squareRoot()
    return (c, r)
  }
  let iso = { (p: CGPoint) in CGPoint(x: p.x * aspect, y: p.y) }
  let (dc, dr) = stats(common.map { iso(detected[$0]!) })
  let (sc, sr) = stats(common.map { iso(standing[$0]!) })
  let scale = sr > 1e-9 && dr > 1e-9 ? dr / sr : 1
  var result = detected
  for joint in PoseJoint.allCases where result[joint] == nil {
    let s = iso(standing[joint]!)
    result[joint] = CGPoint(
      x: (dc.x + (s.x - sc.x) * scale) / aspect, y: dc.y + (s.y - sc.y) * scale)
  }
  return result
}

/// 관절에서 등신 표시 점을 짐작한다: 어깨·가랑이(고관절)·무릎은 좌우 관절 높이의 가운데, 머리 끝·턱·발바닥은
/// 7등신 마네킹에서 코·발목과의 거리 비를 빌려 온다. 점은 몸 왼쪽(화면)에 세로로 줄 세운다 — 관절 손잡이와 겹치지 않게.
func estimatedMarks(_ joints: [PoseJoint: CGPoint], aspect: Double) -> [HeightMark: CGPoint] {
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
  let xs = joints.values.map(\.x)
  let left = max((xs.min() ?? 0.5) - 0.08 / aspect, 0.03)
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
