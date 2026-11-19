import CoreGraphics
import Foundation
import simd

// MARK: - 투영

/// 시점 → 캔버스 px. 광축은 캔버스 가운데에 맺히고, 기울기는 그 점을 축으로 시계 방향으로 돈다.
/// 실시간 보기(GPU)와 고정 가이드(CPU)가 이 하나로 투영해야 「이 구도로 그리기」가 본 그대로 굳는다.
struct WorldProjection {
  let eye: P3
  let right: P3
  let up: P3
  let forward: P3
  /// 초점 거리(캔버스 px).
  let focal: Double
  let center: CGPoint
  let cosRoll: Double
  let sinRoll: Double

  /// 이보다 가까운 것(카메라 뒤 포함)은 잘라 낸다, 미터.
  static let near = 0.05

  init(_ viewpoint: WorldViewpoint, size: CGSize) {
    let basis = viewpoint.basis
    eye = viewpoint.eye.vector
    right = basis.right
    up = basis.up
    forward = basis.forward
    focal = viewpoint.focalLength(canvasHeight: size.height)
    center = CGPoint(x: size.width / 2, y: size.height / 2)
    let r = viewpoint.roll * .pi / 180
    cosRoll = cos(r)
    sinRoll = sin(r)
  }

  /// 카메라 좌표: x 오른쪽, y 위, z 앞(깊이).
  func view(_ p: P3) -> P3 {
    let v = p - eye
    return P3(dot(v, right), dot(v, up), dot(v, forward))
  }

  /// 카메라 좌표 → 캔버스 px(z > 0).
  func image(view v: P3) -> CGPoint {
    place(u: v.x / v.z, w: -v.y / v.z)
  }

  /// 광축 기준 기울기 값(u 오른쪽, w 아래) → 캔버스 px.
  func place(u: Double, w: Double) -> CGPoint {
    CGPoint(
      x: center.x + focal * (u * cosRoll - w * sinRoll),
      y: center.y + focal * (u * sinRoll + w * cosRoll))
  }

  /// 캔버스 px를 지나는 광선의 방향(세계).
  func ray(through p: CGPoint) -> P3 {
    let (dx, dy) = ((p.x - center.x) / focal, (p.y - center.y) / focal)
    // place의 역: 기울기를 되돌린다.
    let u = dx * cosRoll + dy * sinRoll
    let w = -dx * sinRoll + dy * cosRoll
    return normalize(right * u - up * w + forward)
  }

  /// 방향 d로 끝없이 간 점이 맺히는 자리(소실점). 카메라 앞쪽이 아니면 nil.
  func vanishingPoint(_ d: P3) -> CGPoint? {
    let v = P3(dot(d, right), dot(d, up), dot(d, forward))
    guard v.z > 1e-9 else { return nil }
    return image(view: v)
  }

  /// 지평선(눈높이): 수평 방향의 소실점들이 놓이는 직선을 두 점으로.
  var horizon: (CGPoint, CGPoint) {
    // 수평 방향은 카메라 좌표에서 y/z = −tan(pitch)라, 기울이기 전 화면에서 광축보다 tan(pitch)만큼 아래다.
    let pitch = asin(max(-1, min(1, forward.y)))
    let w = tan(pitch)
    return (place(u: -1e4, w: w), place(u: 1e4, w: w))
  }
}

extension WorldViewpoint {
  /// 오른쪽·위·앞 단위 벡터(세계).
  public var basis: (right: SIMD3<Double>, up: SIMD3<Double>, forward: SIMD3<Double>) {
    let turn = yRotation(yaw * .pi / 180)
    let p = pitch * .pi / 180
    return (turn * P3(1, 0, 0), turn * P3(0, cos(p), sin(p)), turn * P3(0, sin(p), -cos(p)))
  }

  /// 캔버스 높이에 맞춘 초점 거리(px).
  public func focalLength(canvasHeight: Double) -> Double {
    canvasHeight / 2 / tan(verticalFieldOfView * .pi / 360)
  }

  /// 세계 → Metal 클립 좌표. 캔버스(`canvasSize`)를 드로어블 안 `frame` 사각형에 맞춰 놓고, 깊이는 거꾸로 둔다
  /// (`near`가 1, 무한히 먼 곳이 0) — 먼 산까지 한 깊이 버퍼에 담으려고. 깊이 비교는 「더 큼」을 쓴다.
  public func clipMatrix(
    canvasSize: CGSize, frame: CGRect, drawableSize: CGSize, near: Double = 0.05
  ) -> simd_float4x4 {
    let (r, u, f) = basis
    let e = eye.vector
    let k = frame.width / canvasSize.width
    let focal = focalLength(canvasHeight: canvasSize.height)
    let roll = self.roll * .pi / 180
    let (c, s) = (cos(roll), sin(roll))
    let (dw, dh) = (drawableSize.width, drawableSize.height)
    let cx = frame.minX + k * canvasSize.width / 2
    let cy = frame.minY + k * canvasSize.height / 2
    let ax = 2 * k * focal / dw
    let ay = 2 * k * focal / dh
    // 카메라 좌표 v = (r·(p−e), u·(p−e), f·(p−e))에 대한 클립 좌표의 행.
    let rows: [SIMD4<Double>] = [
      SIMD4(ax * c, ax * s, 2 * cx / dw - 1, 0),
      SIMD4(-ay * s, ay * c, 1 - 2 * cy / dh, 0),
      SIMD4(0, 0, 0, near),
      SIMD4(0, 0, 1, 0),
    ]
    let view = [
      SIMD4(r.x, r.y, r.z, -dot(r, e)), SIMD4(u.x, u.y, u.z, -dot(u, e)),
      SIMD4(f.x, f.y, f.z, -dot(f, e)), SIMD4(0, 0, 0, 1),
    ]
    var m = [SIMD4<Float>](repeating: .zero, count: 4)
    for i in 0..<4 {
      var row = SIMD4<Double>.zero
      for j in 0..<4 { row += rows[i][j] * view[j] }
      m[i] = SIMD4<Float>(row)
    }
    return simd_float4x4(rows: m)
  }
}

// MARK: - 걷기·돌기

/// 카메라 손동작을 카메라 값으로 바꾼다(명세 「카메라」). 같은 세계·캔버스면 몇 번이고 만들어 써도 같다.
///
/// 끄는 양은 프레임 높이에 대한 비율이다(오른쪽·아래가 +). 화면 확대 배율이나 기기 크기와 상관없이 같은 손놀림이
/// 프레임에 견주어 같은 만큼 움직이게 — 고개 돌리기와 두 손가락 옮기기는 이 비율 그대로 장면이 손가락을 따라간다.
public struct WorldControl: Sendable {
  /// 눈 둘레에 남기는 틈, 미터. 벽에 이만큼 다가가면 멈춘다.
  public static let radius = 0.25
  /// 이보다 낮은 턱(계단 한 단)은 걸어 오른다, 미터.
  public static let maxStep = 0.45
  /// 눈높이의 아래 끝(명세: 0.2 m).
  public static let minimumEyeHeight = 0.2
  /// 몸으로 막히는 길이(눈에서 아래로) — 눈을 높이 띄우면 그 아래 지붕 위로 날아 지나가게 이 길이만 막는다.
  static let bodyLength = 1.4
  /// 조이스틱을 끝까지 밀 때의 빠르기(m/s). 눈이 높으면 그만큼 빨라진다.
  public static let walkSpeed = 4.0
  /// 돌기: 프레임 높이만큼 끌면 도는 각도(4단계와 같다).
  public static let degreesPerFrame = 120.0
  /// 기울기를 0으로 붙이는 범위, 도 — 장면 카메라와 같은 규칙(명세: 두 손가락으로 돌릴 때 ±5° 안은 0°).
  public static let rollSnap = CameraControl.rollSnap
  /// 돌기에서 바라보는 점까지 거리의 범위, 미터.
  public static let orbitDistance: ClosedRange<Double> = 0.4...3000

  public let world: World

  public init(world: World) {
    self.world = world
  }

  var geometry: WorldGeometry { world.geometry }

  /// 발밑 땅에서 눈까지, 미터.
  public func eyeHeight(_ camera: WorldCameraState) -> Double {
    let p = camera.position.vector
    return p.y - geometry.ground(x: p.x, z: p.z, below: p.y - Self.minimumEyeHeight + 1e-6)
  }

  /// 조이스틱으로 걷는다. `stick`은 단위 원 안의 값(dx 오른쪽, dy 앞 — 위로 밀면 +), `duration`은 초.
  /// 낮은 턱과 비탈은 따라 오르내리고, 벽·덩어리에는 막혀 미끄러진다. 높은 턱 너머로는 눈높이 그대로 떠서 지나간다.
  public func walk(_ camera: WorldCameraState, stick: CGVector, duration: Double)
    -> WorldCameraState
  {
    var s = SIMD2(Double(stick.dx), Double(stick.dy))
    let m = length(s)
    guard m > 1e-3, duration > 0, duration.isFinite else { return camera }
    if m > 1 { s /= m }
    let power = min(m, 1)
    let speed = max(Self.walkSpeed, eyeHeight(camera) * 1.2) * power * power
    let yaw = camera.yaw * .pi / 180
    let forward = P3(-sin(yaw), 0, -cos(yaw))
    let right = P3(cos(yaw), 0, -sin(yaw))
    let direction = right * s.x + forward * s.y
    let distance = speed * min(duration, 0.1)
    // 한 번에 틈의 절반보다 많이 가면 얇은 벽을 뚫을 수 있어서 잘게 나눈다.
    let steps = max(1, Int((distance / (Self.radius * 0.5)).rounded(.up)))
    var p = camera.position.vector
    let unit = length(direction) > 0 ? normalize(direction) : direction
    for _ in 0..<steps { p = step(from: p, by: unit * (distance / Double(steps))) }
    var c = camera
    c.position = WorldPoint(p)
    return c
  }

  private func step(from p: P3, by delta: P3) -> P3 {
    let floorY = p.y - Self.minimumEyeHeight + 1e-6
    let g0 = geometry.ground(x: p.x, z: p.z, below: floorY)
    var q = world.bounds.clamp(p + delta)
    let g1 = geometry.ground(x: q.x, z: q.z, below: floorY)
    let rise = g1 - g0
    q.y = abs(rise) <= Self.maxStep ? p.y + rise : p.y
    if let moved = resolve(q, ground: g1) { return moved }
    // 막히면 축 하나씩만 가 본다 — 벽을 비스듬히 밀 때 그 벽을 따라 미끄러지게.
    for axis in [P3(delta.x, 0, 0), P3(0, 0, delta.z)] where length(axis) > 1e-9 {
      var r = world.bounds.clamp(p + axis)
      let g = geometry.ground(x: r.x, z: r.z, below: floorY)
      r.y = abs(g - g0) <= Self.maxStep ? p.y + (g - g0) : p.y
      if let moved = resolve(r, ground: g) { return moved }
    }
    return p
  }

  /// 몸(눈에서 아래로 곧게 선 선분)이 덩어리에서 틈만큼 떨어지게 밀어낸다. 밀어낼 수 없으면 nil.
  private func resolve(_ start: P3, ground: Double) -> P3? {
    var q = start
    for _ in 0..<4 {
      let bottom = P3(q.x, max(ground + Self.maxStep, q.y - Self.bodyLength), q.z)
      let base = bottom.y > q.y ? P3(q.x, q.y, q.z) : bottom
      guard let hit = geometry.deepestHit(bottom: base, top: q, radius: Self.radius) else {
        return q
      }
      let horizontal = P3(hit.normal.x, 0, hit.normal.z)
      let h = length(horizontal)
      guard h > 0.3 else { return nil }
      q += horizontal / h * ((Self.radius - hit.separation) / h + 1e-4)
    }
    let bottom = P3(q.x, max(ground + Self.maxStep, q.y - Self.bodyLength), q.z)
    let base = bottom.y > q.y ? q : bottom
    return geometry.deepestHit(bottom: base, top: q, radius: Self.radius) == nil ? q : nil
  }

  /// 끌어서 고개를 돌린다. 장면이 손가락을 따라간다 — 오른쪽으로 끌면 왼쪽을, 아래로 끌면 위를 보게 된다.
  public func look(_ camera: WorldCameraState, by drag: CGVector) -> WorldCameraState {
    var c = camera
    let fov = camera.lens.verticalFieldOfView
    c.yaw = normalizedDegrees(camera.yaw + Double(drag.dx) * fov)
    c.pitch = clampValue(camera.pitch + Double(drag.dy) * fov, WorldCameraState.pitchRange)
    return c
  }

  /// 두 손가락 위아래 끌기로 눈높이를 바꾼다. 위로 끌면(dy < 0) 올라가고, 프레임 높이만큼 끌면 네 배가 된다.
  /// 0.2 m부터 세계 높이까지이고, 천장·덩어리에 닿으면 그 앞에서 멈춘다.
  public func raise(_ camera: WorldCameraState, by drag: Double) -> WorldCameraState {
    guard drag.isFinite else { return camera }
    let p = camera.position.vector
    let ground = geometry.ground(x: p.x, z: p.z, below: p.y - Self.minimumEyeHeight + 1e-6)
    let height = max(p.y - ground, Self.minimumEyeHeight)
    let top = max(world.ceiling - ground, Self.minimumEyeHeight)
    let wanted = clampValue(height * pow(4, -drag), Self.minimumEyeHeight...top)
    var c = camera
    let target = ground + wanted
    if geometry.isFree(P3(p.x, target, p.z), radius: Self.radius) {
      c.position.y = target
      return c
    }
    // 닿기 전 마지막 자리를 반씩 좁혀 찾는다.
    var (good, bad) = (p.y, target)
    if !geometry.isFree(p, radius: Self.radius) { return camera }
    for _ in 0..<24 {
      let mid = (good + bad) / 2
      if geometry.isFree(P3(p.x, mid, p.z), radius: Self.radius) { good = mid } else { bad = mid }
    }
    c.position.y = good
    return c
  }

  /// 렌즈만 바꾼다. 걷는 카메라는 제자리에서 화각만 바뀌어야 원근이 렌즈 차이로 읽힌다.
  public func changeLens(_ camera: WorldCameraState, to lens: Lens) -> WorldCameraState {
    var c = camera
    c.lens = lens
    return c
  }

  /// 돌기의 중심: 화면 가운데에 보이는 덩어리·땅의 점. 아무것도 없으면 앞으로 조금 떨어진 허공.
  public func pivot(for camera: WorldCameraState) -> WorldPoint {
    let e = camera.position.vector
    let f = camera.viewpoint.basis.forward
    let fallback = min(30, world.fadeDistance * 0.1)
    let t = geometry.raycast(from: e, along: f, limit: world.fadeDistance) ?? fallback
    return WorldPoint(e + f * max(t, Self.orbitDistance.lowerBound))
  }

  /// 한 손가락 끌기로 바라보는 점 둘레를 돈다(4단계와 같다): 오른쪽으로 끌면 세계가 오른쪽으로 돌고,
  /// 아래로 끌면 위에서 내려다본다.
  func orbit(_ camera: WorldCameraState, pivot: P3, by drag: CGVector) -> WorldCameraState {
    var c = camera
    c.yaw = normalizedDegrees(camera.yaw - Double(drag.dx) * Self.degreesPerFrame)
    c.pitch = clampValue(
      camera.pitch - Double(drag.dy) * Self.degreesPerFrame, WorldCameraState.pitchRange)
    let distance = length(camera.position.vector - pivot)
    return place(c, pivot: pivot, distance: distance, fallback: camera)
  }

  /// 바라보는 점에서 뒤로 distance만큼 물러난 자리에 눈을 둔다. 그 사이에 덩어리가 있으면 그 앞까지만 물러난다.
  func place(_ camera: WorldCameraState, pivot: P3, distance: Double, fallback: WorldCameraState)
    -> WorldCameraState
  {
    let f = camera.viewpoint.basis.forward
    let start = pivot - f * min(0.5, distance * 0.5)
    let wanted = pivot - f * distance
    var c = camera
    func usable(_ p: P3) -> Bool {
      geometry.isFree(p, radius: Self.radius)
        && p.y >= geometry.ground(x: p.x, z: p.z, below: p.y) + Self.minimumEyeHeight - 1e-9
    }
    guard usable(start) else {
      if usable(wanted) {
        c.position = WorldPoint(wanted)
        return c
      }
      return fallback
    }
    let span = distance - min(0.5, distance * 0.5)
    let count = max(1, min(400, Int(span / 0.2)))
    var last = start
    for i in 1...count {
      let p = start - f * (span * Double(i) / Double(count))
      if !usable(p) { break }
      last = p
    }
    c.position = WorldPoint(world.bounds.clamp(last))
    return c
  }

  /// 두 손가락 끌기: 카메라를 옆·위아래로 옮겨 바라보는 점이 손가락을 따라가게 한다. 옮긴 양(세계)도 돌려준다.
  func pan(_ camera: WorldCameraState, pivot: P3, by drag: CGVector) -> (WorldCameraState, P3) {
    let basis = camera.viewpoint.basis
    let distance = max(length(camera.position.vector - pivot), 0.5)
    let perFrame = 2 * distance * tan(camera.lens.verticalFieldOfView * .pi / 360)
    let delta = (-basis.right * Double(drag.dx) + basis.up * Double(drag.dy)) * perFrame
    let moved = world.bounds.clamp(camera.position.vector + delta)
    guard geometry.isFree(moved, radius: Self.radius),
      moved.y >= geometry.ground(x: moved.x, z: moved.z, below: moved.y) + Self.minimumEyeHeight
    else { return (camera, .zero) }
    var c = camera
    c.position = WorldPoint(moved)
    return (c, moved - camera.position.vector)
  }

  func roll(_ camera: WorldCameraState, by degrees: Double) -> WorldCameraState {
    guard degrees.isFinite else { return camera }
    var c = camera
    let r = clampValue(camera.roll + degrees, WorldCameraState.rollRange)
    c.roll = abs(r) < Self.rollSnap ? 0 : r
    return c
  }
}

/// 걷기 상태의 손동작 하나(손가락을 대고 뗄 때까지): 끌어서 고개 돌리기와 두 손가락 눈높이. 끝값에서 멈추는 범위가
/// 쌓인 양에서 정해져야 손을 되돌렸을 때 같은 자리로 돌아오므로, 시작 카메라와 쌓인 양을 지닌다.
public struct WorldLookGesture: Sendable {
  public let control: WorldControl
  public private(set) var start: WorldCameraState
  private var look = CGVector.zero
  private var lift = 0.0

  public init(control: WorldControl, start: WorldCameraState) {
    self.control = control
    self.start = start
  }

  public mutating func add(look drag: CGVector = .zero, lift: Double = 0) {
    look.dx += drag.dx
    look.dy += drag.dy
    self.lift += lift
  }

  public var camera: WorldCameraState {
    control.look(control.raise(start, by: lift), by: look)
  }

  /// 걷거나 손가락 수가 바뀌면 지금 카메라를 새 시작으로 삼는다.
  public mutating func rebase(_ camera: WorldCameraState? = nil) {
    start = camera ?? self.camera
    look = .zero
    lift = 0
  }
}

/// 돌기 상태의 손동작 하나(명세: 4단계 손동작과 같다). 한 손가락 끌기 = 돌기, 벌리기 = 가까이·멀리,
/// 두 손가락 끌기 = 옮기기, 두 손가락 돌리기 = 기울기. 바라보는 점은 손동작을 시작할 때 화면 가운데에서 정한다.
public struct WorldOrbitGesture: Sendable {
  public let control: WorldControl
  public private(set) var start: WorldCameraState
  public private(set) var pivot: WorldPoint
  private var orbit = CGVector.zero
  private var scale = 1.0
  private var pan = CGVector.zero
  private var rotation = 0.0

  public init(control: WorldControl, start: WorldCameraState) {
    self.control = control
    self.start = start
    pivot = control.pivot(for: start)
  }

  public mutating func add(
    orbit drag: CGVector = .zero, scale: Double = 1, pan: CGVector = .zero, rotation: Double = 0
  ) {
    orbit.dx += drag.dx
    orbit.dy += drag.dy
    if scale.isFinite, scale > 0 { self.scale *= scale }
    self.pan.dx += pan.dx
    self.pan.dy += pan.dy
    if rotation.isFinite { self.rotation += rotation }
  }

  private var result: (camera: WorldCameraState, pivot: P3) {
    let p = pivot.vector
    let turned = control.orbit(start, pivot: p, by: orbit)
    let distance = clampValue(
      length(turned.position.vector - p) / scale, WorldControl.orbitDistance)
    let near =
      scale == 1 ? turned : control.place(turned, pivot: p, distance: distance, fallback: turned)
    let (moved, delta) = control.pan(near, pivot: p, by: pan)
    return (control.roll(moved, by: rotation), p + delta)
  }

  public var camera: WorldCameraState { result.camera }

  public mutating func rebase() {
    let r = result
    start = r.camera
    pivot = WorldPoint(r.pivot)
    orbit = .zero
    scale = 1
    pan = .zero
    rotation = 0
  }
}

// MARK: - 옮겨 가기

/// 추천 구도로 부드럽게 옮겨 간다. 멀리 갈 때는 위로 살짝 떠서 덩어리를 넘는다(천장이 낮은 세계에서는 뜨지 않는다).
public struct WorldCameraTransition: Sendable {
  public let from: WorldCameraState
  public let to: WorldCameraState
  /// 초.
  public let duration: Double
  let lift: Double

  public init(from: WorldCameraState, to: WorldCameraState, ceiling: Double) {
    self.from = from
    self.to = to
    let distance = length(to.position.vector - from.position.vector)
    let turn = abs(shortestTurn(from.yaw, to.yaw)) + abs(to.pitch - from.pitch)
    duration = clampValue(0.55 + 0.35 * log2(1 + distance / 4) + turn / 300, 0.55...2.2)
    let room = max(0, ceiling - max(from.position.y, to.position.y) - 1)
    lift = distance > 12 ? min(distance * 0.25, 40, room) : 0
  }

  /// 0 ≤ t ≤ duration. 처음과 끝에서 천천히.
  public func viewpoint(at time: Double) -> WorldViewpoint {
    let x = clampValue(duration > 0 ? time / duration : 1, 0...1)
    // 끝에서는 계산을 거치지 않고 그 구도 그대로 — 옮겨 간 뒤 저장되는 카메라와 비트까지 같게.
    if x <= 0 { return from.viewpoint }
    if x >= 1 { return to.viewpoint }
    let e = x * x * x * (x * (x * 6 - 15) + 10)
    let a = from.position.vector
    let b = to.position.vector
    var p = a + (b - a) * e
    p.y += lift * sin(.pi * e)
    // 화각은 tan 쪽에서 이어야 크기 변화가 고르게 보인다.
    let t0 = tan(from.lens.verticalFieldOfView * .pi / 360)
    let t1 = tan(to.lens.verticalFieldOfView * .pi / 360)
    let fov = atan(t0 + (t1 - t0) * e) * 360 / .pi
    return WorldViewpoint(
      eye: WorldPoint(p), yaw: normalizedDegrees(from.yaw + shortestTurn(from.yaw, to.yaw) * e),
      pitch: from.pitch + (to.pitch - from.pitch) * e, roll: from.roll + (to.roll - from.roll) * e,
      verticalFieldOfView: fov)
  }

  public func isFinished(at time: Double) -> Bool { time >= duration }
}

/// a에서 b로 가는 가장 짧은 회전(도, −180 < 값 ≤ 180).
func shortestTurn(_ a: Double, _ b: Double) -> Double {
  var d = (b - a).truncatingRemainder(dividingBy: 360)
  if d > 180 { d -= 360 }
  if d <= -180 { d += 360 }
  return d
}

func clampValue(_ value: Double, _ range: ClosedRange<Double>) -> Double {
  min(max(value, range.lowerBound), range.upperBound)
}
