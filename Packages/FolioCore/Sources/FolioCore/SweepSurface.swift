import Foundation
import simd

// 작화 밑그림의 몸 덩어리(달걀 가슴·그릇 골반·팔다리·손가락·발·얼굴)는 모두 축을 따라 단면을 쓸어 만든 면이다.
// 면을 격자로 잡아 두고, 보는 쪽이 정해지면 겉면이 보는 쪽에서 반대쪽으로 넘어가는 곳(윤곽)을 격자에서 찾는다.
// 그래서 같은 몸에서 설정화(정사영)와 장면(원근)의 윤곽이 함께 나오고, 팔다리가 카메라를 향해도 단축이 그대로 보인다.

/// 보는 쪽. 원근(장면 카메라)과 정사영(설정화 칸)을 같은 계산으로 다루려고 점마다 「보는 사람 쪽 방향」만 묻는다.
struct GuideView {
  /// 점에서 보는 사람 쪽으로 가는 단위 방향.
  let toEye: (Vec3) -> Vec3
  /// 보는 사람에게서 먼 정도(클수록 멀다).
  let depth: (Vec3) -> Double
  /// 원근이면 눈 위치, 정사영이면 nil.
  let eye: Vec3?
  /// 정사영의 보는 사람 쪽 방향(원근이면 쓰지 않는다).
  let toward: Vec3

  static func perspective(_ camera: SceneCamera) -> GuideView {
    GuideView(
      toEye: { normalize(camera.eye - $0) }, depth: { camera.depth($0) }, eye: camera.eye,
      toward: -camera.forward)
  }

  static func orthographic(toward direction: Vec3) -> GuideView {
    let u = normalize(direction)
    return GuideView(toEye: { _ in u }, depth: { -dot($0, u) }, eye: nil, toward: u)
  }

  /// 구의 윤곽(보는 쪽에서 접하는 원). 정사영이면 첫 점이 위쪽 끝이다 — 설정화에서 머리 끝이 정확히 찍히도록.
  func sphereOutline(center c: Vec3, radius r: Double, count: Int) -> [Vec3] {
    if let eye { return FolioCore.sphereOutline(center: c, radius: r, eye: eye, count: count) }
    let d = toEye(c)
    var up = Vec3(0, 1, 0) - d * d.y
    if length(up) < 1e-9 { up = Vec3(0, 0, 1) - d * d.z }
    up = normalize(up)
    let side = cross(up, d)
    return (0..<count).map { i in
      let a = 2 * Double.pi * Double(i) / Double(count)
      return c + (up * cos(a) + side * sin(a)) * r
    }
  }

  /// 점이 구 안에 있거나, 점에서 보는 사람 쪽으로 가는 길을 구가 막는지.
  func occluded(_ p: Vec3, by spheres: [DetailSphere]) -> Bool {
    let toward = toEye(p)
    let reach = eye.map { length($0 - p) } ?? .infinity
    for sphere in spheres {
      let m = sphere.center - p
      let r2 = sphere.radius * sphere.radius
      if dot(m, m) < r2 { return true }
      let t = dot(m, toward)
      if t > 0, t < reach, dot(m, m) - t * t < r2 { return true }
    }
    return false
  }
}

/// 단면 하나: 축에 수직인 면에서 e1·e2 방향 반지름과 중심 옮김.
struct Section {
  var a: Double
  var b: Double
  var da: Double = 0
  var db: Double = 0
}

/// 근육 덩어리 하나: 축 위치 t, 퍼짐, 단면에서 향하는 각(0 = e1, π/2 = e2), 뾰족함, 부푸는 몫(음수면 들어간다).
struct Lobe {
  var t: Double
  var width: Double
  var angle: Double
  var sharpness: Double = 2
  var amount: Double
}

/// 회전 + 이동을 스칼라 열두 개로 들고 있는 옮김. 디버그 빌드(기기에서 바로 돌리는 설정)에서는 SIMD 제네릭 연산이
/// 점마다 매우 느려서, 점이 많은 격자는 이것으로 옮긴다 — 카메라를 끄는 동안 몸 전체를 매번 다시 만들기 때문이다.
struct Placement: Sendable {
  var m00, m01, m02, m10, m11, m12, m20, m21, m22: Double
  var tx, ty, tz: Double

  /// p ↦ r·p + translation.
  init(rotation r: Rotation, translation o: Vec3) {
    // simd 행렬은 열 우선이라 r[열][행]이다.
    (m00, m01, m02) = (r[0][0], r[1][0], r[2][0])
    (m10, m11, m12) = (r[0][1], r[1][1], r[2][1])
    (m20, m21, m22) = (r[0][2], r[1][2], r[2][2])
    (tx, ty, tz) = (o.x, o.y, o.z)
  }

  /// 쉬는 자세의 점을 그 뼈에 붙여 함께 움직인다(`PosedBody.attached`와 같다).
  static func bone(_ body: PosedBody, _ bone: Bone) -> Placement {
    let r = body.rotation[bone]
    return Placement(
      rotation: r, translation: body.origin[bone] - r * body.skeleton.restPosition(bone))
  }

  /// 세부 모양의 로컬 좌표를 월드로(`DetailFrame.point`와 같다).
  init(_ frame: DetailFrame) {
    let axes = Rotation(columns: (frame.axes.0, frame.axes.1, frame.axes.2))
    self.init(rotation: frame.rotation * axes, translation: frame.origin)
  }

  func apply(_ x: Double, _ y: Double, _ z: Double) -> (Double, Double, Double) {
    (
      m00 * x + m01 * y + m02 * z + tx, m10 * x + m11 * y + m12 * z + ty,
      m20 * x + m21 * y + m22 * z + tz
    )
  }
}

/// 쓸어 만든 면의 점을 장면에 놓는 방법.
enum SweepPlacement {
  /// 뼈 하나(또는 세부 모양의 틀)에 붙는다.
  case rigid(Placement)
  /// 축 위치 t마다 무게를 달리해 여러 뼈를 섞어 따른다(허리·목 — 몸을 비틀면 함께 꼬인다). 무게의 합은 1이다.
  case blend([Placement], (Double) -> [Double])
  /// 그 밖(발가락 젖힘처럼 점마다 다른 회전).
  case custom((Vec3, Double) -> Vec3)
}

/// 축을 따라 단면을 쓸어 만든 면(만드는 쪽에서만 쓴다). 격자(`SurfaceGrid`)와 겉면 위 선(`DetailCurve`)으로 바꿔 내보낸다.
struct Sweep {
  /// 쉬는 자세 좌표의 축: t → (중심, e1, e2).
  var axis: (Double) -> (c: Vec3, e1: Vec3, e2: Vec3)
  var range: ClosedRange<Double>
  var profile: (Double) -> Section
  var lobes: [Lobe] = []
  /// 단면 모양: 2 = 타원, 클수록 모서리가 둥근 사각형(발바닥처럼 평평한 면).
  var exponent: Double = 2
  /// 쉬는 자세의 점 → 자세 잡은 장면 좌표.
  var placement: SweepPlacement
  /// 쉬는 자세에서 x를 이 값 바깥으로 눌러 둔다(부호가 쪽을 정한다) — 굵은 허벅지끼리 안쪽 선이 가운데를 넘어 꼬이지 않게.
  var minimumX: (sign: Double, value: Double)? = nil

  init(
    axis: @escaping (Double) -> (c: Vec3, e1: Vec3, e2: Vec3), range: ClosedRange<Double>,
    profile: @escaping (Double) -> Section, placement: SweepPlacement
  ) {
    self.axis = axis
    self.range = range
    self.profile = profile
    self.placement = placement
  }

  func place(_ p: Vec3, _ t: Double) -> Vec3 {
    var q = p
    if let limit = minimumX { q.x = limit.sign * max(limit.sign * q.x, limit.value) }
    switch placement {
    case .rigid(let a):
      let r = a.apply(q.x, q.y, q.z)
      return Vec3(r.0, r.1, r.2)
    case .blend(let placements, let weights):
      var sum = Vec3(0, 0, 0)
      for (a, w) in zip(placements, weights(t)) where w != 0 {
        let r = a.apply(q.x, q.y, q.z)
        sum += Vec3(r.0, r.1, r.2) * w
      }
      return sum
    case .custom(let f):
      return f(q, t)
    }
  }

  func restPoint(_ t: Double, _ theta: Double) -> Vec3 {
    let (c, e1, e2) = axis(t)
    let s = profile(t)
    var m = 1.0
    for lobe in lobes {
      let g = exp(-pow((t - lobe.t) / lobe.width, 2))
      let k = max(0, cos(theta - lobe.angle))
      m += lobe.amount * g * pow(k, lobe.sharpness)
    }
    let (cs, sn) = (cos(theta), sin(theta))
    let p = 2 / exponent
    let ce = (cs < 0 ? -1.0 : 1.0) * pow(abs(cs), p)
    let se = (sn < 0 ? -1.0 : 1.0) * pow(abs(sn), p)
    return c + e1 * (s.da + s.a * m * ce) + e2 * (s.db + s.b * m * se)
  }

  func center(_ t: Double) -> Vec3 {
    let (c, e1, e2) = axis(t)
    let s = profile(t)
    return place(c + e1 * s.da + e2 * s.db, t)
  }

  func point(_ t: Double, _ theta: Double) -> Vec3 { place(restPoint(t, theta), t) }

  /// t 줄은 양 끝을 촘촘하게 둔다(코사인 간격) — 닫힌 끝(달걀 위아래, 손끝)에서 윤곽이 모나게 끊기지 않게.
  func grid(around nu: Int, along nv: Int, kind: GuideStroke.Kind? = nil) -> SurfaceGrid {
    let ts = (0..<nv).map { j -> Double in
      let u = (1 - cos(Double.pi * Double(j) / Double(nv - 1))) / 2
      return range.lowerBound + (range.upperBound - range.lowerBound) * u
    }
    // 축·단면은 줄마다, 둘레 방향 값(단면 모양·근육 방향)은 칸마다 한 번만 계산하고, 점마다는 스칼라로만 계산한다 —
    // 장면은 카메라를 끄는 동안 매번 몸 전체를 다시 만든다.
    let p = 2 / exponent
    var ces = [Double](repeating: 0, count: nu)
    var ses = [Double](repeating: 0, count: nu)
    var lobeColumns = [Double](repeating: 0, count: nu * lobes.count)
    for i in 0..<nu {
      let theta = 2 * Double.pi * Double(i) / Double(nu)
      let (cs, sn) = (cos(theta), sin(theta))
      ces[i] = (cs < 0 ? -1.0 : 1.0) * pow(abs(cs), p)
      ses[i] = (sn < 0 ? -1.0 : 1.0) * pow(abs(sn), p)
      for (k, lobe) in lobes.enumerated() {
        lobeColumns[i * lobes.count + k] = pow(max(0, cos(theta - lobe.angle)), lobe.sharpness)
      }
    }
    var xs = [Double](repeating: 0, count: nu * nv)
    var ys = xs
    var zs = xs
    var centers: [Vec3] = []
    let clamp = minimumX
    for (j, t) in ts.enumerated() {
      let (c, e1, e2) = axis(t)
      let s = profile(t)
      let (cx, cy, cz) = (
        c.x + e1.x * s.da + e2.x * s.db, c.y + e1.y * s.da + e2.y * s.db,
        c.z + e1.z * s.da + e2.z * s.db
      )
      let (e1x, e1y, e1z, e2x, e2y, e2z) = (e1.x, e1.y, e1.z, e2.x, e2.y, e2.z)
      let weights = lobes.map { $0.amount * exp(-pow((t - $0.t) / $0.width, 2)) }
      var blend: [(Placement, Double)] = []
      if case .blend(let placements, let w) = placement {
        blend = zip(placements, w(t)).filter { $0.1 != 0 }
      }
      for i in 0..<nu {
        var m = 1.0
        for k in weights.indices { m += weights[k] * lobeColumns[i * lobes.count + k] }
        let (a, b) = (s.a * m * ces[i], s.b * m * ses[i])
        var x = cx + e1x * a + e2x * b
        let y = cy + e1y * a + e2y * b
        let z = cz + e1z * a + e2z * b
        if let clamp { x = clamp.sign * max(clamp.sign * x, clamp.value) }
        let index = j * nu + i
        switch placement {
        case .rigid(let placed):
          (xs[index], ys[index], zs[index]) = placed.apply(x, y, z)
        case .blend:
          var (sx, sy, sz) = (0.0, 0.0, 0.0)
          for (placed, w) in blend {
            let r = placed.apply(x, y, z)
            (sx, sy, sz) = (sx + r.0 * w, sy + r.1 * w, sz + r.2 * w)
          }
          (xs[index], ys[index], zs[index]) = (sx, sy, sz)
        case .custom(let f):
          let r = f(Vec3(x, y, z), t)
          (xs[index], ys[index], zs[index]) = (r.x, r.y, r.z)
        }
      }
      centers.append(place(Vec3(cx, cy, cz), t))
    }
    return SurfaceGrid(nu: nu, xs: xs, ys: ys, zs: zs, centers: centers, kind: kind)
  }

  /// 겉면 위 (t, θ) 점들을 부드럽게 이은 선. 점마다 겉면 바깥 방향을 붙인다.
  func curve(
    _ params: [(t: Double, theta: Double)], samples: Int = 6, closed: Bool = false,
    kind: GuideStroke.Kind? = nil
  ) -> DetailCurve {
    let keys = params.map { Vec3($0.t, $0.theta, 0) }
    let dense = params.count > 2 ? catmullRom(keys, samples: samples) : keys
    return curve(at: dense.map { ($0.x, $0.y) }, closed: closed, kind: kind)
  }

  /// t 자리의 단면 둘레(감싸는 선).
  func ring(
    _ t: Double, count: Int = 48, from a0: Double = 0, to a1: Double = 2 * .pi,
    kind: GuideStroke.Kind? = nil
  ) -> DetailCurve {
    let full = abs(a1 - a0 - 2 * .pi) < 1e-9
    let n = full ? count : count + 1
    let params = (0..<n).map { (t, a0 + (a1 - a0) * Double($0) / Double(count)) }
    return curve(at: params, closed: full, kind: kind)
  }

  /// 한 각도에서 축을 따라 긋는 세로선(가슴 가운데선 같은).
  func meridian(
    _ theta: Double, from t0: Double, to t1: Double, count: Int = 24,
    kind: GuideStroke.Kind? = nil
  ) -> DetailCurve {
    curve(at: (0...count).map { (t0 + (t1 - t0) * Double($0) / Double(count), theta) }, kind: kind)
  }

  private func curve(at params: [(Double, Double)], closed: Bool = false, kind: GuideStroke.Kind?)
    -> DetailCurve
  {
    let dt = (range.upperBound - range.lowerBound) * 1e-3
    var points: [Vec3] = []
    var normals: [Vec3] = []
    for (t, theta) in params {
      let p = point(t, theta)
      let du = point(t, theta + 1e-3) - point(t, theta - 1e-3)
      let dv =
        point(min(t + dt, range.upperBound), theta) - point(max(t - dt, range.lowerBound), theta)
      var n = cross(du, dv)
      if length(n) <= 1e-15 {
        // 닫힌 끝(한 점으로 모인 곳)은 옆 단면 가운데에서 그 점으로 향하는 쪽이 바깥이다.
        n = p - center(max(t - dt, range.lowerBound))
        if length(n) <= 1e-15 { n = p - center(min(t + dt, range.upperBound)) }
      }
      n = length(n) > 1e-15 ? normalize(n) : Vec3(0, 1, 0)
      if dot(n, p - center(t)) < 0 { n = -n }
      points.append(p)
      normals.append(n)
    }
    return DetailCurve(points: points, closed: closed, normals: normals, kind: kind)
  }
}

/// 쓸어 만든 면의 격자: [축 방향 줄][둘레 칸]. 둘레는 한 바퀴 돌아 처음과 이어진다.
/// 점과 겉면 방향을 좌표별 배열로 들고 있다(칸 i, 줄 j → j·nu + i) — 윤곽을 찾을 때 점마다 스칼라로만 계산하려고.
struct SurfaceGrid: Sendable, Equatable {
  let nu: Int
  let nv: Int
  let xs: [Double]
  let ys: [Double]
  let zs: [Double]
  let nxs: [Double]
  let nys: [Double]
  let nzs: [Double]
  /// 줄마다 단면 가운데 — 겉면 바깥 방향을 정하는 데 쓴다.
  let centers: [Vec3]
  /// 이 면의 윤곽을 어떤 선으로 그을지. nil이면 담긴 묶음의 종류를 따른다.
  let kind: GuideStroke.Kind?

  init(points: [[Vec3]], centers: [Vec3], kind: GuideStroke.Kind? = nil) {
    let flat = points.flatMap { $0 }
    self.init(
      nu: points[0].count, xs: flat.map(\.x), ys: flat.map(\.y), zs: flat.map(\.z),
      centers: centers, kind: kind)
  }

  init(nu: Int, xs: [Double], ys: [Double], zs: [Double], centers: [Vec3], kind: GuideStroke.Kind?)
  {
    self.nu = nu
    nv = xs.count / nu
    self.xs = xs
    self.ys = ys
    self.zs = zs
    self.centers = centers
    self.kind = kind
    var (nxs, nys, nzs) = (xs, ys, zs)
    let (cx, cy, cz) = (centers.map(\.x), centers.map(\.y), centers.map(\.z))
    for j in 0..<nv {
      var isPole = true
      for i in 1..<nu
      where abs(xs[j * nu + i] - xs[j * nu]) + abs(ys[j * nu + i] - ys[j * nu])
        + abs(zs[j * nu + i] - zs[j * nu]) > 1e-12
      {
        isPole = false
        break
      }
      // 닫힌 끝(한 점으로 모인 줄)은 옆 줄 가운데에서 그 점으로 향하는 쪽이 바깥이다.
      let neighbor = j == 0 ? min(1, nv - 1) : max(nv - 2, 0)
      for i in 0..<nu {
        let k = j * nu + i
        var (x, y, z): (Double, Double, Double)
        let (ox, oy, oz) =
          isPole
          ? (xs[k] - cx[neighbor], ys[k] - cy[neighbor], zs[k] - cz[neighbor])
          : (xs[k] - cx[j], ys[k] - cy[j], zs[k] - cz[j])
        if isPole {
          (x, y, z) = (ox, oy, oz)
        } else {
          let (a, b) = (j * nu + (i + 1) % nu, j * nu + (i + nu - 1) % nu)
          let (c, d) = (min(j + 1, nv - 1) * nu + i, max(j - 1, 0) * nu + i)
          let (ux, uy, uz) = (xs[a] - xs[b], ys[a] - ys[b], zs[a] - zs[b])
          let (vx, vy, vz) = (xs[c] - xs[d], ys[c] - ys[d], zs[c] - zs[d])
          (x, y, z) = (uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx)
          if x * x + y * y + z * z < 1e-30 { (x, y, z) = (ox, oy, oz) }
          if x * ox + y * oy + z * oz < 0 { (x, y, z) = (-x, -y, -z) }
        }
        let length = max((x * x + y * y + z * z).squareRoot(), 1e-300)
        (nxs[k], nys[k], nzs[k]) = (x / length, y / length, z / length)
      }
    }
    self.nxs = nxs
    self.nys = nys
    self.nzs = nzs
  }

  /// [줄][칸] 점.
  var points: [[Vec3]] {
    (0..<nv).map { j in (0..<nu).map { i in point(j * nu + i) } }
  }

  var normals: [[Vec3]] {
    (0..<nv).map { j in
      (0..<nu).map { i in Vec3(nxs[j * nu + i], nys[j * nu + i], nzs[j * nu + i]) }
    }
  }

  func point(_ k: Int) -> Vec3 { Vec3(xs[k], ys[k], zs[k]) }

  var allPoints: [Vec3] { xs.indices.map(point) }

  /// 윤곽: 겉면이 보는 사람 쪽에서 반대쪽으로 넘어가는 곳을 격자에서 찾는다(마칭 스퀘어). 축 양 끝에서 끊긴 선은 열린 선이다.
  func contours(_ view: GuideView) -> [(points: [Vec3], closed: Bool)] {
    guard nv >= 2, nu >= 3 else { return [] }
    // 보는 쪽으로 향한 정도. 부호만 중요해서 원근이면 눈까지의 방향을 정규화하지 않는다.
    var g = [Double](repeating: 0, count: nu * nv)
    if let eye = view.eye {
      let (ex, ey, ez) = (eye.x, eye.y, eye.z)
      for k in g.indices {
        g[k] = nxs[k] * (ex - xs[k]) + nys[k] * (ey - ys[k]) + nzs[k] * (ez - zs[k])
      }
    } else {
      let (dx, dy, dz) = (view.toward.x, view.toward.y, view.toward.z)
      for k in g.indices { g[k] = nxs[k] * dx + nys[k] * dy + nzs[k] * dz }
    }
    // 가장자리 번호: 가로(줄 j의 칸 i ~ i+1) = j·nu + i, 세로(줄 j ~ j+1의 칸 i) = nv·nu + j·nu + i.
    // 가장자리마다 걸친 선분은 많아야 둘이라 배열 두 칸으로 잇는다(사전보다 훨씬 가볍다 — 카메라를 끄는 동안 매번 다시 찾는다).
    let vertical = nv * nu
    func crossing(_ edge: Int) -> Vec3 {
      let (j0, i0, j1, i1): (Int, Int, Int, Int)
      if edge >= vertical {
        let e = edge - vertical
        (j0, i0) = (e / nu, e % nu)
        (j1, i1) = (j0 + 1, i0)
      } else {
        (j0, i0) = (edge / nu, edge % nu)
        (j1, i1) = (j0, (i0 + 1) % nu)
      }
      let (a, b) = (j0 * nu + i0, j1 * nu + i1)
      let s = min(max(g[a] / (g[a] - g[b]), 0), 1)
      return Vec3(
        xs[a] + (xs[b] - xs[a]) * s, ys[a] + (ys[b] - ys[a]) * s, zs[a] + (zs[b] - zs[a]) * s)
    }
    var segments: [(Int, Int)] = []
    // 칸 하나: 꼭짓점 a(j,i)·b(j,i+1)·c(j+1,i+1)·d(j+1,i), 가장자리 0 = a–b, 1 = b–c, 2 = c–d, 3 = d–a.
    // 칸마다 배열을 만들지 않고 부호 비트로만 판정한다 — 디버그 빌드에서는 칸마다 배열을 만들거나 배열 칸을 여러 번
    // 읽는 것만으로도 느려서, 부호를 한 번에 뽑아 두고 줄마다 걸치는 칸이 있는지부터 본다.
    let signs = g.map { $0 > 0 }
    signs.withUnsafeBufferPointer { sign in
      for j in 0..<(nv - 1) {
        let (row, next) = (j * nu, (j + 1) * nu)
        var mixed = false
        let first = sign[row]
        for i in 0..<nu where sign[row + i] != first || sign[next + i] != first {
          mixed = true
          break
        }
        guard mixed else { continue }
        for i in 0..<nu {
          let i1 = (i + 1) % nu
          let (pa, pb, pc, pd) = (sign[row + i], sign[row + i1], sign[next + i1], sign[next + i])
          let mask = (pa ? 1 : 0) | (pb ? 2 : 0) | (pc ? 4 : 0) | (pd ? 8 : 0)
          if mask == 0 || mask == 15 { continue }
          let edge0 = row + i
          let edge1 = vertical + row + i1
          let edge2 = next + i
          let edge3 = vertical + row + i
          switch mask {
          case 1, 14: segments.append((edge3, edge0))
          case 2, 13: segments.append((edge0, edge1))
          case 3, 12: segments.append((edge3, edge1))
          case 4, 11: segments.append((edge1, edge2))
          case 6, 9: segments.append((edge0, edge2))
          case 7, 8: segments.append((edge2, edge3))
          default:
            // 안장(마주 보는 꼭짓점끼리 부호가 같은 칸, 5·10): 가운데 값으로 어느 쪽을 이을지 정한다.
            let middle = (g[row + i] + g[row + i1] + g[next + i1] + g[next + i]) / 4
            if (middle > 0) == pa {
              segments += [(edge0, edge1), (edge2, edge3)]
            } else {
              segments += [(edge3, edge0), (edge1, edge2)]
            }
          }
        }
      }
    }
    var slots = [Int](repeating: -1, count: 2 * nv * nu * 2)
    var count = [Int](repeating: 0, count: 2 * nv * nu)
    for (n, s) in segments.enumerated() {
      for edge in [s.0, s.1] where count[edge] < 2 {
        slots[2 * edge + count[edge]] = n
        count[edge] += 1
      }
    }
    var used = [Bool](repeating: false, count: segments.count)
    func walk(from start: Int, entering edge: Int) -> (edges: [Int], closed: Bool) {
      var edges = [edge]
      var current = start
      var here = edge
      while true {
        used[current] = true
        let s = segments[current]
        let next = s.0 == here ? s.1 : s.0
        edges.append(next)
        var following = -1
        for k in 0..<count[next] where !used[slots[2 * next + k]] {
          following = slots[2 * next + k]
          break
        }
        guard following >= 0 else {
          let closed = next == edges[0]
          return (closed ? Array(edges.dropLast()) : edges, closed)
        }
        here = next
        current = following
      }
    }
    var result: [(points: [Vec3], closed: Bool)] = []
    // 끝이 있는 선(격자 가장자리에서 시작)부터 걷는다. 번호 순서로 돌아 늘 같은 순서로 나온다.
    for edge in count.indices where count[edge] == 1 && !used[slots[2 * edge]] {
      let line = walk(from: slots[2 * edge], entering: edge)
      result.append((line.edges.map(crossing), false))
    }
    for n in segments.indices where !used[n] {
      let line = walk(from: n, entering: segments[n].0)
      result.append((line.edges.map(crossing), line.closed))
    }
    return result.filter { $0.points.count >= 2 }
  }
}

/// 키 값 사이를 부드럽게(에르미트, 이웃 기울기) 잇는다. 값은 여러 갈래를 함께 잇는다.
func smoothKeys(_ keys: [(t: Double, v: [Double])]) -> (Double) -> [Double] {
  { t in
    let n = keys.count
    if t <= keys[0].t { return keys[0].v }
    if t >= keys[n - 1].t { return keys[n - 1].v }
    var k = 0
    while k < n - 2 && t > keys[k + 1].t { k += 1 }
    let h = keys[k + 1].t - keys[k].t
    let s = (t - keys[k].t) / h
    func slope(_ i: Int, _ c: Int) -> Double {
      let (a, b) = (max(i - 1, 0), min(i + 1, n - 1))
      return (keys[b].v[c] - keys[a].v[c]) / (keys[b].t - keys[a].t)
    }
    let s2 = s * s
    let s3 = s2 * s
    let (h00, h10, h01, h11) = (2 * s3 - 3 * s2 + 1, s3 - 2 * s2 + s, -2 * s3 + 3 * s2, s3 - s2)
    return keys[0].v.indices.map { c in
      h00 * keys[k].v[c] + h10 * h * slope(k, c) + h01 * keys[k + 1].v[c] + h11 * h
        * slope(k + 1, c)
    }
  }
}

/// (t, e1 반지름, e2 반지름) 키를 부드럽게 이은 단면.
func keyedSections(_ keys: [(t: Double, a: Double, b: Double)], scale: Double) -> (Double) ->
  Section
{
  let f = smoothKeys(keys.map { (t: $0.t, v: [$0.a, $0.b]) })
  return { t in
    let v = f(t)
    return Section(a: v[0] * scale, b: v[1] * scale)
  }
}

/// 시작 끝을 둥글게 막는다(어깨 덩어리처럼): 처음 `length`만큼 반지름이 원호로 0까지 줄어든다.
func capped(_ f: @escaping (Double) -> Section, start: Double, length: Double) -> (Double) ->
  Section
{
  { t in
    var section = f(t)
    let d = t - start
    if d < length {
      let q = 1 - d / length
      let k = max(0, 1 - q * q).squareRoot()
      section.a *= k
      section.b *= k
    }
    return section
  }
}

func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
  let t = min(max((x - a) / (b - a), 0), 1)
  return t * t * (3 - 2 * t)
}
