import Foundation
import simd

typealias P3 = SIMD3<Double>
typealias P2 = SIMD2<Double>

/// 면으로 싼 덩어리 하나(덩어리 자신의 좌표). 면은 밖에서 봐서 반시계로 도는 단순 다각형이다.
struct Polyhedron {
  var vertices: [P3]
  var faces: [[Int]]

  /// 두께 방향(z)으로 밀어 낸 기둥. 단면(x, y)은 어느 쪽으로 돌아도 되고, 가운데가 z = 0이다.
  static func prism(_ profile: [P2], depth: Double) -> Polyhedron {
    var p = deduplicated(profile)
    if signedArea(p) < 0 { p.reverse() }
    let n = p.count
    var vertices: [P3] = []
    for q in p { vertices.append(P3(q.x, q.y, depth / 2)) }
    for q in p { vertices.append(P3(q.x, q.y, -depth / 2)) }
    var faces: [[Int]] = [Array(0..<n), Array((n..<(2 * n)).reversed())]
    for i in 0..<n {
      let j = (i + 1) % n
      faces.append([i, n + i, n + j, j])
    }
    return Polyhedron(vertices: vertices, faces: faces)
  }

  /// 밑면(y = 0)과 윗면(y = height)을 잇는 볼록한 덩어리. 점은 위에서 본 (x, z)이고 두 면이 같은 차례로 돈다.
  /// 윗면 점이 하나면 뿔이 된다.
  static func frustum(bottom: [P2], top: [P2], height: Double) -> Polyhedron {
    let n = bottom.count
    var vertices = bottom.map { P3($0.x, 0, $0.y) }
    var faces: [[Int]] = [Array(0..<n)]
    if top.count == 1 {
      vertices.append(P3(top[0].x, height, top[0].y))
      for i in 0..<n { faces.append([i, (i + 1) % n, n]) }
    } else {
      vertices += top.map { P3($0.x, height, $0.y) }
      faces.append(Array(n..<(2 * n)))
      for i in 0..<n {
        let j = (i + 1) % n
        faces.append([i, j, n + j, n + i])
      }
    }
    var shape = Polyhedron(vertices: vertices, faces: faces)
    shape.orientOutward()
    return shape
  }

  static func box(_ minimum: P3, _ maximum: P3) -> Polyhedron {
    let (a, b) = (minimum, maximum)
    let corners = [
      P2(a.x, a.z), P2(b.x, a.z), P2(b.x, b.z), P2(a.x, b.z),
    ]
    var shape = frustum(bottom: corners, top: corners, height: b.y - a.y)
    shape.vertices = shape.vertices.map { $0 + P3(0, a.y, 0) }
    return shape
  }

  /// 볼록 다면체는 면이 무게중심 반대쪽을 보게 돌려놓으면 된다.
  mutating func orientOutward() {
    let center = vertices.reduce(P3.zero, +) / Double(vertices.count)
    for i in faces.indices {
      let points = faces[i].map { vertices[$0] }
      let mid = points.reduce(P3.zero, +) / Double(points.count)
      if dot(newellNormal(points), mid - center) < 0 { faces[i].reverse() }
    }
  }

  /// 점들의 볼록 껍질(바위). 점이 많지 않아(수십 개) 하나씩 더해 가는 방식으로 충분하다.
  static func hull(_ points: [P3]) -> Polyhedron {
    let scale = points.map { length($0) }.max() ?? 1
    let eps = 1e-9 * max(scale, 1)
    // 처음 사면체: 서로 가장 멀리 떨어진 네 점.
    let i0 = 0
    let i1 = points.indices.max {
      length(points[$0] - points[i0]) < length(points[$1] - points[i0])
    }!
    func lineDistance(_ k: Int) -> Double {
      length(cross(points[k] - points[i0], normalize(points[i1] - points[i0])))
    }
    let i2 = points.indices.max { lineDistance($0) < lineDistance($1) }!
    let planeNormal = normalize(cross(points[i1] - points[i0], points[i2] - points[i0]))
    func planeDistance(_ k: Int) -> Double { abs(dot(points[k] - points[i0], planeNormal)) }
    let i3 = points.indices.max { planeDistance($0) < planeDistance($1) }!

    var faces: [[Int]] = [[i0, i1, i2], [i0, i3, i1], [i1, i3, i2], [i2, i3, i0]]
    var shape = Polyhedron(vertices: points, faces: faces)
    shape.orientOutward()
    faces = shape.faces
    for k in points.indices where ![i0, i1, i2, i3].contains(k) {
      let p = points[k]
      var visible = Set<Int>()
      for (f, face) in faces.enumerated() {
        let a = points[face[0]]
        let normal = cross(points[face[1]] - a, points[face[2]] - a)
        if dot(normal, p - a) > eps * length(normal) { visible.insert(f) }
      }
      guard !visible.isEmpty else { continue }
      var directed = Set<[Int]>()
      for f in visible {
        let face = faces[f]
        for e in 0..<3 { directed.insert([face[e], face[(e + 1) % 3]]) }
      }
      var added: [[Int]] = []
      for edge in directed where !directed.contains([edge[1], edge[0]]) {
        added.append([edge[0], edge[1], k])
      }
      faces = faces.enumerated().filter { !visible.contains($0.offset) }.map(\.element) + added
    }
    // 껍질에 들지 않은 점은 버리고 번호를 다시 매긴다.
    let used = Array(Set(faces.flatMap { $0 })).sorted()
    var remap: [Int: Int] = [:]
    for (new, old) in used.enumerated() { remap[old] = new }
    return Polyhedron(
      vertices: used.map { points[$0] }, faces: faces.map { $0.map { remap[$0]! } })
  }

  func transformed(_ rotation: simd_double3x3, _ offset: P3) -> Polyhedron {
    Polyhedron(vertices: vertices.map { rotation * $0 + offset }, faces: faces)
  }
}

/// 크기가 면적의 두 배인, 반시계(오른손) 차례의 법선.
func newellNormal(_ points: [P3]) -> P3 {
  var n = P3.zero
  for i in points.indices {
    let a = points[i]
    let b = points[(i + 1) % points.count]
    n.x += (a.y - b.y) * (a.z + b.z)
    n.y += (a.z - b.z) * (a.x + b.x)
    n.z += (a.x - b.x) * (a.y + b.y)
  }
  return n
}

func signedArea(_ p: [P2]) -> Double {
  var area = 0.0
  for i in p.indices {
    let a = p[i]
    let b = p[(i + 1) % p.count]
    area += a.x * b.y - b.x * a.y
  }
  return area / 2
}

private func deduplicated(_ p: [P2]) -> [P2] {
  var out: [P2] = []
  for q in p where out.last.map({ length($0 - q) > 1e-9 }) ?? true { out.append(q) }
  if out.count > 1, length(out[0] - out[out.count - 1]) < 1e-9 { out.removeLast() }
  return out
}

/// 오른손 회전: 위에서 봐서 반시계로 a(라디안).
func yRotation(_ a: Double) -> simd_double3x3 {
  simd_double3x3(rows: [P3(cos(a), 0, sin(a)), P3(0, 1, 0), P3(-sin(a), 0, cos(a))])
}

private func xRotation(_ a: Double) -> simd_double3x3 {
  simd_double3x3(rows: [P3(1, 0, 0), P3(0, cos(a), -sin(a)), P3(0, sin(a), cos(a))])
}

private func zRotation(_ a: Double) -> simd_double3x3 {
  simd_double3x3(rows: [P3(cos(a), -sin(a), 0), P3(sin(a), cos(a), 0), P3(0, 0, 1)])
}

extension WorldPlacement {
  var rotation: simd_double3x3 {
    // tilt +는 앞(+z)을 든다 — x축 오른손 회전은 앞을 내리므로 부호를 바꾼다.
    yRotation(yaw * .pi / 180) * xRotation(-tilt * .pi / 180) * zRotation(roll * .pi / 180)
  }
}

/// 같은 seed에 늘 같은 수를 내는 난수(바위 모양이 실행마다 바뀌지 않게).
struct SplitMix64 {
  var state: UInt64

  init(_ seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }

  /// 0 ≤ 값 < 1.
  mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }

  mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * unit() }
}

// MARK: - 덩어리 → 면

extension WorldShapeKind {
  /// 그릴 면, 충돌에 쓰는 볼록 조각들, 모서리로 볼 꺾임 각도(도). 이보다 덜 꺾인 이음매는 매끈한 면으로 본다 —
  /// 둥근 기둥의 면 사이에 선이 서지 않고, 건물의 얕은 처마 선은 남게.
  var solids: (shape: Polyhedron, colliders: [Polyhedron], crease: Double) {
    switch self {
    case .slab(let w, let d, let h, let ix, let iz):
      let (hx, hz) = (w / 2, d / 2)
      let (tx, tz) = (max(hx - ix, 0.01), max(hz - iz, 0.01))
      let shape = Polyhedron.frustum(
        bottom: [P2(-hx, -hz), P2(hx, -hz), P2(hx, hz), P2(-hx, hz)],
        top: [P2(-tx, -tz), P2(tx, -tz), P2(tx, tz), P2(-tx, tz)], height: h)
      return (shape, [shape], 4)
    case .box(let w, let d, let h):
      let shape = Polyhedron.box(P3(-w / 2, 0, -d / 2), P3(w / 2, h, d / 2))
      return (shape, [shape], 4)
    case .plate(let w, let d, let t):
      let shape = Polyhedron.box(P3(-w / 2, 0, -d / 2), P3(w / 2, t, d / 2))
      return (shape, [shape], 4)
    case .patch(let outline, let t):
      // 단면 (x, −z)를 y로 밀어 내면 오른손 좌표가 그대로 남는다.
      let prism = Polyhedron.prism(outline.map { P2($0.x, -$0.y) }, depth: t)
      let axes = simd_double3x3(rows: [P3(1, 0, 0), P3(0, 0, 1), P3(0, -1, 0)])
      return (prism.transformed(axes, P3(0, t / 2, 0)), [], 4)
    case .stairs(let w, let rise, let run, let flights, let landing, let top):
      let (profile, columns) = stairsProfile(
        rise: rise, run: run, flights: flights, landing: landing, top: top)
      // 단면 (오른 거리, 높이)를 폭 방향으로 밀고, 오른 거리를 −z로 돌린다.
      let axes = simd_double3x3(rows: [P3(0, 0, 1), P3(0, 1, 0), P3(-1, 0, 0)])
      let shape = Polyhedron.prism(profile, depth: w).transformed(axes, .zero)
      let pieces = columns.map { c in
        Polyhedron.box(P3(-w / 2, 0, -c.u1), P3(w / 2, c.height, -c.u0))
      }
      return (shape, pieces, 4)
    case .pillar(let r, let h):
      let ring = circle(r, sides: 20)
      let shape = Polyhedron.frustum(bottom: ring, top: ring, height: h)
      return (shape, [shape], 30)
    case .cone(let rb, let rt, let h, let sides):
      let n = max(sides, 3)
      let top = rt < 1e-6 ? [P2.zero] : circle(rt, sides: n)
      let shape = Polyhedron.frustum(bottom: circle(rb, sides: n), top: top, height: h)
      return (shape, [shape], n >= 10 ? 30 : 4)
    case .arch(let w, let h, let d, let o, let spring):
      let r = o / 2
      var profile = [P2(-w / 2, 0), P2(-r, 0), P2(-r, spring)]
      let segments = 16
      for i in 1..<segments {
        let a = Double.pi * (1 - Double(i) / Double(segments))
        profile.append(P2(r * cos(a), spring + r * sin(a)))
      }
      profile += [P2(r, spring), P2(r, 0), P2(w / 2, 0), P2(w / 2, h), P2(-w / 2, h)]
      var pieces = [
        Polyhedron.box(P3(-w / 2, 0, -d / 2), P3(-r, h, d / 2)),
        Polyhedron.box(P3(r, 0, -d / 2), P3(w / 2, h, d / 2)),
      ]
      let strips = 6
      for i in 0..<strips {
        let x0 = -r + o * Double(i) / Double(strips)
        let x1 = -r + o * Double(i + 1) / Double(strips)
        let arc = { (x: Double) in spring + (max(r * r - x * x, 0)).squareRoot() }
        pieces.append(Polyhedron.box(P3(x0, max(arc(x0), arc(x1)), -d / 2), P3(x1, h, d / 2)))
      }
      // 구멍 안쪽 곡면의 이음매(약 11°)는 매끈하게, 앞면 둘레(90°)는 모서리로.
      return (Polyhedron.prism(profile, depth: d), pieces, 20)
    case .roof(let w, let d, let h):
      let axes = simd_double3x3(rows: [P3(0, 0, 1), P3(0, 1, 0), P3(-1, 0, 0)])
      let shape = Polyhedron.prism([P2(-d / 2, 0), P2(d / 2, 0), P2(0, h)], depth: w)
        .transformed(axes, .zero)
      return (shape, [shape], 4)
    case .rock(let w, let h, let d, let seed, let peak):
      let shape = rockHull(width: w, height: h, depth: d, seed: seed, peak: peak)
      // 큰 바위(언덕·산)는 면을 잘게 나누고 이음매를 덜 그어, 깎은 돌보다 둥근 땅덩이로 읽히게.
      return (shape, [shape], max(w, d) > 20 ? 32 : 22)
    }
  }
}

private func circle(_ r: Double, sides: Int) -> [P2] {
  (0..<sides).map { i in
    let a = 2 * Double.pi * Double(i) / Double(sides)
    return P2(r * cos(a), r * sin(a))
  }
}

/// 계단 단면(오른 거리 u, 높이 v)과 단마다의 기둥(충돌용).
private func stairsProfile(
  rise: Double, run: Double, flights: [Int], landing: Double, top: Double
) -> (profile: [P2], columns: [(u0: Double, u1: Double, height: Double)]) {
  var u = 0.0
  var v = 0.0
  var profile = [P2(0, 0)]
  var columns: [(u0: Double, u1: Double, height: Double)] = []
  for (f, count) in flights.enumerated() {
    for step in 0..<count {
      v += rise
      profile.append(P2(u, v))
      let lastOfFlight = step == count - 1
      let tread = lastOfFlight ? (f == flights.count - 1 ? top : landing) : run
      columns.append((u, u + tread, v))
      u += tread
      profile.append(P2(u, v))
    }
  }
  profile.append(P2(u, 0))
  return (profile, columns)
}

/// 구 위에 고르게 뿌린 점을 흔들고 눌러서 볼록 껍질로 싼다. 밑은 평평하게 잘라 땅에 조금 묻는다 —
/// 땅과 만나는 선이 생겨 놓인 느낌이 난다.
private func rockHull(width: Double, height: Double, depth: Double, seed: UInt64, peak: Double)
  -> Polyhedron
{
  var rng = SplitMix64(seed)
  let count = max(width, depth) > 20 ? 34 : 20
  let spin = yRotation(rng.range(0, 2 * .pi))
  let floor = -0.5
  var points: [P3] = []
  for i in 0..<count {
    let t = (Double(i) + 0.5) / Double(count)
    let y = 1 - 2 * t
    let ring = (max(1 - y * y, 0)).squareRoot()
    let a = Double(i) * 2.399_963_229_728_653 + rng.range(-0.35, 0.35)
    var p = P3(ring * cos(a), y, ring * sin(a)) * rng.range(0.72, 1.0)
    p = spin * p
    if p.y > 0 { p.x *= 1 - peak * p.y * 0.85; p.z *= 1 - peak * p.y * 0.85 }
    p.y = max(p.y, floor)
    points.append(p)
  }
  let lowest = points.map(\.y).min()!
  let highest = points.map(\.y).max()!
  let sink = 0.08
  return Polyhedron.hull(
    points.map { p in
      P3(
        p.x * width / 2, ((p.y - lowest) / (highest - lowest) - sink) * height,
        p.z * depth / 2)
    })
}

// MARK: - 세계 전체

/// 세계의 모든 덩어리를 세계 좌표로 옮긴 면·모서리·삼각형·충돌 조각. 세계를 만들 때 한 번 짓고 바꾸지 않는다.
final class WorldGeometry: Sendable {
  struct Face: Sendable {
    let normal: P3
    let point: P3
    /// 꼭짓점의 평균. 모서리가 오목한지 볼 때 쓴다.
    let center: P3
    let shape: Int
  }

  enum EdgeKind: Sendable {
    /// 꺾인 모서리(늘 후보), 매끈한 이음매(윤곽이 될 때만), 땅과 만나는 선.
    case crease, smooth, contact
  }

  struct Edge: Sendable {
    let a: P3
    let b: P3
    let face0: Int
    /// 없으면 −1(열린 가장자리).
    let face1: Int
    let kind: EdgeKind
    /// 안으로 접힌 모서리(벽과 바닥이 만나는 곳, 계단 단 안쪽). 그림에서는 튀어나온 모서리보다 옅게 긋는다.
    var concave = false
  }

  struct Triangle: Sendable {
    let a: P3
    let b: P3
    let c: P3
    let face: Int
  }

  /// 볼록 조각: 평면(n·p ≤ d)들과 둘레 상자.
  struct Collider: Sendable {
    let planes: [SIMD4<Double>]
    let lower: P3
    let upper: P3
  }

  let faces: [Face]
  let edges: [Edge]
  let triangles: [Triangle]
  let colliders: [Collider]
  let renderMesh: WorldRenderMesh
  /// 땅(y = 0 평면)에 매기는 면 번호.
  var groundFace: Int { faces.count }

  init(_ shapes: [WorldShape]) {
    var faces: [Face] = []
    var edges: [Edge] = []
    var triangles: [Triangle] = []
    var colliders: [Collider] = []
    var vertices: [Float] = []
    var indices: [UInt32] = []

    for (s, item) in shapes.enumerated() {
      let rotation = item.placement.rotation
      let offset = item.placement.position.vector
      let (local, pieces, crease) = item.kind.solids
      let shape = local.transformed(rotation, offset)
      for piece in pieces { colliders.append(Self.collider(piece.transformed(rotation, offset))) }

      // 넓이가 없는 면(같은 자리의 점)은 뺀다.
      var faceIDs: [Int?] = []
      var normals: [P3] = []
      var areas: [Double] = []
      for face in shape.faces {
        let points = face.map { shape.vertices[$0] }
        let n = newellNormal(points)
        let area = length(n) / 2
        if area < 1e-10 {
          faceIDs.append(nil)
          normals.append(.zero)
          areas.append(0)
          continue
        }
        faceIDs.append(faces.count)
        normals.append(n / (2 * area))
        areas.append(area)
        let center = points.reduce(P3.zero, +) / Double(points.count)
        faces.append(Face(normal: n / (2 * area), point: points[0], center: center, shape: s))
      }

      let cosCrease = cos(crease * .pi / 180)
      var adjacency: [SIMD2<Int>: [Int]] = [:]
      var incident = [[Int]](repeating: [], count: shape.vertices.count)
      for (f, face) in shape.faces.enumerated() where faceIDs[f] != nil {
        for (k, v) in face.enumerated() {
          let w = face[(k + 1) % face.count]
          adjacency[SIMD2(min(v, w), max(v, w)), default: []].append(f)
          incident[v].append(f)
        }
      }
      // 사전은 실행마다 차례가 달라서, 같은 세계가 늘 같은 선을 내도록 정렬해 돈다.
      for key in adjacency.keys.sorted(by: { ($0.x, $0.y) < ($1.x, $1.y) }) {
        let list = adjacency[key]!
        let (a, b) = (shape.vertices[key.x], shape.vertices[key.y])
        guard length(a - b) > 1e-9 else { continue }
        let f0 = list[0]
        if list.count < 2 {
          edges.append(Edge(a: a, b: b, face0: faceIDs[f0]!, face1: -1, kind: .crease))
          continue
        }
        let f1 = list[1]
        let bent = dot(normals[f0], normals[f1]) < cosCrease
        var edge = Edge(
          a: a, b: b, face0: faceIDs[f0]!, face1: faceIDs[f1]!, kind: bent ? .crease : .smooth)
        let other = faces[faceIDs[f1]!].center
        edge.concave = dot(normals[f0], other - a) > 1e-6 * max(length(other - a), 1e-9)
        edges.append(edge)
      }

      for (f, face) in shape.faces.enumerated() {
        guard let id = faceIDs[f] else { continue }
        let points = face.map { shape.vertices[$0] }
        // 땅을 지나는 면은 땅과 만나는 선을 남긴다.
        for segment in groundSlice(points) {
          edges.append(
            Edge(a: segment.0, b: segment.1, face0: id, face1: -2, kind: .contact))
        }
        let corners = face.map { v -> P3 in
          // 꺾임 각도 안의 이웃 면과 법선을 나눠 가져 매끈한 면은 매끈하게 비친다.
          var sum = P3.zero
          for g in incident[v] where dot(normals[g], normals[f]) >= cosCrease {
            sum += normals[g] * areas[g]
          }
          return length(sum) > 0 ? normalize(sum) : normals[f]
        }
        for tri in triangulate(points, normal: normals[f]) {
          triangles.append(
            Triangle(a: points[tri.0], b: points[tri.1], c: points[tri.2], face: id))
          for k in [tri.0, tri.1, tri.2] {
            let p = points[k]
            let n = corners[k]
            indices.append(UInt32(vertices.count / WorldRenderMesh.floatsPerVertex))
            vertices += [
              Float(p.x), Float(p.y), Float(p.z), Float(s + 1), Float(n.x), Float(n.y), Float(n.z),
              0,
            ]
          }
        }
      }
    }
    self.faces = faces
    // 땅과 만나는 선의 땅 쪽 면 번호를 이제 안다.
    let ground = faces.count
    self.edges = edges.map {
      $0.face1 == -2 ? Edge(a: $0.a, b: $0.b, face0: $0.face0, face1: ground, kind: .contact) : $0
    }
    self.triangles = triangles
    self.colliders = colliders
    renderMesh = WorldRenderMesh(vertices: vertices, indices: indices)
  }

  private static func collider(_ shape: Polyhedron) -> Collider {
    var planes: [SIMD4<Double>] = []
    for face in shape.faces {
      let points = face.map { shape.vertices[$0] }
      let n = newellNormal(points)
      guard length(n) > 1e-12 else { continue }
      let u = normalize(n)
      planes.append(SIMD4(u.x, u.y, u.z, dot(u, points[0])))
    }
    var lower = P3(repeating: .infinity)
    var upper = P3(repeating: -.infinity)
    for v in shape.vertices {
      lower = simd_min(lower, v)
      upper = simd_max(upper, v)
    }
    return Collider(planes: planes, lower: lower, upper: upper)
  }
}

/// 다각형이 y = 0을 지나는 구간들. 꼭짓점이 딱 0에 놓인 면(땅에 선 상자의 밑변)은 그 모서리가 이미 선이라 뺀다.
private func groundSlice(_ points: [P3]) -> [(P3, P3)] {
  let eps = 1e-6
  guard points.contains(where: { $0.y < -eps }), points.contains(where: { $0.y > eps }) else {
    return []
  }
  var crossings: [P3] = []
  for i in points.indices {
    let a = points[i]
    let b = points[(i + 1) % points.count]
    if (a.y < 0) != (b.y < 0) {
      let t = a.y / (a.y - b.y)
      crossings.append(a + (b - a) * t)
    }
  }
  guard crossings.count >= 2 else { return [] }
  let direction = crossings[1] - crossings[0]
  let sorted = crossings.sorted { dot($0, direction) < dot($1, direction) }
  return stride(from: 0, to: sorted.count - 1, by: 2).map { (sorted[$0], sorted[$0 + 1]) }
}

/// 평면 다각형을 삼각형으로(귀 자르기). 볼록하면 부채꼴로 바로 나눈다.
func triangulate(_ points: [P3], normal: P3) -> [(Int, Int, Int)] {
  let n = points.count
  guard n >= 3 else { return [] }
  // 법선이 가장 큰 축을 버린 평면에 내려 반시계가 되게 놓는다.
  let a = abs(normal)
  let flat: [P2]
  if a.z >= a.x && a.z >= a.y {
    flat = points.map { P2($0.x, $0.y * (normal.z >= 0 ? 1 : -1)) }
  } else if a.x >= a.y {
    flat = points.map { P2($0.y, $0.z * (normal.x >= 0 ? 1 : -1)) }
  } else {
    flat = points.map { P2($0.z, $0.x * (normal.y >= 0 ? 1 : -1)) }
  }
  func cross2(_ o: P2, _ p: P2, _ q: P2) -> Double {
    (p.x - o.x) * (q.y - o.y) - (p.y - o.y) * (q.x - o.x)
  }
  let convex = (0..<n).allSatisfy {
    cross2(flat[$0], flat[($0 + 1) % n], flat[($0 + 2) % n]) >= -1e-12
  }
  if convex { return (1..<(n - 1)).map { (0, $0, $0 + 1) } }

  var remaining = Array(0..<n)
  var result: [(Int, Int, Int)] = []
  var guardCount = 0
  while remaining.count > 3, guardCount < n * n {
    guardCount += 1
    var clipped = false
    let m = remaining.count
    for k in 0..<m {
      let (i0, i1, i2) = (remaining[(k + m - 1) % m], remaining[k], remaining[(k + 1) % m])
      let (p0, p1, p2) = (flat[i0], flat[i1], flat[i2])
      let turn = cross2(p0, p1, p2)
      if turn <= 1e-14 {
        // 한 줄에 놓인 점은 넓이 없는 삼각형으로 떼어 낸다.
        if abs(turn) <= 1e-14 {
          remaining.remove(at: k)
          clipped = true
          break
        }
        continue
      }
      var inside = false
      for j in remaining where j != i0 && j != i1 && j != i2 {
        let q = flat[j]
        if cross2(p0, p1, q) > 1e-14 && cross2(p1, p2, q) > 1e-14 && cross2(p2, p0, q) > 1e-14 {
          inside = true
          break
        }
      }
      if inside { continue }
      result.append((i0, i1, i2))
      remaining.remove(at: k)
      clipped = true
      break
    }
    if !clipped { break }
  }
  if remaining.count == 3 { result.append((remaining[0], remaining[1], remaining[2])) }
  return result
}

// MARK: - 땅·충돌·광선

extension WorldGeometry {
  /// (x, z)에 곧게 선 선이 조각을 지나는 높이 구간.
  func column(_ c: Collider, x: Double, z: Double) -> (low: Double, high: Double)? {
    guard x >= c.lower.x - 1e-9, x <= c.upper.x + 1e-9, z >= c.lower.z - 1e-9,
      z <= c.upper.z + 1e-9
    else { return nil }
    var low = -Double.infinity
    var high = Double.infinity
    for p in c.planes {
      let rest = p.w - p.x * x - p.z * z
      if abs(p.y) < 1e-9 {
        if rest < -1e-9 { return nil }
        continue
      }
      let y = rest / p.y
      if p.y > 0 { high = min(high, y) } else { low = max(low, y) }
    }
    return low <= high ? (low, high) : nil
  }

  /// (x, z)에서 높이 y 아래로 가장 높은 윗면. 땅(0)이 가장 낮다.
  func ground(x: Double, z: Double, below y: Double) -> Double {
    var best = 0.0
    for c in colliders where c.upper.y > best && c.lower.y <= y {
      guard let span = column(c, x: x, z: z), span.high <= y + 1e-9 else { continue }
      best = max(best, span.high)
    }
    return best
  }

  /// 곧게 선 선분(bottom~top)과 조각 사이의 떨어짐이 radius보다 작은 조각 가운데 가장 깊이 박힌 것.
  /// 떨어짐은 조각의 평면마다 잰 것 중 가장 큰 값(분리면)이다.
  func deepestHit(bottom: P3, top: P3, radius: Double) -> (separation: Double, normal: P3)? {
    var best: (separation: Double, normal: P3)?
    for c in colliders {
      if bottom.x < c.lower.x - radius || bottom.x > c.upper.x + radius
        || bottom.z < c.lower.z - radius || bottom.z > c.upper.z + radius
        || top.y < c.lower.y - radius || bottom.y > c.upper.y + radius
      {
        continue
      }
      var separation = -Double.infinity
      var normal = P3.zero
      for p in c.planes {
        let n = P3(p.x, p.y, p.z)
        let s = min(dot(n, bottom), dot(n, top)) - p.w
        if s > separation {
          separation = s
          normal = n
        }
      }
      guard separation < radius else { continue }
      if best == nil || separation < best!.separation { best = (separation, normal) }
    }
    return best
  }

  func isFree(_ p: P3, radius: Double) -> Bool {
    deepestHit(bottom: p, top: p, radius: radius) == nil
  }

  /// 광선이 처음 닿는 거리(조각들과 땅). 닿지 않으면 nil.
  func raycast(from origin: P3, along direction: P3, limit: Double, ground: Bool = true)
    -> Double?
  {
    var nearest: Double?
    if ground, direction.y < -1e-9, origin.y > 0 {
      let t = -origin.y / direction.y
      if t <= limit { nearest = t }
    }
    // 축과 나란한 광선도 0 × ∞가 생기지 않게 아주 작은 값으로 나눈다.
    let safe = P3(
      abs(direction.x) < 1e-12 ? 1e-12 : direction.x,
      abs(direction.y) < 1e-12 ? 1e-12 : direction.y,
      abs(direction.z) < 1e-12 ? 1e-12 : direction.z)
    let inverse = P3(1 / safe.x, 1 / safe.y, 1 / safe.z)
    for c in colliders {
      // 둘레 상자부터 본다 — 대부분의 조각은 여기서 빠진다(실시간 보기가 프레임마다 쏜다).
      let t0 = (c.lower - origin) * inverse
      let t1 = (c.upper - origin) * inverse
      let near = simd_reduce_max(simd_min(t0, t1))
      let far = simd_reduce_min(simd_max(t0, t1))
      guard far >= max(near, 0), near <= (nearest ?? limit) else { continue }
      var enter = 0.0
      var exit = nearest ?? limit
      var hit = true
      for p in c.planes {
        let n = P3(p.x, p.y, p.z)
        let denominator = dot(n, direction)
        let numerator = p.w - dot(n, origin)
        if abs(denominator) < 1e-12 {
          if numerator < 0 {
            hit = false
            break
          }
          continue
        }
        let t = numerator / denominator
        if denominator < 0 { enter = max(enter, t) } else { exit = min(exit, t) }
        if enter > exit {
          hit = false
          break
        }
      }
      if hit, enter <= exit, enter > 1e-6 { nearest = enter }
    }
    return nearest
  }
}
