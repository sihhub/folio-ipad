import CoreGraphics
import Foundation
import simd

/// 장면 카메라. 늘 −z 쪽을 보고(그래서 방향 0°의 마네킹이 카메라를 본다), x축으로만 들거나 숙인다.
/// 크기·위치 맞춤은 렌즈 시프트(주점 이동)로 한다 — 카메라 높이와 숙임을 명세대로 둔 채 몸 범위를 프레임에 맞추려면
/// 카메라를 돌리지 않고 화면만 옮겨야 하기 때문이다. 수평 카메라라면 세로선이 그대로 세로로 남는다.
struct SceneCamera {
  static let verticalFieldOfView = 35.0 * Double.pi / 180

  var eye: Vec3
  /// 위로 들면 +, 라디안.
  var pitch: Double
  /// 초점 거리(px).
  var focal: Double
  /// 더치를 넣기 전 화면에서 광축이 닿는 점.
  var principal: CGPoint
  /// 시계 방향 +, 라디안.
  var dutch: Double
  var pivot: CGPoint

  /// 이보다 가까운(카메라 뒤 포함) 부분은 잘라 낸다. 머리 배수.
  static let near = 0.05

  var right: Vec3 { Vec3(1, 0, 0) }
  var up: Vec3 { Vec3(0, cos(pitch), sin(pitch)) }
  var forward: Vec3 { Vec3(0, sin(pitch), -cos(pitch)) }

  /// 카메라 좌표: x 오른쪽, y 위, z 앞(깊이).
  func view(_ p: Vec3) -> Vec3 {
    let v = p - eye
    return Vec3(dot(v, right), dot(v, up), dot(v, forward))
  }

  func depth(_ p: Vec3) -> Double { view(p).z }

  /// 카메라 좌표 → 캔버스 px. z가 near보다 커야 한다.
  func image(view v: Vec3) -> CGPoint {
    tilt(CGPoint(x: principal.x + focal * v.x / v.z, y: principal.y - focal * v.y / v.z))
  }

  func project(_ p: Vec3) -> CGPoint? {
    let v = view(p)
    return v.z > Self.near ? image(view: v) : nil
  }

  func tilt(_ p: CGPoint) -> CGPoint {
    guard dutch != 0 else { return p }
    let (dx, dy) = (p.x - pivot.x, p.y - pivot.y)
    let (c, s) = (cos(dutch), sin(dutch))
    // y가 아래로 +인 화면이라 이 회전이 눈에는 시계 방향이다.
    return CGPoint(x: pivot.x + dx * c - dy * s, y: pivot.y + dx * s + dy * c)
  }

  /// 3D 선을 카메라 앞에서 자르고 투영한 뒤 화면 사각형으로 자른다. 잘리면 열린 조각 여러 개가 된다.
  func strokes(
    _ points: [Vec3], closed: Bool = false, kind: GuideStroke.Kind, isBehind: Bool = false,
    clip rect: CGRect
  ) -> [GuideStroke] {
    guard points.count >= 2 else { return [] }
    let views = points.map(view)
    let front = clipPolyline(views, closed: closed, segment: Self.nearInterval, lerp: lerp3)
    var result: [GuideStroke] = []
    for piece in front.pieces(of: views) {
      let projected = piece.points.map { image(view: $0) }
      let inside = clipPolyline(
        projected, closed: piece.closed, segment: { rectInterval($0, $1, rect) }, lerp: lerp2)
      for part in inside.pieces(of: projected) where !isDegenerate(part.points) {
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

  /// 지평선(바닥 평면의 무한 원점들) — 더치까지 넣은 화면 위의 직선을 두 점으로 돌려준다.
  var horizon: (CGPoint, CGPoint) {
    // 수평 방향의 점은 카메라 좌표에서 y/z = −tan(pitch)라 화면에서는 주점보다 focal·tan(pitch) 아래다.
    let y = principal.y + focal * tan(pitch)
    let far = 1e5
    return (tilt(CGPoint(x: principal.x - far, y: y)), tilt(CGPoint(x: principal.x + far, y: y)))
  }
}

// MARK: - 자르기

/// 잘린 결과. 하나도 잘리지 않았으면 원래 선(닫힘 그대로)을 쓴다.
enum Clipped<P> {
  case whole
  case pieces([[P]])

  func pieces(of original: [P]) -> [(points: [P], closed: Bool)] {
    switch self {
    case .whole: [(original, true)]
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

/// 샷이 정한 몸 범위의 맨 아래(명세 「자동으로 잡히는 것」).
struct ShotRange {
  /// 화면에서 맨 아래로 맞출 점들(전신은 발바닥 네 점, 나머지는 한 점).
  let bottom: [Vec3]
  /// 프레임 아래 끝에서 얼마나 위에 두는지(프레임 높이 비율).
  let bottomMargin: Double

  init(_ shot: ShotSize, body: PosedBody) {
    func middle(_ a: Bone, _ b: Bone) -> Vec3 { (body.joint(a) + body.joint(b)) / 2 }
    switch shot {
    case .full:
      bottom = body.soles(.left) + body.soles(.right)
      bottomMargin = 0.08
    case .knee:
      bottom = [middle(.leftLowerLeg, .rightLowerLeg)]
      bottomMargin = 0
    case .waist:
      bottom = [middle(.leftUpperLeg, .rightUpperLeg)]
      bottomMargin = 0
    case .bust:
      bottom = [body.chestLine]
      bottomMargin = 0
    case .face:
      bottom = [middle(.leftUpperArm, .rightUpperArm)]
      bottomMargin = 0
    }
  }

  var bottomCenter: Vec3 { bottom.reduce(Vec3(0, 0, 0), +) / Double(bottom.count) }
  var bottomHeight: Double { bottom.map(\.y).min()! }
}

/// 머리 끝을 맞출 위치(프레임 위에서 높이 비율).
let headTopMargin = 0.08
/// 머리 윤곽을 그릴 때와 크기를 맞출 때 같은 점 수를 써야 맞춘 머리 끝과 그린 머리 끝이 같다.
let headOutlineCount = 72

extension SceneCamera {
  /// 장면 설정대로 카메라 높이·숙임·거리·렌즈 시프트·더치를 정한다.
  static func framing(_ body: PosedBody, settings: SceneSettings, size: CGSize) -> SceneCamera {
    let range = ShotRange(settings.shot, body: body)
    let head = body.headCenter
    let radius = body.skeleton.headRadius
    let top = body.headTop
    let topHeight = head.y + radius
    let bottomHeight = range.bottomHeight
    let span = max(topHeight - bottomHeight, 0.1)

    // 로우는 범위 아래쪽에서 조금 위에 둔다 — 바닥에 붙이면 바닥 격자가 한 줄로 눌린다.
    // 하이는 머리 위로 범위의 3분의 1쯤 띄워야 30° 숙였을 때 정수리와 어깨가 함께 보인다.
    let pitchDegrees: Double
    let height: Double
    switch settings.angle {
    case .eye:
      pitchDegrees = 0
      height = topHeight - 0.5
    case .low:
      pitchDegrees = 20
      height = max(bottomHeight + span * 0.15, body.skeleton.lines.heads * 0.1)
    case .high:
      pitchDegrees = -30
      height = topHeight + span * 0.35
    }

    let focal = size.height / 2 / tan(verticalFieldOfView / 2)
    // 몸 중심을 광축 앞에 두고 리드 룸 규칙을 이 점에 적용한다. 얼굴·가슴 위 샷은 담긴 범위의 가운데,
    // 그보다 넓은 샷은 머리 끝과 골반의 가운데다 — 앉아서 앞으로 뻗은 무릎이나 내디딘 발에 끌려 머리가 프레임 옆으로 밀리지 않게.
    let pelvis = (body.joint(.leftUpperLeg) + body.joint(.rightUpperLeg)) / 2
    let lower = [.face, .bust].contains(settings.shot) ? range.bottomCenter : pelvis
    let anchor = (top + lower) / 2
    func camera(distance: Double) -> SceneCamera {
      SceneCamera(
        eye: Vec3(anchor.x, height, anchor.z + distance), pitch: pitchDegrees * .pi / 180,
        focal: focal, principal: .zero, dutch: 0, pivot: .zero)
    }

    // 화면에서 머리 끝과 범위 아래 끝 사이 거리(px). 점이 카메라 뒤로 가거나 화각 밖 멀리 벗어나면 「너무 가까움」으로 본다.
    func measure(_ cam: SceneCamera) -> (top: Double, bottom: Double)? {
      let outline = sphereOutline(
        center: head, radius: radius, eye: cam.eye, count: headOutlineCount)
      let points = outline + range.bottom
      guard !outline.isEmpty else { return nil }
      var topY = Double.infinity
      var bottomY = -Double.infinity
      for (i, p) in points.enumerated() {
        let v = cam.view(p)
        guard v.z > Self.near, v.z > 0.4 * length(v) else { return nil }
        let y = cam.image(view: v).y
        if i < outline.count { topY = min(topY, y) } else { bottomY = max(bottomY, y) }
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
    let distance = findRoot(excess, between: 0, and: farther, tolerance: target * 1e-12)

    var cam = camera(distance: distance)
    let measured = measure(cam) ?? (0, 0)
    let x = leadRoomX(yaw: settings.yaw, width: size.width)
    cam.principal = CGPoint(x: x, y: size.height * headTopMargin - measured.top)
    cam.dutch = settings.dutch * .pi / 180
    // 몸이 놓인 세로선의 가운데를 축으로 기울여야 기울여도 몸이 구도에서 정한 자리에 남는다.
    cam.pivot = CGPoint(x: x, y: size.height / 2)
    return cam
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
