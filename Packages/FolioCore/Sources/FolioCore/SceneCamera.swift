import CoreGraphics
import Foundation
import simd

/// 장면 카메라(투영용). 방향만큼 세로축으로 돌고(방향 0이면 −z를 봐서 마네킹이 카메라를 본다) x축으로 들거나 숙인다.
/// 화면 위치는 렌즈 시프트로 정한다: 광축 대신 바라보는 점을 프레임 위치(`anchor`)에 두고 그 점을 축으로 기울인다 —
/// 빠른 구도가 높이각을 명세대로 둔 채 몸 범위를 프레임에 맞추려면 카메라를 돌리지 않고 화면만 옮겨야 하기 때문이다.
struct SceneCamera {
  var eye: Vec3
  var right: Vec3
  var up: Vec3
  var forward: Vec3
  /// 위로 들면 +, 라디안.
  var pitch: Double
  /// 초점 거리(px).
  var focal: Double
  /// 바라보는 점이 광축에서 벗어나 맺히는 자리(광축 기준 화면 px, 기울이기 전).
  var aim: CGPoint
  /// 바라보는 점이 놓이는 캔버스 px. 기울기는 이 점을 축으로 돈다.
  var anchor: CGPoint
  /// 시계 방향 +, 라디안.
  var roll: Double

  /// 이보다 가까운(카메라 뒤 포함) 부분은 잘라 낸다. 머리 배수.
  static let near = 0.05

  /// `direction`·`pitch`는 라디안. `aim`·`anchor`가 0이면 광축이 캔버스 원점에 맺힌다(크기를 잴 때 쓴다).
  init(
    eye: Vec3, direction: Double, pitch: Double, focal: Double, aim: CGPoint = .zero,
    anchor: CGPoint = .zero, roll: Double = 0
  ) {
    let turn = rotationY(direction)
    self.eye = eye
    right = turn * Vec3(1, 0, 0)
    up = turn * Vec3(0, cos(pitch), sin(pitch))
    forward = turn * Vec3(0, sin(pitch), -cos(pitch))
    self.pitch = pitch
    self.focal = focal
    self.aim = aim
    self.anchor = anchor
    self.roll = roll
  }

  init(_ state: SceneCameraState, size: CGSize) {
    let focal = size.height / 2 / tan(state.lens.verticalFieldOfView * .pi / 360)
    let (ox, oy) = (Double(state.axisOffset.x), Double(state.axisOffset.y))
    self.init(
      eye: Vec3(0, 0, 0), direction: state.direction * .pi / 180, pitch: state.pitch * .pi / 180,
      focal: focal, aim: CGPoint(x: focal * ox, y: -focal * oy),
      anchor: CGPoint(x: state.frame.x * size.width, y: state.frame.y * size.height),
      roll: state.roll * .pi / 180)
    // 바라보는 점을 카메라 좌표 (ox, oy, 1) 방향, 거리 `distance`에 두는 자리가 눈이다.
    let depth = state.distance / (1 + ox * ox + oy * oy).squareRoot()
    let target = Vec3(state.target.x, state.target.y, state.target.z)
    eye = target - (right * (ox * depth) + up * (oy * depth) + forward * depth)
  }

  /// 카메라 좌표: x 오른쪽, y 위, z 앞(깊이).
  func view(_ p: Vec3) -> Vec3 {
    let v = p - eye
    return Vec3(dot(v, right), dot(v, up), dot(v, forward))
  }

  func depth(_ p: Vec3) -> Double { view(p).z }

  /// 카메라 좌표 → 캔버스 px. z가 near보다 커야 한다.
  func image(view v: Vec3) -> CGPoint {
    place(CGPoint(x: focal * v.x / v.z, y: -focal * v.y / v.z))
  }

  func project(_ p: Vec3) -> CGPoint? {
    let v = view(p)
    return v.z > Self.near ? image(view: v) : nil
  }

  /// 광축 기준 화면 px → 캔버스 px: 바라보는 점을 `anchor`에 두고 그 둘레로 기울인다.
  func place(_ q: CGPoint) -> CGPoint {
    let (dx, dy) = (q.x - aim.x, q.y - aim.y)
    guard roll != 0 else { return CGPoint(x: anchor.x + dx, y: anchor.y + dy) }
    let (c, s) = (cos(roll), sin(roll))
    // y가 아래로 +인 화면이라 이 회전이 눈에는 시계 방향이다.
    return CGPoint(x: anchor.x + dx * c - dy * s, y: anchor.y + dx * s + dy * c)
  }

  /// 광축이 맺히는 캔버스 px.
  var principal: CGPoint { place(.zero) }

  /// 3D 선을 카메라 앞에서 자르고 투영한 뒤 화면 사각형으로 자른다. 잘리면 열린 조각 여러 개가 된다.
  func strokes(
    _ points: [Vec3], closed: Bool = false, kind: GuideStroke.Kind, isBehind: Bool = false,
    clip rect: CGRect
  ) -> [GuideStroke] {
    guard points.count >= 2 else { return [] }
    let views = points.map(view)
    let front = clipPolyline(views, closed: closed, segment: Self.nearInterval, lerp: lerp3)
    var result: [GuideStroke] = []
    for piece in front.pieces(of: views, closed: closed) {
      let projected = piece.points.map { image(view: $0) }
      let inside = clipPolyline(
        projected, closed: piece.closed, segment: { rectInterval($0, $1, rect) }, lerp: lerp2)
      for part in inside.pieces(of: projected, closed: piece.closed)
      where !isDegenerate(part.points) {
        result.append(
          GuideStroke(kind: kind, points: part.points, closed: part.closed, isBehind: isBehind))
      }
    }
    return result
  }

  static func nearInterval(_ a: Vec3, _ b: Vec3) -> (Double, Double)? {
    let (za, zb) = (a.z - near, b.z - near)
    if za >= 0 && zb >= 0 { return (0, 1) }
    if za < 0 && zb < 0 { return nil }
    let t = za / (za - zb)
    return za < 0 ? (t, 1) : (0, t)
  }

  /// 지평선(바닥 평면의 무한 원점들) — 기울기까지 넣은 화면 위의 직선을 두 점으로 돌려준다.
  var horizon: (CGPoint, CGPoint) {
    // 수평 방향의 점은 카메라 좌표에서 y/z = −tan(pitch)라 화면에서는 광축보다 focal·tan(pitch) 아래다.
    let y = focal * tan(pitch)
    let far = 1e5
    return (place(CGPoint(x: -far, y: y)), place(CGPoint(x: far, y: y)))
  }
}

// MARK: - 자르기

/// 잘린 결과. 하나도 잘리지 않았으면 원래 선(닫힘 그대로)을 쓴다.
enum Clipped<P> {
  case whole
  case pieces([[P]])

  func pieces(of original: [P], closed: Bool) -> [(points: [P], closed: Bool)] {
    switch self {
    case .whole: [(original, closed)]
    case .pieces(let parts): parts.map { ($0, false) }
    }
  }
}

/// 선분마다 남길 구간 [t0, t1]을 받아 선을 이어 붙인다. 닫힌 선이 시작점에서 끊기지 않았으면 처음과 끝 조각을 잇는다.
func clipPolyline<P>(
  _ points: [P], closed: Bool, segment: (P, P) -> (Double, Double)?,
  lerp: (P, P, Double) -> P
) -> Clipped<P> {
  let n = points.count
  let count = closed ? n : n - 1
  var pieces: [[P]] = []
  var current: [P] = []
  var whole = true
  var startsAtFirst = false
  var endsAtFirst = false
  for i in 0..<count {
    let (a, b) = (points[i], points[(i + 1) % n])
    guard let (t0, t1) = segment(a, b) else {
      whole = false
      if !current.isEmpty { pieces.append(current) }
      current = []
      continue
    }
    if t0 > 0 || t1 < 1 { whole = false }
    let end = t1 >= 1 ? b : lerp(a, b, t1)
    if t0 <= 0 && !current.isEmpty {
      current.append(end)
    } else {
      if !current.isEmpty { pieces.append(current) }
      current = [t0 <= 0 ? a : lerp(a, b, t0), end]
    }
    if i == 0 { startsAtFirst = t0 <= 0 }
    if i == count - 1 { endsAtFirst = closed && t1 >= 1 }
    if t1 < 1 {
      pieces.append(current)
      current = []
    }
  }
  if !current.isEmpty { pieces.append(current) }
  if whole { return .whole }
  if closed && startsAtFirst && endsAtFirst && pieces.count >= 2 {
    let last = pieces.removeLast()
    pieces[0] = Array(last.dropLast()) + pieces[0]
  }
  return .pieces(pieces)
}

/// Liang–Barsky: 선분 a→b 가운데 사각형 안에 드는 구간.
func rectInterval(_ a: CGPoint, _ b: CGPoint, _ rect: CGRect) -> (Double, Double)? {
  let (dx, dy) = (b.x - a.x, b.y - a.y)
  var t0 = 0.0
  var t1 = 1.0
  let tests: [(p: Double, q: Double)] = [
    (-dx, a.x - rect.minX), (dx, rect.maxX - a.x), (-dy, a.y - rect.minY), (dy, rect.maxY - a.y),
  ]
  for (p, q) in tests {
    if p == 0 {
      if q < 0 { return nil }
    } else {
      let t = q / p
      if p < 0 { t0 = max(t0, t) } else { t1 = min(t1, t) }
    }
  }
  return t0 <= t1 ? (t0, t1) : nil
}

func lerp3(_ a: Vec3, _ b: Vec3, _ t: Double) -> Vec3 { a + (b - a) * t }

func lerp2(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
  CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
}

private func isDegenerate(_ points: [CGPoint]) -> Bool {
  guard points.count >= 2, let first = points.first else { return true }
  return points.allSatisfy { abs($0.x - first.x) < 1e-6 && abs($0.y - first.y) < 1e-6 }
}

// MARK: - 구

/// 카메라에서 본 구의 윤곽(접하는 원). 원근이 있으면 화면에서는 살짝 타원이 된다.
func sphereOutline(center c: Vec3, radius r: Double, eye: Vec3, count: Int) -> [Vec3] {
  let toward = c - eye
  let d = length(toward)
  guard d > r * 1.0001 else { return [] }
  let u = toward / d
  let ringCenter = c - u * (r * r / d)
  let ringRadius = r * sqrt(d * d - r * r) / d
  let (a, b) = perpendiculars(u)
  return unitCircle(count).map { ringCenter + (a * $0.x + b * $0.y) * ringRadius }
}

/// 크기를 맞출 때 같은 원을 수십 번 다시 만들므로 삼각함수 값을 미리 둔다.
private let headCircle = makeUnitCircle(headOutlineCount)

private func unitCircle(_ count: Int) -> [CGPoint] {
  count == headOutlineCount ? headCircle : makeUnitCircle(count)
}

private func makeUnitCircle(_ count: Int) -> [CGPoint] {
  (0..<count).map { i in
    let t = Double(i) / Double(count) * 2 * .pi
    return CGPoint(x: cos(t), y: sin(t))
  }
}

/// u에 수직인 두 단위 벡터. 첫째는 되도록 화면 가로(x)에 가깝게 잡아 원의 시작점이 늘 같은 쪽에 오게 한다.
func perpendiculars(_ u: Vec3) -> (Vec3, Vec3) {
  let helper = abs(u.y) < 0.99 ? Vec3(0, 1, 0) : Vec3(1, 0, 0)
  let a = normalize(cross(helper, u))
  return (a, cross(u, a))
}

// MARK: - 크기·위치 맞춤

/// 샷이 정한 몸 범위의 맨 아래(명세 「빠른 구도 규칙」).
struct ShotRange {
  /// 화면에서 맨 아래로 맞출 점들(전신은 발바닥 네 점, 나머지는 한 점).
  let bottom: [Vec3]
  /// 프레임 아래 끝에서 얼마나 위에 두는지(프레임 높이 비율).
  let bottomMargin: Double
  /// 머리보다 높이 올라간 몸통 관절(무릎 꿇고 손 짚기의 골반 같은). 서 있는 포즈에서는 늘 비어 있다.
  let raised: [Vec3]

  init(_ shot: ShotSize, body: PosedBody) {
    let top = body.headTop.y
    raised = [Bone.hips, .spine, .chest, .neck, .leftUpperLeg, .rightUpperLeg].map(body.joint)
      .filter { $0.y > top }
    func middle(_ a: Bone, _ b: Bone) -> Vec3 { (body.joint(a) + body.joint(b)) / 2 }
    let l = body.skeleton.lines
    var points: [Vec3]
    let standing: Double
    switch shot {
    case .full:
      points = body.soles(.left) + body.soles(.right)
      bottomMargin = 0.08
      standing = l.heads
    case .knee:
      points = [middle(.leftLowerLeg, .rightLowerLeg)]
      bottomMargin = 0
      standing = l.heads - l.knee
    case .waist:
      points = [middle(.leftUpperLeg, .rightUpperLeg)]
      bottomMargin = 0
      standing = l.heads - l.crotch
    case .bust:
      points = [body.chestLine]
      bottomMargin = 0
      standing = l.heads - l.guide.chest
    case .face:
      points = [middle(.leftUpperArm, .rightUpperArm)]
      bottomMargin = 0
      standing = l.heads - l.shoulder
    }
    // 몸을 눕히듯 숙인 포즈(무릎 꿇고 손 짚기)는 머리와 골반 높이가 거의 같아 범위가 사라지고 카메라가 몸 속까지 다가간다 —
    // 범위가 서 있을 때의 0.4배보다 짧으면 아래 끝을 그만큼 내린다. 서거나 웅크린 포즈는 늘 이보다 길어 그대로다.
    let short = 0.4 * standing - (top - points.map(\.y).min()!)
    if short > 0 { points = points.map { $0 - Vec3(0, short, 0) } }
    bottom = points
  }

  var bottomCenter: Vec3 { bottom.reduce(Vec3(0, 0, 0), +) / Double(bottom.count) }
  var bottomHeight: Double { bottom.map(\.y).min()! }
}

/// 머리 끝을 맞출 위치(프레임 위에서 높이 비율).
let headTopMargin = 0.08
/// 머리 윤곽을 그릴 때와 크기를 맞출 때 같은 점 수를 써야 맞춘 머리 끝과 그린 머리 끝이 같다.
let headOutlineCount = 72

extension SceneCameraState {
  /// 빠른 구도(명세 「빠른 구도 규칙」): 샷·앵글·방향·렌즈(와 옛 장면의 기울기)로 카메라 값을 만든다.
  public static func quick(
    shot: ShotSize, angle: CameraAngle, direction: Double, lens: Lens, roll: Double = 0,
    motion: Motion, aspect: FrameAspect, proportions: ProportionSet
  ) -> SceneCameraState {
    let (w, h) = aspect.canvasSize
    return quick(
      shot: shot, angle: angle, direction: direction, lens: lens, roll: roll,
      body: Skeleton(proportions: proportions).pose(motion),
      size: CGSize(width: w, height: h))
  }

  /// 카메라 높이·숙임·거리·렌즈 시프트를 규칙대로 정한다. 마네킹은 돌리지 않고 카메라를 방향만큼 돌려 세운다.
  static func quick(
    shot: ShotSize, angle: CameraAngle, direction: Double, lens: Lens, roll: Double,
    body: PosedBody, size: CGSize
  ) -> SceneCameraState {
    quick(
      shot: shot, pitch: .angle(angle), direction: direction, lens: lens, roll: roll, body: body,
      size: size)
  }

  /// 빠른 구도의 높이각. 메뉴의 세 앵글은 명세 값이고, 포즈의 시작 카메라는 그 밖의 높이각(로우 +40°, 하이 −45° 같은)도 쓴다.
  enum QuickPitch {
    case angle(CameraAngle)
    case degrees(Double)

    /// 메뉴 앵글과 같은 높이각은 그 앵글로 읽는다 — 같은 카메라가 나와야 손대지 않은 빠른 구도로 알아본다.
    var menuAngle: CameraAngle? {
      switch self {
      case .angle(let angle): return angle
      case .degrees(let d):
        if d == 0 { return .eye }
        if d == 20 { return .low }
        if d == -30 { return .high }
        return nil
      }
    }

    var degrees: Double {
      switch self {
      case .angle(.eye): 0
      case .angle(.low): 20
      case .angle(.high): -30
      case .degrees(let d): d
      }
    }
  }

  static func quick(
    shot: ShotSize, pitch: QuickPitch, direction: Double, lens: Lens, roll: Double,
    body: PosedBody, size: CGSize
  ) -> SceneCameraState {
    let range = ShotRange(shot, body: body)
    let head = body.headCenter
    let radius = body.skeleton.headRadius
    // 프레임 위 8%에 맞추는 것은 머리 끝이다. 머리보다 높이 올라간 몸통(무릎 꿇고 손 짚기)이 있으면 그 꼭대기까지 함께 담는다.
    let top = range.raised.max { $0.y < $1.y } ?? body.headTop
    let topHeight = max(head.y + radius, top.y)
    let bottomHeight = range.bottomHeight
    let span = max(topHeight - bottomHeight, 0.1)

    // 로우는 범위 아래쪽에서 조금 위에 둔다 — 바닥에 붙이면 바닥 격자가 한 줄로 눌린다.
    // 하이는 머리 위로 범위의 3분의 1쯤 띄워야 30° 숙였을 때 정수리와 어깨가 함께 보인다.
    // 메뉴에 없는 높이각은 같은 쪽 규칙을 쓰고, 더 숙일수록 그만큼 더 높이 띄운다.
    let pitchDegrees: Double
    let height: Double
    let low = max(bottomHeight + span * 0.15, body.skeleton.lines.heads * 0.1)
    switch pitch.menuAngle {
    case .eye:
      pitchDegrees = 0
      height = topHeight - 0.5
    case .low:
      pitchDegrees = 20
      height = low
    case .high:
      pitchDegrees = -30
      height = topHeight + span * 0.35
    case nil:
      pitchDegrees = pitch.degrees
      height =
        pitchDegrees > 0
        ? low : topHeight + span * 0.35 * tan(-pitchDegrees * .pi / 180) / tan(30 * .pi / 180)
    }

    let turn = normalizedDegrees(direction)
    let focal = size.height / 2 / tan(lens.verticalFieldOfView * .pi / 360)
    // 몸 중심을 광축 앞에 두고 리드 룸 규칙을 이 점에 적용한다. 얼굴·가슴 위 샷은 담긴 범위의 가운데,
    // 그보다 넓은 샷은 머리 끝과 골반의 가운데다 — 앉아서 앞으로 뻗은 무릎이나 내디딘 발에 끌려 머리가 프레임 옆으로 밀리지 않게.
    // 이 점이 곧 손으로 돌 때 바라보는 점이다.
    let pelvis = (body.joint(.leftUpperLeg) + body.joint(.rightUpperLeg)) / 2
    let lower = [.face, .bust].contains(shot) ? range.bottomCenter : pelvis
    let anchor = (top + lower) / 2
    let back = rotationY(turn * .pi / 180) * Vec3(0, 0, 1)
    func camera(distance: Double) -> SceneCamera {
      SceneCamera(
        eye: Vec3(anchor.x, height, anchor.z) + back * distance, direction: turn * .pi / 180,
        pitch: pitchDegrees * .pi / 180, focal: focal)
    }

    // 화면에서 머리 끝과 범위 아래 끝 사이 거리(px). 점이 카메라 뒤로 가거나 화각 밖 멀리 벗어나면 「너무 가까움」으로 본다.
    func measure(_ cam: SceneCamera) -> (top: Double, bottom: Double)? {
      let outline = sphereOutline(
        center: head, radius: radius, eye: cam.eye, count: headOutlineCount)
      guard !outline.isEmpty else { return nil }
      let tops = outline + range.raised
      let points = tops + range.bottom
      var topY = Double.infinity
      var bottomY = -Double.infinity
      for (i, p) in points.enumerated() {
        let v = cam.view(p)
        guard v.z > SceneCamera.near, v.z > 0.4 * length(v) else { return nil }
        let y = cam.image(view: v).y
        if i < tops.count { topY = min(topY, y) } else { bottomY = max(bottomY, y) }
      }
      return (topY, bottomY)
    }

    let target = size.height * (1 - headTopMargin - range.bottomMargin)
    // 원근 때문에 거리와 화면 크기가 정확히 반비례하지 않아서, 투영한 점으로 거리를 반복해 맞춘다.
    // 너무 가까워 잴 수 없는 거리는 「아직 크다」로 본다.
    func excess(_ distance: Double) -> Double {
      guard let m = measure(camera(distance: distance)) else { return .infinity }
      return m.bottom - m.top - target
    }
    var farther = span * 4
    while farther < 1e4, excess(farther) > 0 { farther *= 2 }
    // 몸이 낮고 넓게 퍼진 포즈(무릎 꿇고 손 짚기)는 범위가 짧아 카메라가 몸 안까지 다가갈 수 있다 — 몸 밖에서 멈춘다.
    // 서 있는 포즈는 맞춘 거리가 늘 이보다 멀어서 그대로다.
    let clear = BodyVolumes(body).exit(
      from: Vec3(anchor.x, height, anchor.z), along: back, padding: CameraControl.clearance)
    let distance = max(
      findRoot(excess, between: 0, and: farther, tolerance: target * 1e-12), clear)

    let cam = camera(distance: distance)
    let measured = measure(cam) ?? (0, 0)
    let x = leadRoomX(yaw: turn, width: size.width)
    // 광축이 맺히는 자리(기울이기 전). 머리 끝이 위 8%에 온다.
    let principal = CGPoint(x: x, y: size.height * headTopMargin - measured.top)
    let v = cam.view(anchor)
    let seen = CGPoint(x: principal.x + focal * v.x / v.z, y: principal.y - focal * v.y / v.z)
    // 몸이 놓인 세로선의 가운데를 축으로 기울여야 기울여도 몸이 구도에서 정한 자리에 남는다.
    // 바라보는 점의 자리를 그 축 둘레로 돌려 두면, 바라보는 점 둘레로 기울이는 카메라가 같은 그림을 낸다.
    let pivot = CGPoint(x: x, y: size.height / 2)
    let r = roll * .pi / 180
    let (dx, dy) = (seen.x - pivot.x, seen.y - pivot.y)
    let placed = CGPoint(
      x: pivot.x + dx * cos(r) - dy * sin(r), y: pivot.y + dx * sin(r) + dy * cos(r))
    let state = SceneCameraState(
      direction: turn, pitch: pitchDegrees, distance: length(anchor - cam.eye),
      target: ScenePoint(x: anchor.x, y: anchor.y, z: anchor.z),
      frame: CGPoint(x: placed.x / size.width, y: placed.y / size.height), roll: roll, lens: lens,
      axisOffset: CGPoint(x: v.x / v.z, y: v.y / v.z))
    // 머리 끝과 범위 아래 끝으로 맞추는 규칙은 선 몸을 전제로 한다. 몸을 바닥 가까이 눕힌 포즈를 위에서 보면 그 규칙으로는
    // 머리가 프레임 밖으로 나가므로, 그때만 몸 전체를 프레임에 담는다(선 포즈는 늘 머리가 프레임 안이라 그대로다).
    let check = SceneCamera(state, size: size)
    let inside = check.project(head).map {
      $0.x > 0 && $0.x < size.width && $0.y > 0 && $0.y < size.height
    }
    guard inside != true else { return state }
    return state.fitting(
      body, size: size, margin: 0.06, centerX: true, centerY: true, tighten: true)
  }
}

extension SceneCameraState {
  /// 몸 전체(손끝·발끝까지)가 프레임 가장자리에서 `margin`(짧은 변의 몫) 안쪽에 들어오게 맞춘다. 빠른 구도는 머리 끝으로
  /// 크기를 맞추므로 팔을 든 자세나 머리가 골반보다 낮은 자세(무릎 꿇고 손 짚기)에서 몸이 잘린다 — 포즈 카드와 전신 시작
  /// 카메라는 몸 전체를 보여야 해서 이것을 더한다. `centerX`·`centerY`면 그 방향으로 몸을 프레임 가운데에 옮기고,
  /// 아니면 바라보는 점의 자리(리드 룸)를 지킨 채 멀어진다. `tighten`이면 넉넉할 때 가까이도 간다.
  func fitting(
    _ body: PosedBody, size: CGSize, margin: Double, centerX: Bool, centerY: Bool, tighten: Bool
  ) -> SceneCameraState {
    fitting(
      { camera in
        var points = Bone.allCases.map(body.joint)
        for side in Side.allCases {
          points += [body.handTip(side), body.toe(side), body.heelCenter(side)] + body.soles(side)
        }
        return points + Self.headOutline(body, camera)
      }, size: size, margin: margin, centerX: centerX, centerY: centerY, tighten: tighten)
  }

  /// 그 카메라에서 본 머리 윤곽(머리 구에 접하는 원).
  static func headOutline(_ body: PosedBody, _ camera: SceneCamera) -> [Vec3] {
    sphereOutline(
      center: body.headCenter, radius: body.skeleton.headRadius, eye: camera.eye,
      count: headOutlineCount)
  }

  /// `points`(그 카메라에서 정한 점들)가 프레임 안에 들어오게 맞춘다.
  func fitting(
    _ points: (SceneCamera) -> [Vec3], size: CGSize, margin: Double, centerX: Bool,
    centerY: Bool, tighten: Bool
  ) -> SceneCameraState {
    var state = self
    let inset = margin * min(size.width, size.height)
    let room = (width: size.width - 2 * inset, height: size.height - 2 * inset)
    for _ in 0..<24 {
      let camera = SceneCamera(state, size: size)
      let points = points(camera)
      let projected = points.compactMap(camera.project)
      guard !points.isEmpty, projected.count == points.count else {
        state.distance *= 1.3
        continue
      }
      let xs = projected.map { Double($0.x) }
      let ys = projected.map { Double($0.y) }
      var (minX, maxX, minY, maxY) = (xs.min()!, xs.max()!, ys.min()!, ys.max()!)
      if centerX {
        let shift = size.width / 2 - (minX + maxX) / 2
        state.frame.x += shift / size.width
        (minX, maxX) = (minX + shift, maxX + shift)
      }
      if centerY {
        let shift = size.height / 2 - (minY + maxY) / 2
        state.frame.y += shift / size.height
        (minY, maxY) = (minY + shift, maxY + shift)
      }
      // 거리를 바꾸면 바라보는 점은 화면에서 그대로이고 나머지가 그 점 쪽으로 모이므로, 그 점에서 잰 거리의 비로 맞춘다.
      let anchor = CGPoint(x: state.frame.x * size.width, y: state.frame.y * size.height)
      func ratio(_ low: Double, _ high: Double, _ center: Double, _ length: Double, _ fit: Double)
        -> Double
      {
        var k = 0.0
        if low < center, center - inset > 0 { k = max(k, (center - low) / (center - inset)) }
        if high > center, length - inset - center > 0 {
          k = max(k, (high - center) / (length - inset - center))
        }
        return k > 0 ? k : (high - low) / fit
      }
      var k = max(
        ratio(minX, maxX, anchor.x, size.width, room.width),
        ratio(minY, maxY, anchor.y, size.height, room.height))
      if !tighten { k = max(k, 1) }
      if abs(k - 1) < 1e-3 { break }
      state.distance *= k
    }
    return state
  }
}

/// 부호가 바뀌는 구간 [a, b] 안의 근(f(a) > 0 ≥ f(b) 쪽으로 좁힌다). Illinois 방식 할선법이라 몇 번 만에 수렴하고,
/// f가 무한대(잴 수 없음)인 곳에서는 반으로 나눠 구간을 지킨다. 돌려주는 값은 늘 f ≤ 0 쪽 끝이다.
func findRoot(
  _ f: (Double) -> Double, between a: Double, and b: Double, tolerance: Double
) -> Double {
  var (a, fa) = (a, f(a))
  var (b, fb) = (b, f(b))
  if fb > 0 { return b }
  var side = 0
  for _ in 0..<100 {
    let x = fa.isFinite && fa != fb ? b - fb * (b - a) / (fb - fa) : (a + b) / 2
    let mid = x > min(a, b) && x < max(a, b) ? x : (a + b) / 2
    let fm = f(mid)
    if fm > 0 {
      (a, fa) = (mid, fm)
      if side == -1, fb.isFinite { fb /= 2 }
      side = -1
    } else {
      (b, fb) = (mid, fm)
      if side == 1, fa.isFinite { fa /= 2 }
      side = 1
    }
    if abs(fm) <= tolerance || abs(b - a) <= 1e-12 * max(1, abs(b)) { break }
  }
  return b
}

/// 명세 「가로 위치」: 정면·뒤에서 30° 안이면 가운데, 옆으로 보면 보는 쪽을 비우고 반대쪽 3분할 선에 둔다.
func leadRoomX(yaw: Double, width: Double) -> Double {
  var a = yaw.truncatingRemainder(dividingBy: 360)
  if a < 0 { a += 360 }
  let offFrontOrBack = min(a, abs(a - 180), 360 - a)
  if offFrontOrBack <= 30 + 1e-9 { return width / 2 }
  // 0°~180° 사이는 화면 왼쪽을 본다 → 왼쪽을 비우고 오른쪽 3분할 선.
  return a < 180 ? width * 2 / 3 : width / 3
}

// MARK: - 손동작

/// 캔버스 위 손동작을 카메라 값으로 바꾼다(명세 「구도 잡기와 그리기」의 조작 표). 끄는 동안 몸은 바뀌지 않으므로
/// 손동작을 시작할 때 한 번 만들어 둔다.
///
/// 이동량은 화면에 보이는 프레임의 짧은 변에 대한 비율이다(오른쪽·아래가 +). 캔버스 확대 배율이나 기기 크기와 상관없이
/// 같은 손놀림이 프레임에 견주어 같은 만큼 움직이게 하려고 — 두 손가락 끌기는 이 비율 그대로 마네킹이 손가락을 따라간다.
/// 함수마다 손동작을 시작할 때의 카메라와 그때부터 쌓인 양을 받는다. 끝값에서 멈추는 범위와 기울기 0 붙이기가
/// 쌓인 양에서 정해져야 손을 되돌렸을 때 같은 자리로 돌아오기 때문이다.
public struct CameraControl: Sendable {
  /// 프레임 짧은 변만큼 끌면 도는 각도(방향·높이각).
  public static let degreesPerFrame = 120.0
  /// 기울기를 0으로 붙이는 범위, 도(명세: ±5°). 10° 미만의 더치는 실수로 읽히고, 손가락으로 정확히 0에 돌려놓기도 어려워서.
  public static let rollSnap = 5.0
  /// 카메라와 몸 겉면 사이에 남기는 틈, 머리 배수.
  public static let clearance = 0.2

  let size: CGSize
  let volumes: BodyVolumes
  /// 아주 멀리 가도 마네킹이 점으로 사라지지 않게 키에 묶어 둔다(망원 전신 거리의 아홉 배쯤).
  public let maximumDistance: Double

  public init(settings: SceneSettings, proportions: ProportionSet) {
    let (w, h) = settings.aspect.canvasSize
    size = CGSize(width: w, height: h)
    volumes = BodyVolumes(Skeleton(proportions: proportions).pose(settings.motion))
    maximumDistance = proportions.heads * 40
  }

  /// 펜슬·한 손가락 끌기. 마네킹을 손으로 잡아 돌리듯 — 오른쪽으로 끌면 마네킹 앞면이 오른쪽으로 돌고(방향이 줄고),
  /// 아래로 끌면 윗면이 보이게 위에서 내려다본다(높이각이 준다).
  public func orbit(_ camera: SceneCameraState, by drag: CGVector) -> SceneCameraState {
    var c = camera
    c.direction = normalizedDegrees(c.direction - drag.dx * Self.degreesPerFrame)
    c.pitch = clamp(c.pitch - drag.dy * Self.degreesPerFrame, SceneCameraState.pitchRange)
    // 돌다가 카메라 앞에 몸이 오면 거리를 밀어낸다. 시작 거리에서 다시 재므로 몸을 지나면 원래 거리로 돌아온다.
    return limitDistance(c)
  }

  /// 두 손가락 벌리기(`scale` > 1)·오므리기. 벌린 만큼 가까이 간다.
  public func zoom(_ camera: SceneCameraState, by scale: Double) -> SceneCameraState {
    guard scale.isFinite, scale > 0 else { return camera }
    var c = camera
    c.distance /= scale
    return limitDistance(c)
  }

  /// 두 손가락 끌기. 바라보는 점이 손가락을 따라 프레임 안에서 옮겨 간다. 프레임 밖으로는 나가지 않는다
  /// (이미 밖에 있던 값은 그 자리에서 더 나가지만 않게).
  public func pan(_ camera: SceneCameraState, by drag: CGVector) -> SceneCameraState {
    let short = min(size.width, size.height)
    var c = camera
    c.frame.x = limit(c.frame.x + drag.dx * short / size.width, from: camera.frame.x)
    c.frame.y = limit(c.frame.y + drag.dy * short / size.height, from: camera.frame.y)
    return c
  }

  /// 두 손가락 돌리기(도, 시계 방향 +).
  public func roll(_ camera: SceneCameraState, by degrees: Double) -> SceneCameraState {
    guard degrees.isFinite else { return camera }
    var c = camera
    let r = clamp(camera.roll + degrees, SceneCameraState.rollRange)
    c.roll = abs(r) < Self.rollSnap ? 0 : r
    return c
  }

  /// 렌즈를 바꾸며 바라보는 점 둘레의 크기가 그대로 보이게 거리를 함께 옮긴다.
  public func changeLens(_ camera: SceneCameraState, to lens: Lens) -> SceneCameraState {
    var c = camera
    c.distance *=
      tan(camera.lens.verticalFieldOfView * .pi / 360) / tan(lens.verticalFieldOfView * .pi / 360)
    c.lens = lens
    return limitDistance(c)
  }

  /// 이 방향·높이각·렌즈에서 가장 가까운 거리. 카메라가 몸 안으로 들어가지 않고, 프레임 짧은 변에 머리 하나는 담긴다 —
  /// 그보다 가까우면 (특히 망원에서) 몸의 선이 모두 프레임 밖으로 나가 빈 종이만 보이기 쉽다.
  public func minimumDistance(_ camera: SceneCameraState) -> Double {
    var probe = camera
    probe.distance = 1
    let cam = SceneCamera(probe, size: size)
    let target = Vec3(camera.target.x, camera.target.y, camera.target.z)
    let outward = cam.eye - target
    let halfShort =
      tan(camera.lens.verticalFieldOfView * .pi / 360) * min(size.width, size.height) / size.height
    let framed = 0.5 / halfShort
    // 바라보는 점이 몸 밖에 있어도 렌즈가 그 점에 닿지 않게 한다.
    return max(
      volumes.exit(from: target, along: outward, padding: Self.clearance), Self.clearance, framed)
  }

  func limitDistance(_ camera: SceneCameraState) -> SceneCameraState {
    var c = camera
    let lower = minimumDistance(c)
    c.distance = min(max(c.distance, lower), max(maximumDistance, lower))
    return c
  }

  private func limit(_ value: Double, from start: Double) -> Double {
    min(max(value, min(0, start)), max(1, start))
  }
}

private func clamp(_ value: Double, _ range: ClosedRange<Double>) -> Double {
  min(max(value, range.lowerBound), range.upperBound)
}

/// 카메라가 들어가면 안 되는 몸 부피: 머리·관절·팔다리는 구를 이어 놓고, 가슴·골반은 뼈에 붙은 상자로 둔다.
/// 그림에 쓰는 굵기를 그대로 쓰므로, 카메라가 그려진 몸 겉선 안으로 들어가지 않는다.
struct BodyVolumes: Sendable {
  struct Box: Sendable {
    /// 몸 좌표 → 상자 좌표(쉬는 자세의 뼈 좌표)로 옮기는 회전과 이동.
    let rotation: Rotation
    let origin: Vec3
    let rest: Vec3
    let min: Vec3
    let max: Vec3
  }

  var spheres: [(center: Vec3, radius: Double)] = []
  var boxes: [Box] = []

  init(_ body: PosedBody) {
    let s = body.skeleton
    spheres.append((body.headCenter, s.headRadius))
    func tube(_ a: Vec3, _ b: Vec3, _ radii: (Double, Double)) {
      // 구 사이 간격을 가는 쪽 반지름의 절반으로 두면 이어 놓은 구가 원통을 빈틈없이 덮는다.
      let n = Int((length(b - a) / max(Swift.min(radii.0, radii.1) * 0.5, 1e-3)).rounded(.up))
      for i in 0...max(n, 1) {
        let t = Double(i) / Double(max(n, 1))
        spheres.append((a + (b - a) * t, radii.0 + (radii.1 - radii.0) * t))
      }
    }
    tube(body.joint(.neck), body.joint(.head), s.radii(.neck))
    for chain in LimbChain.all {
      let b = chain.bones
      tube(body.joint(b[0]), body.joint(b[1]), s.radii(b[0]))
      tube(body.joint(b[1]), body.joint(b[2]), s.radii(b[1]))
      if chain.kind == .arm {
        tube(body.joint(b[2]), body.handTip(chain.side), s.radii(b[2]))
      } else {
        tube(body.heelCenter(chain.side), body.toe(chain.side), s.radii(b[2]))
      }
      for bone in b { spheres.append((body.joint(bone), s.jointRadius(bone))) }
    }
    for block in s.blocks {
      let x = Swift.max(block.bottomHalf.x, block.topHalf.x)
      let z = Swift.max(block.bottomHalf.z, block.topHalf.z)
      boxes.append(
        Box(
          rotation: body.rotation[block.bone].transpose, origin: body.joint(block.bone),
          rest: s.restPosition(block.bone), min: Vec3(-x, block.bottom, -z),
          max: Vec3(x, block.top, z)))
    }
  }

  /// `start`에서 `direction` 쪽으로 나아갈 때 마지막으로 몸(겉면을 `padding`만큼 부풀린 것)을 빠져나오는 거리.
  /// 몸에 닿지 않으면 0.
  func exit(from start: Vec3, along direction: Vec3, padding: Double) -> Double {
    let u = normalize(direction)
    var far = 0.0
    for (c, r) in spheres {
      let m = c - start
      let t = dot(m, u)
      let gap = dot(m, m) - t * t
      let reach = (r + padding) * (r + padding)
      if gap < reach { far = Swift.max(far, t + (reach - gap).squareRoot()) }
    }
    for box in boxes {
      // 상자 좌표에서 판(slab)마다 들어가고 나오는 거리를 잰다.
      let o = box.rotation * (start - box.origin) + box.rest
      let d = box.rotation * u
      var enter = -Double.infinity
      var leave = Double.infinity
      var hit = true
      for axis in 0..<3 {
        let lo = box.min[axis] - padding
        let hi = box.max[axis] + padding
        if abs(d[axis]) < 1e-12 {
          if o[axis] < lo || o[axis] > hi { hit = false }
          continue
        }
        let (t1, t2) = ((lo - o[axis]) / d[axis], (hi - o[axis]) / d[axis])
        enter = Swift.max(enter, Swift.min(t1, t2))
        leave = Swift.min(leave, Swift.max(t1, t2))
      }
      if hit, enter <= leave, leave > 0 { far = Swift.max(far, leave) }
    }
    return far
  }
}
