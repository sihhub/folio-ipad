import CoreGraphics
import Foundation
import simd

// 명세 5단계 「깔리는 선」: 덩어리 윤곽과 모서리(가려진 선은 빼고), 거리에 따라 옅어지는 선, 지평선, 바닥 원근 격자,
// 주요 소실점으로 모이는 원근선. 「이 구도로 그리기」가 이 선을 캔버스 크기 레이어로 굳힌다.

/// 가이드 한 획. 좌표는 캔버스 px(왼쪽 위가 0, 아래로 +).
public struct WorldStroke: Equatable, Sendable {
  public enum Kind: Sendable, Equatable {
    /// 덩어리의 바깥 윤곽(앞면과 뒷면이 갈리는 선), 튀어나온 모서리, 안으로 접힌 모서리, 땅과 만나는 선.
    case outline, edge, valley, contact
    case grid, horizon, perspective
  }

  public var kind: Kind
  public var points: [CGPoint]
  /// 점마다 진하기(0~1). 가까울수록 1이고 세계의 `fadeDistance`에서 0이 된다.
  public var strengths: [Double]
  /// 처음·끝이 덩어리의 꼭짓점에서 끝나는지. 아니면 가려지거나 프레임에 잘린 끝이다 — 앱은 꼭짓점 끝만 가늘게 뺀다.
  public var startsAtCorner: Bool
  public var endsAtCorner: Bool

  public init(
    kind: Kind, points: [CGPoint], strengths: [Double], startsAtCorner: Bool = false,
    endsAtCorner: Bool = false
  ) {
    self.kind = kind
    self.points = points
    self.strengths = strengths
    self.startsAtCorner = startsAtCorner
    self.endsAtCorner = endsAtCorner
  }
}

public struct WorldGuide: Equatable, Sendable {
  public var canvasSize: CGSize
  public var strokes: [WorldStroke]
}

/// 지금 카메라 시점의 선(명세 「깔리는 선」).
public func worldGuide(_ world: World, camera: WorldCameraState, canvasSize: CGSize) -> WorldGuide {
  worldGuide(world, viewpoint: camera.viewpoint, canvasSize: canvasSize)
}

public func worldGuide(_ world: World, viewpoint: WorldViewpoint, canvasSize: CGSize) -> WorldGuide
{
  var builder = GuideBuilder(world: world, viewpoint: viewpoint, size: canvasSize)
  builder.addEdges()
  builder.thinCrowded()
  builder.addGrid()
  builder.addHorizon()
  builder.addPerspective()
  return WorldGuide(canvasSize: canvasSize, strokes: builder.strokes)
}

/// 거리 → 진하기. 로그로 나눠 근경·중경·원경이 고르게 갈린다.
func fade(_ distance: Double, near: Double, far: Double) -> Double {
  guard distance > near else { return 1 }
  return clampValue(1 - log(distance / near) / log(max(far, near * 2) / near), 0...1)
}

/// 진하기가 줄기 시작하는 거리와 가장 옅어지는 거리, 미터. 화면에 보이는 가장 가까운 덩어리들부터 옅어지게 잡는다 —
/// 망원으로 먼 절을 당겨 보거나 높이 떠서 내려다볼 때도 주인공 덩어리는 진하고 그 뒤가 옅어지게.
/// 실시간 보기와 고정 가이드가 같은 값을 쓰도록 덩어리 조각에 광선을 몇 줄 쏘아 잰다.
public func worldFadeRange(_ world: World, viewpoint: WorldViewpoint, aspect: Double)
  -> (near: Double, far: Double)
{
  let size = CGSize(width: 1000 * max(aspect, 0.1), height: 1000)
  let projection = WorldProjection(viewpoint, size: size)
  var depths: [Double] = []
  for j in 0..<5 {
    for i in 0..<9 {
      let p = CGPoint(
        x: size.width * (Double(i) + 0.5) / 9, y: size.height * (Double(j) + 0.5) / 5)
      let ray = projection.ray(through: p)
      guard
        let t = world.geometry.raycast(
          from: projection.eye, along: ray, limit: world.fadeDistance * 4, ground: false)
      else { continue }
      depths.append(t * dot(ray, projection.forward))
    }
  }
  var near = 2.5
  if depths.count >= 3 {
    depths.sort()
    near = max(near, depths[depths.count / 5])
  }
  return (near, max(world.fadeDistance, near * 6))
}

/// 바닥 격자 칸: 눈이 높을수록 넓혀 격자가 뭉개지지 않게 한다.
public func worldGridCell(_ world: World, eyeHeight: Double) -> Double {
  let base = world.gridCell
  let k = max(0, (log2(max(eyeHeight, 1) / (base * 2.5))).rounded(.up))
  return base * pow(2, k)
}

private struct Segment {
  var kind: WorldStroke.Kind
  var a: CGPoint
  var b: CGPoint
  /// 끝마다 1/깊이.
  var ia: Double
  var ib: Double
  var freeA: Bool
  var freeB: Bool
}

private struct GuideBuilder {
  let world: World
  let projection: WorldProjection
  let size: CGSize
  let unit: Double
  var depth: DepthBuffer
  let fadeRange: (near: Double, far: Double)
  var strokes: [WorldStroke] = []

  init(world: World, viewpoint: WorldViewpoint, size: CGSize) {
    self.world = world
    self.size = size
    projection = WorldProjection(viewpoint, size: size)
    fadeRange = worldFadeRange(world, viewpoint: viewpoint, aspect: size.width / size.height)
    unit = max(size.width, size.height) / 3840
    let scale = min(1, 2048 / max(size.width, size.height, 1))
    depth = DepthBuffer(size: size, scale: scale)
    depth.fillGround(projection, face: Int32(world.geometry.groundFace))
    let eye = projection.eye
    for t in world.geometry.triangles {
      let face = world.geometry.faces[t.face]
      // 닫힌 덩어리라 뒷면은 앞면에 가려진다 — 그리지 않아 반으로 줄인다.
      guard dot(face.normal, eye - face.point) > 0 else { continue }
      depth.raster(t.a, t.b, t.c, face: Int32(t.face), projection)
    }
  }

  var rect: CGRect { CGRect(origin: .zero, size: size) }

  func strength(_ inverseDepth: Double) -> Double {
    inverseDepth > 0 ? fade(1 / inverseDepth, near: fadeRange.near, far: fadeRange.far) : 0
  }

  // MARK: 덩어리 선

  mutating func addEdges() {
    let g = world.geometry
    let eye = projection.eye
    let facing = g.faces.map { dot($0.normal, eye - $0.point) > 0 }
    var segments: [Segment] = []
    for edge in g.edges {
      let front0 = facing[edge.face0]
      let kind: WorldStroke.Kind
      switch edge.kind {
      case .contact:
        guard front0 else { continue }
        kind = .contact
      case .crease:
        if edge.face1 < 0 {
          kind = .outline
        } else {
          let front1 = facing[edge.face1]
          guard front0 || front1 else { continue }
          kind = front0 == front1 ? (edge.concave ? .valley : .edge) : .outline
        }
      case .smooth:
        guard front0 != facing[edge.face1] else { continue }
        kind = .outline
      }
      let faces = (Int32(edge.face0), Int32(max(edge.face1, edge.face0)))
      segments += visibleRuns(edge.a, edge.b, kind: kind, faces: faces)
    }
    strokes += chain(segments)
  }

  /// 3D 선분의 보이는 조각들. 깊이 버퍼 한 칸보다 촘촘히 짚어 가며 가려졌는지 본다.
  func visibleRuns(_ a: P3, _ b: P3, kind: WorldStroke.Kind, faces: (Int32, Int32))
    -> [Segment]
  {
    var va = projection.view(a)
    var vb = projection.view(b)
    let near = WorldProjection.near
    guard va.z > near || vb.z > near else { return [] }
    var freeA = true
    var freeB = true
    if va.z < near {
      va = va + (vb - va) * ((near - va.z) / (vb.z - va.z))
      freeA = false
    } else if vb.z < near {
      vb = vb + (va - vb) * ((near - vb.z) / (va.z - vb.z))
      freeB = false
    }
    let pa = projection.image(view: va)
    let pb = projection.image(view: vb)
    guard let (t0, t1) = clipToRect(pa, pb, rect), t1 > t0 else { return [] }
    if t0 > 0 { freeA = false }
    if t1 < 1 { freeB = false }
    let (ia, ib) = (1 / va.z, 1 / vb.z)
    let span = hypot(pb.x - pa.x, pb.y - pa.y) * (t1 - t0) * depth.scale
    let count = max(1, Int((span / 0.75).rounded(.up)))
    var runs: [Segment] = []
    var runStart: Double?
    var last = t0
    // 1/깊이는 화면 위에서 곧게 변한다(원근 투영의 성질).
    func point(_ t: Double) -> CGPoint {
      CGPoint(x: pa.x + (pb.x - pa.x) * t, y: pa.y + (pb.y - pa.y) * t)
    }
    func inverse(_ t: Double) -> Double { ia + (ib - ia) * t }
    func close(_ start: Double, _ end: Double) {
      guard end > start else { return }
      runs.append(
        Segment(
          kind: kind, a: point(start), b: point(end), ia: inverse(start), ib: inverse(end),
          freeA: start <= t0 && freeA, freeB: end >= t1 && freeB))
    }
    for i in 0...count {
      let t = t0 + (t1 - t0) * Double(i) / Double(count)
      let p = point(t)
      let seen = depth.visible(
        x: p.x * depth.scale, y: p.y * depth.scale, inverseDepth: inverse(t), faces: faces)
      if seen {
        if runStart == nil { runStart = i == 0 ? t : (last + t) / 2 }
      } else if let s = runStart {
        close(s, (last + t) / 2)
        runStart = nil
      }
      last = t
    }
    if let s = runStart { close(s, t1) }
    return runs
  }

  /// 꼭짓점에서 거의 곧게 이어지는 선(둥근 기둥의 테, 아치 곡선)은 한 획으로 잇는다. 상자 모서리처럼 꺾이는 곳은
  /// 따로 두어 끝을 가늘게 뺀다 — 손으로 그은 모서리처럼.
  func chain(_ segments: [Segment]) -> [WorldStroke] {
    struct End: Hashable {
      let x: UInt
      let y: UInt
    }
    func key(_ p: CGPoint) -> End { End(x: p.x.bitPattern, y: p.y.bitPattern) }
    // 끝마다 (조각, 그 조각의 b 끝인지).
    var nodes: [End: [(Int, Bool)]] = [:]
    for (i, s) in segments.enumerated() {
      if s.freeA { nodes[key(s.a), default: []].append((i, false)) }
      if s.freeB { nodes[key(s.b), default: []].append((i, true)) }
    }
    var next: [Int: (Int, Bool)] = [:]  // (조각 i의 끝 bit) → 이어지는 (조각, 그 조각의 끝)
    func slot(_ i: Int, _ atB: Bool) -> Int { i * 2 + (atB ? 1 : 0) }
    for (_, ends) in nodes where ends.count >= 2 {
      // 끝에서 바깥으로 나가는 방향.
      func outward(_ e: (Int, Bool)) -> CGVector {
        let s = segments[e.0]
        let (from, to) = e.1 ? (s.b, s.a) : (s.a, s.b)
        let d = CGVector(dx: to.x - from.x, dy: to.y - from.y)
        let l = max(hypot(d.dx, d.dy), 1e-9)
        return CGVector(dx: d.dx / l, dy: d.dy / l)
      }
      func short(_ e: (Int, Bool)) -> Bool {
        let s = segments[e.0]
        return hypot(s.b.x - s.a.x, s.b.y - s.a.y) < 24 * unit
      }
      var pairs: [(Double, Int, Int)] = []
      for i in 0..<ends.count {
        for j in (i + 1)..<ends.count where segments[ends[i].0].kind == segments[ends[j].0].kind {
          let (u, v) = (outward(ends[i]), outward(ends[j]))
          // 곧게 이어지면 두 방향이 반대다.
          let straightness = -(u.dx * v.dx + u.dy * v.dy)
          // 짧은 선끼리 둘만 만나면(먼 계단의 옆 윤곽 같은 지그재그) 꺾여도 한 획으로 — 짧은 획마다 끝을 빼면 물방울처럼 맺힌다.
          let zigzag = ends.count == 2 && short(ends[i]) && short(ends[j])
          if straightness > cos(40 * Double.pi / 180) || zigzag {
            pairs.append((straightness, i, j))
          }
        }
      }
      var used = Set<Int>()
      for (_, i, j) in pairs.sorted(by: { $0.0 > $1.0 })
      where !used.contains(i) && !used.contains(j) {
        used.insert(i)
        used.insert(j)
        next[slot(ends[i].0, ends[i].1)] = ends[j]
        next[slot(ends[j].0, ends[j].1)] = ends[i]
      }
    }

    var done = [Bool](repeating: false, count: segments.count)
    var result: [WorldStroke] = []
    for start in segments.indices where !done[start] {
      // 열린 사슬이면 맨 앞 조각으로 거슬러 간다. 고리면 그대로 시작.
      var first = (start, false)
      var guardCount = 0
      while let prev = next[slot(first.0, first.1)], prev.0 != start, guardCount < segments.count {
        // prev는 이전 조각의 끝 — 그 조각의 반대쪽 끝이 다시 시작이 된다.
        first = (prev.0, !prev.1)
        guardCount += 1
      }
      var points: [CGPoint] = []
      var inverses: [Double] = []
      var current = first
      var startsAtCorner = false
      var endsAtCorner = false
      var closed = false
      var steps = 0
      while true {
        let (i, reversed) = current
        done[i] = true
        let s = segments[i]
        let (p0, p1, i0, i1, f0, f1) =
          reversed
          ? (s.b, s.a, s.ib, s.ia, s.freeB, s.freeA) : (s.a, s.b, s.ia, s.ib, s.freeA, s.freeB)
        if points.isEmpty {
          points.append(p0)
          inverses.append(i0)
          startsAtCorner = f0 && next[slot(i, reversed)] == nil
        }
        // 길면 중간 점을 넣어 진하기가 거리에 따라 고르게 변하게.
        let l = hypot(p1.x - p0.x, p1.y - p0.y)
        let pieces = max(1, Int((l / (96 * unit)).rounded(.up)))
        for k in 1...pieces {
          let t = Double(k) / Double(pieces)
          points.append(CGPoint(x: p0.x + (p1.x - p0.x) * t, y: p0.y + (p1.y - p0.y) * t))
          inverses.append(i0 + (i1 - i0) * t)
        }
        steps += 1
        guard let link = next[slot(i, !reversed)], steps < segments.count else {
          endsAtCorner = f1
          break
        }
        if done[link.0] {
          closed = link.0 == first.0
          break
        }
        current = (link.0, link.1)
      }
      result.append(
        WorldStroke(
          kind: segments[first.0].kind, points: points, strengths: inverses.map(strength),
          startsAtCorner: startsAtCorner && !closed, endsAtCorner: endsAtCorner && !closed))
    }
    return result
  }

  /// 덩어리 선이 좁은 곳에 몰리면(멀리 있는 계단 단, 촘촘한 처마) 옅고 가늘게 — 선이 뭉쳐 덩어리 하나로 칠해지지 않고
  /// 먼 곳의 잔결처럼 읽히게. 화면을 칸으로 나눠 칸마다 지나는 선의 길이를 재고, 칸 크기의 몇 배를 넘으면 줄인다.
  mutating func thinCrowded() {
    let cell = 24 * unit
    let columns = Int((size.width / cell).rounded(.up)) + 1
    let rows = Int((size.height / cell).rounded(.up)) + 1
    var load = [Double](repeating: 0, count: columns * rows)
    func index(_ p: CGPoint) -> Int? {
      let (x, y) = (Int(p.x / cell), Int(p.y / cell))
      guard x >= 0, y >= 0, x < columns, y < rows else { return nil }
      return y * columns + x
    }
    for stroke in strokes {
      for (a, b) in zip(stroke.points, stroke.points.dropFirst()) {
        let l = hypot(b.x - a.x, b.y - a.y)
        let n = max(1, Int((l / (cell / 3)).rounded(.up)))
        for k in 0..<n {
          let t = (Double(k) + 0.5) / Double(n)
          if let i = index(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)) {
            load[i] += l / Double(n)
          }
        }
      }
    }
    // 이웃 칸과 고르게 섞어 칸 경계에서 진하기가 튀지 않게.
    var smooth = load
    for y in 0..<rows {
      for x in 0..<columns {
        var sum = 0.0
        var count = 0.0
        for dy in -1...1 {
          for dx in -1...1 where x + dx >= 0 && y + dy >= 0 && x + dx < columns && y + dy < rows {
            let w = dx == 0 && dy == 0 ? 2.0 : 1.0
            sum += load[(y + dy) * columns + x + dx] * w
            count += w
          }
        }
        smooth[y * columns + x] = sum / count
      }
    }
    // 칸 하나에 선 서너 줄까지는 그대로 둔다.
    let allowed = cell * 3.5
    for s in strokes.indices {
      for k in strokes[s].points.indices {
        guard let i = index(strokes[s].points[k]) else { continue }
        let factor = clampValue(allowed / max(smooth[i], 1e-9), 0.3...1)
        strokes[s].strengths[k] *= factor
      }
    }
  }

  // MARK: 바닥 격자

  mutating func addGrid() {
    let eye = projection.eye
    guard eye.y > 0 else { return }
    let cell = worldGridCell(world, eyeHeight: eye.y)
    let reach = min(world.fadeDistance, cell * 40)
    let n = Int((reach / cell).rounded(.up))
    let (cx, cz) = ((eye.x / cell).rounded() * cell, (eye.z / cell).rounded() * cell)
    let ground = Int32(world.geometry.groundFace)
    var segments: [Segment] = []
    for i in -n...n {
      let o = Double(i) * cell
      segments += visibleRuns(
        P3(cx + o, 0, cz - reach), P3(cx + o, 0, cz + reach), kind: .grid, faces: (ground, ground))
      segments += visibleRuns(
        P3(cx - reach, 0, cz + o), P3(cx + reach, 0, cz + o), kind: .grid, faces: (ground, ground))
    }
    let focal = projection.focal
    for s in segments {
      let l = hypot(s.b.x - s.a.x, s.b.y - s.a.y)
      let pieces = max(1, Int((l / (48 * unit)).rounded(.up)))
      var points: [CGPoint] = []
      var strengths: [Double] = []
      for k in 0...pieces {
        let t = Double(k) / Double(pieces)
        let p = CGPoint(x: s.a.x + (s.b.x - s.a.x) * t, y: s.a.y + (s.b.y - s.a.y) * t)
        let inverse = s.ia + (s.ib - s.ia) * t
        let z = 1 / max(inverse, 1e-9)
        // 칸이 화면에서 촘촘해지는 먼 곳(지평선 가까이)은 격자를 빼서 뭉개지지 않게.
        let spacing = focal * cell * min(1, eye.y / z) / z
        let density = smoothstep(6 * unit, 28 * unit, spacing)
        let ray = projection.ray(through: p)
        let hit = eye + ray * (z / max(dot(ray, projection.forward), 1e-9))
        let r = hypot(hit.x - eye.x, hit.z - eye.z) / reach
        points.append(p)
        strengths.append(strength(inverse) * density * max(0, 1 - r * r))
      }
      strokes.append(WorldStroke(kind: .grid, points: points, strengths: strengths))
    }
  }

  // MARK: 지평선·소실점

  mutating func addHorizon() {
    let (a, b) = projection.horizon
    guard let (t0, t1) = clipToRect(a, b, rect), t1 > t0 else { return }
    let p0 = CGPoint(x: a.x + (b.x - a.x) * t0, y: a.y + (b.y - a.y) * t0)
    let p1 = CGPoint(x: a.x + (b.x - a.x) * t1, y: a.y + (b.y - a.y) * t1)
    strokes.append(WorldStroke(kind: .horizon, points: [p0, p1], strengths: [1, 1]))
  }

  /// 세계의 주된 두 수평 방향과, 많이 올려다보거나 내려다볼 때의 수직 방향. 소실점이 프레임에서 너무 멀면
  /// 선이 거의 나란해 격자와 다를 게 없으므로 뺀다.
  mutating func addPerspective() {
    let yaw = world.principalYaw * .pi / 180
    var directions = [yRotation(yaw) * P3(1, 0, 0), yRotation(yaw) * P3(0, 0, 1)]
    // 세로 소실점은 많이 올려다보거나 내려다볼 때만 — 조금 든 구도에서는 거의 나란한 세로선만 늘어 어지럽다.
    if abs(asin(max(-1, min(1, projection.forward.y)))) > 25 * .pi / 180 {
      directions.append(P3(0, 1, 0))
    }
    let reach = 2.2 * max(size.width, size.height)
    let center = CGPoint(x: size.width / 2, y: size.height / 2)
    for d in directions {
      let toward = dot(d, projection.forward) >= 0 ? d : -d
      guard dot(toward, projection.forward) > 0.03, let vp = projection.vanishingPoint(toward),
        hypot(vp.x - center.x, vp.y - center.y) < reach
      else { continue }
      for angle in fanAngles(from: vp) {
        let far = CGPoint(x: vp.x + cos(angle) * reach * 2, y: vp.y + sin(angle) * reach * 2)
        guard let (t0, t1) = clipToRect(vp, far, rect), t1 > t0 else { continue }
        let p0 = CGPoint(x: vp.x + (far.x - vp.x) * t0, y: vp.y + (far.y - vp.y) * t0)
        let p1 = CGPoint(x: vp.x + (far.x - vp.x) * t1, y: vp.y + (far.y - vp.y) * t1)
        strokes.append(WorldStroke(kind: .perspective, points: [p0, p1], strengths: [1, 1]))
      }
    }
  }

  /// 소실점에서 프레임을 덮는 방향들. 프레임 안이면 사방으로, 밖이면 프레임이 보이는 각 안에 고르게.
  func fanAngles(from vp: CGPoint) -> [Double] {
    if rect.contains(vp) {
      let step = 2 * Double.pi / 12
      return (0..<12).map { Double($0) * step + step / 2 }
    }
    let mid = atan2(size.height / 2 - vp.y, size.width / 2 - vp.x)
    let corners = [
      CGPoint(x: 0, y: 0), CGPoint(x: size.width, y: 0), CGPoint(x: size.width, y: size.height),
      CGPoint(x: 0, y: size.height),
    ]
    let offsets = corners.map { c -> Double in
      var a = atan2(c.y - vp.y, c.x - vp.x) - mid
      while a > .pi { a -= 2 * .pi }
      while a < -.pi { a += 2 * .pi }
      return a
    }
    let (lo, hi) = (offsets.min()!, offsets.max()!)
    let count = 8
    return (0..<count).map { mid + lo + (hi - lo) * (Double($0) + 0.5) / Double(count) }
  }
}

func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
  let t = clampValue((x - a) / (b - a), 0...1)
  return t * t * (3 - 2 * t)
}

/// Liang–Barsky: 선분 a→b 가운데 사각형 안에 드는 구간 [t0, t1].
func clipToRect(_ a: CGPoint, _ b: CGPoint, _ rect: CGRect) -> (Double, Double)? {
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

// MARK: - 깊이 버퍼

/// 가려진 선을 가리려고 CPU로 그리는 깊이 버퍼. 칸마다 가장 가까운 면의 1/깊이와 그 면 번호를 둔다.
struct DepthBuffer {
  let width: Int
  let height: Int
  /// 캔버스 px → 버퍼 칸.
  let scale: Double
  var inverseDepth: [Float]
  var face: [Int32]

  init(size: CGSize, scale: Double) {
    width = max(1, Int((size.width * scale).rounded(.up)))
    height = max(1, Int((size.height * scale).rounded(.up)))
    self.scale = scale
    inverseDepth = [Float](repeating: 0, count: width * height)
    face = [Int32](repeating: -1, count: width * height)
  }

  /// 땅(y = 0 평면)은 끝이 없어 삼각형 대신 칸마다 바로 잰다. 평면의 1/깊이는 화면 위에서 곧게 변한다.
  mutating func fillGround(_ projection: WorldProjection, face ground: Int32) {
    let eye = projection.eye
    guard eye.y > 0 else { return }
    // 카메라 좌표에서 땅의 법선과 땅까지의 거리: n·v = −eye.y.
    let n = P3(projection.right.y, projection.up.y, projection.forward.y)
    let d = -eye.y
    let f = projection.focal
    let (c, s) = (projection.cosRoll, projection.sinRoll)
    let farthest = 1 / 20000.0
    let (w, h, scale) = (width, height, self.scale)
    inverseDepth.withUnsafeMutableBufferPointer { iz in
      face.withUnsafeMutableBufferPointer { fc in
        for y in 0..<h {
          let cyp = (Double(y) + 0.5) / scale - projection.center.y
          for x in 0..<w {
            let cxp = (Double(x) + 0.5) / scale - projection.center.x
            let u = (cxp * c + cyp * s) / f
            let wv = (-cxp * s + cyp * c) / f
            let value = (n.x * u - n.y * wv + n.z) / d
            if value > farthest {
              iz[y * w + x] = Float(value)
              fc[y * w + x] = ground
            }
          }
        }
      }
    }
  }

  mutating func raster(_ a: P3, _ b: P3, _ c: P3, face id: Int32, _ projection: WorldProjection) {
    let near = WorldProjection.near
    var polygon = [projection.view(a), projection.view(b), projection.view(c)]
    if polygon.contains(where: { $0.z < near }) {
      // 카메라 앞 평면으로 자른다(Sutherland–Hodgman).
      var clipped: [P3] = []
      for i in polygon.indices {
        let p = polygon[i]
        let q = polygon[(i + 1) % polygon.count]
        if p.z >= near { clipped.append(p) }
        if (p.z >= near) != (q.z >= near) {
          clipped.append(p + (q - p) * ((near - p.z) / (q.z - p.z)))
        }
      }
      polygon = clipped
    }
    guard polygon.count >= 3 else { return }
    let points = polygon.map { v -> SIMD3<Double> in
      let p = projection.image(view: v)
      return SIMD3(p.x * scale, p.y * scale, 1 / v.z)
    }
    for k in 1..<(points.count - 1) { fill(points[0], points[k], points[k + 1], id) }
  }

  /// 칸 가운데가 삼각형 안(경계 포함)이면 칠한다 — 이웃 삼각형 사이에 틈이 남아 뒤의 선이 새어 보이지 않게.
  private mutating func fill(
    _ p0: SIMD3<Double>, _ p1: SIMD3<Double>, _ p2: SIMD3<Double>, _ id: Int32
  ) {
    var (a, b, c) = (p0, p1, p2)
    var area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
    if abs(area) < 1e-12 { return }
    if area < 0 {
      swap(&b, &c)
      area = -area
    }
    let minX = max(0, Int((min(a.x, b.x, c.x) - 0.5).rounded(.down)))
    let maxX = min(width - 1, Int((max(a.x, b.x, c.x) - 0.5).rounded(.up)))
    let minY = max(0, Int((min(a.y, b.y, c.y) - 0.5).rounded(.down)))
    let maxY = min(height - 1, Int((max(a.y, b.y, c.y) - 0.5).rounded(.up)))
    guard minX <= maxX, minY <= maxY else { return }
    let eps = -1e-7 * area
    let w = width
    inverseDepth.withUnsafeMutableBufferPointer { iz in
      face.withUnsafeMutableBufferPointer { fc in
        for y in minY...maxY {
          let py = Double(y) + 0.5
          // 행마다 edge 함수의 시작값과 x 한 칸당 증가량.
          let px0 = Double(minX) + 0.5
          var e0 = (c.x - b.x) * (py - b.y) - (c.y - b.y) * (px0 - b.x)
          var e1 = (a.x - c.x) * (py - c.y) - (a.y - c.y) * (px0 - c.x)
          var e2 = (b.x - a.x) * (py - a.y) - (b.y - a.y) * (px0 - a.x)
          let (d0, d1, d2) = (-(c.y - b.y), -(a.y - c.y), -(b.y - a.y))
          for x in minX...maxX {
            // 넓이가 +가 되게 돌려 둔 삼각형 안에서는 세 값이 모두 음수가 아니고, 각각 맞은편 꼭짓점의 무게다.
            if e0 >= eps && e1 >= eps && e2 >= eps {
              let value = Float((e0 * a.z + e1 * b.z + e2 * c.z) / area)
              let i = y * w + x
              if value > iz[i] {
                iz[i] = value
                fc[i] = id
              }
            }
            e0 += d0
            e1 += d1
            e2 += d2
          }
        }
      }
    }
  }

  /// 선 위 한 점이 보이는지. 둘레 3×3 칸 가운데 하나라도 그 선이 딸린 면이거나, 그 선보다 멀거나 같은 면이면 보인다 —
  /// 비스듬한 면 위의 선이 자기 면에 가려지는 잘못을 막고, 가려지는 경계는 한 칸만 넉넉히 둔다.
  func visible(x: Double, y: Double, inverseDepth value: Double, faces: (Int32, Int32)) -> Bool {
    let cx = Int(x.rounded(.down))
    let cy = Int(y.rounded(.down))
    let limit = Float(value * (1 + 4e-3))
    for yy in max(cy - 1, 0)...min(cy + 1, height - 1) {
      guard yy >= 0, yy < height else { continue }
      for xx in max(cx - 1, 0)...min(cx + 1, width - 1) {
        guard xx >= 0, xx < width else { continue }
        let i = yy * width + xx
        let f = face[i]
        if f == faces.0 || f == faces.1 || inverseDepth[i] <= limit { return true }
      }
    }
    return false
  }
}
