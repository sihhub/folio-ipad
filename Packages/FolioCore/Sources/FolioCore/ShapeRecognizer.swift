import CoreGraphics
import Foundation

// 명세 10단계 「모양 그리기」: 펜슬을 떼지 않은 채 멈추면 그 획을 반듯한 모양으로 바꾼다.

/// 알아본 모양. 좌표는 캔버스 px(반올림하지 않는다).
public enum DrawnShape: Equatable, Sendable {
  /// 직선: 시작점 → 끝점.
  case line(CGPoint, CGPoint)
  /// 꺾은선: 시작점 · 모서리들 · 끝점(셋 이상, 그은 차례).
  case polyline([CGPoint])
  /// 사각형·사각 모양: 그은 차례대로의 네 모서리(닫힌 모양). 원근으로 기운 모양도 그대로 둔다.
  case quad([CGPoint])
  /// 타원: 가운데, 두 반지름(`width`가 첫 축), 첫 축의 기울기(라디안, y가 아래로 +인 화면에서 시계 방향 +).
  case ellipse(center: CGPoint, radii: CGSize, rotation: Double)

  /// 크기를 고칠 때의 기준점. 직선·꺾은선은 쓰지 않는다(끝점을 옮긴다).
  public var center: CGPoint {
    switch self {
    case .line(let a, let b): return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    case .polyline(let points), .quad(let points):
      let n = CGFloat(max(points.count, 1))
      return CGPoint(
        x: points.reduce(0) { $0 + $1.x } / n, y: points.reduce(0) { $0 + $1.y } / n)
    case .ellipse(let center, _, _): return center
    }
  }

  /// 바뀐 뒤 펜슬을 떼지 않고 움직였을 때(명세): 바뀔 때 펜슬이 있던 `grab`에서 `point`로 갔다.
  /// 직선·꺾은선은 끝점이 펜슬을 따라가고, 사각형·타원은 가운데를 기준으로 펜슬과의 거리만큼 키우고 줄인다(모양 비율은 그대로).
  public func adjusted(grab: CGPoint, to point: CGPoint) -> DrawnShape {
    let delta = CGVector(dx: point.x - grab.x, dy: point.y - grab.y)
    switch self {
    case .line(let a, let b):
      return .line(a, CGPoint(x: b.x + delta.dx, y: b.y + delta.dy))
    case .polyline(var points):
      if let last = points.last {
        points[points.count - 1] = CGPoint(x: last.x + delta.dx, y: last.y + delta.dy)
      }
      return .polyline(points)
    case .quad, .ellipse:
      let c = center
      let from = hypot(grab.x - c.x, grab.y - c.y)
      let to = hypot(point.x - c.x, point.y - c.y)
      // 가운데에 너무 가까이 잡았으면 비율을 잴 수 없어 그대로 둔다.
      guard from > 1e-3 else { return self }
      return scaled(by: min(max(Double(to / from), 0.05), 20), about: c)
    }
  }

  public func scaled(by k: Double, about c: CGPoint) -> DrawnShape {
    func s(_ p: CGPoint) -> CGPoint {
      CGPoint(x: c.x + (p.x - c.x) * k, y: c.y + (p.y - c.y) * k)
    }
    switch self {
    case .line(let a, let b): return .line(s(a), s(b))
    case .polyline(let points): return .polyline(points.map(s))
    case .quad(let points): return .quad(points.map(s))
    case .ellipse(let center, let radii, let rotation):
      return .ellipse(
        center: s(center), radii: CGSize(width: radii.width * k, height: radii.height * k),
        rotation: rotation)
    }
  }

  /// 붓으로 이을 점들(캔버스 px). 닫힌 모양은 처음 점으로 돌아와 끝난다. 타원은 화면에서 모가 보이지 않게 잘게 나눈다.
  public func path() -> [CGPoint] {
    switch self {
    case .line(let a, let b): return [a, b]
    case .polyline(let points): return points
    case .quad(let points): return points.isEmpty ? [] : points + [points[0]]
    case .ellipse(let center, let radii, let rotation):
      let (a, b) = (Double(radii.width), Double(radii.height))
      // 둘레의 근사(라마누잔). 3 px마다 한 점 — 반지름 1000 px에서도 곧은 마디가 1/100 px 안쪽에서 휜다.
      let h = pow(a - b, 2) / max(pow(a + b, 2), 1e-12)
      let perimeter = Double.pi * (a + b) * (1 + 3 * h / (10 + (4 - 3 * h).squareRoot()))
      let n = min(max(Int(perimeter / 3), 48), 1440)
      let (cosR, sinR) = (cos(rotation), sin(rotation))
      return (0...n).map { i in
        let t = Double(i % n) / Double(n) * 2 * .pi
        let (u, v) = (a * cos(t), b * sin(t))
        return CGPoint(
          x: Double(center.x) + u * cosR - v * sinR, y: Double(center.y) + u * sinR + v * cosR)
      }
    }
  }
}

/// 그은 획(캔버스 px 점들)을 직선 · 꺾은선 · 사각형 · 타원 가운데 하나로 알아본다. 어디에도 맞지 않으면 nil(바꾸지 않는다).
///
/// 1. 획을 같은 간격으로 다시 찍고, 끝이 처음 점 가까이 돌아왔으면 닫힌 획으로 본다.
/// 2. 더글러스-포이커로 줄인 뒤, 조금만 꺾인 마디점은 모서리가 아니라 지운다.
/// 3. 모서리 사이의 변이 모두 곧으면 열린 획은 직선(변 하나)이나 꺾은선, 닫힌 획은 모서리 넷의 볼록한 사각형이다.
///    모서리가 넷이 아닌 다각형(세모 등)은 명세에 없어 바꾸지 않는다.
/// 4. 변이 휘었는데 닫힌 획이면 타원에 맞춰 본다.
public enum ShapeRecognizer {
  /// 모양으로 보는 가장 작은 크기 — 획을 감싼 사각형의 대각선(px). 점 하나를 누르고 있는 것은 바꾸지 않는다.
  public static let minimumSize = 8.0
  /// 끝과 처음 점 사이가 그은 길이의 이만큼 안이면 닫힌 획이다.
  public static let closingGap = 0.18
  /// 더글러스-포이커 허용 거리 — 획을 감싼 사각형 대각선에 대한 비율.
  public static let simplifyTolerance = 0.045
  /// 이보다 덜 꺾인 마디점은 모서리가 아니다(도).
  public static let cornerDegrees = 35.0
  /// 곧은 변: 변 위 점이 변에서 벗어난 거리가 (변 길이 × 이 값 + `straightSlack` px)을 넘지 않는다.
  public static let straightness = 0.07
  public static let straightSlack = 1.5
  /// 타원: 가운데에서 잰 거리를 반지름으로 나눈 값이 1에서 벗어난 정도의 평균과 최댓값.
  public static let ellipseMeanError = 0.07
  public static let ellipseMaxError = 0.2
  /// 짧은 반지름 ÷ 긴 반지름이 이보다 작으면 타원이 아니다(오가며 그은 선).
  public static let ellipseMinAspect = 0.08
  /// 두 반지름의 비가 이 이상이면 원으로 맞춘다.
  public static let circleAspect = 0.92

  public static func recognize(_ input: [CGPoint]) -> DrawnShape? {
    var points: [CGPoint] = []
    for p in input where p.x.isFinite && p.y.isFinite && points.last != p { points.append(p) }
    guard points.count >= 2 else { return nil }
    let size = diagonal(bounds(points))
    guard size >= minimumSize else { return nil }
    let length = pathLength(points)
    let gap = distance(points[0], points[points.count - 1])
    let closed = gap <= closingGap * length && length >= 1.9 * size
    var samples = resample(points, count: min(400, max(32, Int(length / 0.5))))
    if closed { samples = trimOvershoot(samples) }
    let tolerance = simplifyTolerance * size
    let corners = simplify(samples, tolerance: tolerance, closed: closed)
    let sides = sideRanges(corners, count: samples.count, closed: closed)
    let straight = sides.allSatisfy { isStraight(samples, $0) }
    if !closed {
      guard straight else { return nil }
      if sides.count == 1 { return .line(points[0], points[points.count - 1]) }
      var vertices = refinedCorners(samples, sides: sides, closed: false)
      vertices[0] = points[0]
      vertices[vertices.count - 1] = points[points.count - 1]
      return .polyline(vertices)
    }
    if straight, sides.count >= 3 {
      guard sides.count == 4 else { return nil }
      let quad = refinedCorners(samples, sides: sides, closed: true)
      return isConvex(quad) ? .quad(quad) : nil
    }
    return fitEllipse(samples)
  }

  // MARK: 획 다듬기

  static func distance(_ a: CGPoint, _ b: CGPoint) -> Double { Double(hypot(a.x - b.x, a.y - b.y)) }

  static func bounds(_ points: [CGPoint]) -> CGRect {
    var (minX, minY, maxX, maxY) = (
      CGFloat.infinity, CGFloat.infinity, -CGFloat.infinity, -CGFloat.infinity
    )
    for p in points {
      minX = min(minX, p.x)
      minY = min(minY, p.y)
      maxX = max(maxX, p.x)
      maxY = max(maxY, p.y)
    }
    return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
  }

  static func diagonal(_ r: CGRect) -> Double { Double(hypot(r.width, r.height)) }

  static func pathLength(_ points: [CGPoint]) -> Double {
    zip(points, points.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) }
  }

  /// 그은 길이를 따라 같은 간격으로 `count`개 점을 다시 찍는다(처음과 끝 점은 그대로).
  /// 펜슬 점은 빠르게 그은 곳에서 성기고 천천히 그은 곳에서 촘촘해, 그대로 두면 거리 기준이 곳마다 달라진다.
  static func resample(_ points: [CGPoint], count: Int) -> [CGPoint] {
    let total = pathLength(points)
    guard total > 0, count >= 2 else { return points }
    let step = total / Double(count - 1)
    var out = [points[0]]
    var carried = 0.0
    for (a, b) in zip(points, points.dropFirst()) {
      let d = distance(a, b)
      guard d > 0 else { continue }
      var t = step - carried
      while t <= d, out.count < count - 1 {
        let f = t / d
        out.append(
          CGPoint(x: Double(a.x) + Double(b.x - a.x) * f, y: Double(a.y) + Double(b.y - a.y) * f))
        t += step
      }
      carried = d - (t - step)
    }
    out.append(points[points.count - 1])
    return out
  }

  /// 닫힌 획이 처음 점을 지나쳐 더 그었으면, 끝 쪽에서 처음 점에 가장 가까이 다가간 곳까지만 쓴다 — 겹친 꼬리가 모서리로 보이지 않게.
  static func trimOvershoot(_ samples: [CGPoint]) -> [CGPoint] {
    let n = samples.count
    let from = n * 2 / 3
    guard from < n - 1 else { return samples }
    var best = n - 1
    var bestDistance = distance(samples[n - 1], samples[0])
    for i in from..<n {
      let d = distance(samples[i], samples[0])
      if d < bestDistance {
        best = i
        bestDistance = d
      }
    }
    return Array(samples[...best])
  }

  // MARK: 모서리

  /// 모서리 자리(점 번호). 열린 획은 처음과 끝을 늘 넣는다. 닫힌 획은 고리를 이루는 모서리만(처음 점이 모서리가 아니면 빠진다).
  static func simplify(_ samples: [CGPoint], tolerance: Double, closed: Bool) -> [Int] {
    let n = samples.count
    var keep: [Int]
    if closed {
      // 처음 점에서 가장 먼 점으로 고리를 둘로 나눠 각각 줄인다.
      let far =
        (0..<n).max { distance(samples[$0], samples[0]) < distance(samples[$1], samples[0]) } ?? 0
      guard far > 0 else { return [] }
      keep =
        douglasPeucker(samples, 0, far, tolerance)
        + douglasPeucker(samples, far, n - 1, tolerance).dropFirst()
      // 끝 점은 처음 점과 거의 같은 자리라 고리에서는 하나로 본다.
      if keep.count > 1, keep.last == n - 1 { keep.removeLast() }
    } else {
      keep = douglasPeucker(samples, 0, n - 1, tolerance)
    }
    // 가장 덜 꺾인 마디점부터 하나씩 지운다 — 지울 때마다 이웃의 꺾인 정도가 바뀌므로 다시 잰다.
    let limit = cornerDegrees * .pi / 180
    while true {
      let m = keep.count
      guard m >= 3 else { break }
      var weakest: (index: Int, turn: Double)?
      for k in 0..<m {
        if !closed && (k == 0 || k == m - 1) { continue }
        let a = samples[keep[(k - 1 + m) % m]]
        let b = samples[keep[k]]
        let c = samples[keep[(k + 1) % m]]
        let t = turn(a, b, c)
        if t < (weakest?.turn ?? .infinity) { weakest = (k, t) }
      }
      guard let weakest, weakest.turn < limit else { break }
      keep.remove(at: weakest.index)
    }
    return keep
  }

  /// 두 점 사이를 허용 거리 안에서 가장 적은 점으로 줄인다(처음·끝 포함, 번호 차례).
  static func douglasPeucker(_ p: [CGPoint], _ first: Int, _ last: Int, _ tolerance: Double)
    -> [Int]
  {
    guard last > first else { return [first] }
    var keep = Set([first, last])
    var stack = [(first, last)]
    while let (i, j) = stack.popLast() {
      guard j > i + 1 else { continue }
      var worst = (index: i, distance: 0.0)
      for k in (i + 1)..<j {
        let d = lineDistance(p[k], p[i], p[j])
        if d > worst.distance { worst = (k, d) }
      }
      if worst.distance > tolerance {
        keep.insert(worst.index)
        stack.append((i, worst.index))
        stack.append((worst.index, j))
      }
    }
    return keep.sorted()
  }

  /// `p`에서 a–b 선분까지의 거리.
  static func lineDistance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> Double {
    let (dx, dy) = (Double(b.x - a.x), Double(b.y - a.y))
    let len2 = dx * dx + dy * dy
    guard len2 > 0 else { return distance(p, a) }
    let t = min(max((Double(p.x - a.x) * dx + Double(p.y - a.y) * dy) / len2, 0), 1)
    return hypot(Double(p.x) - (Double(a.x) + t * dx), Double(p.y) - (Double(a.y) + t * dy))
  }

  /// a → b → c에서 방향이 꺾인 각(0 곧게 ~ π 되돌아감).
  static func turn(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Double {
    let (ux, uy) = (Double(b.x - a.x), Double(b.y - a.y))
    let (vx, vy) = (Double(c.x - b.x), Double(c.y - b.y))
    let lu = hypot(ux, uy)
    let lv = hypot(vx, vy)
    guard lu > 0, lv > 0 else { return 0 }
    return acos(min(max((ux * vx + uy * vy) / (lu * lv), -1), 1))
  }

  /// 모서리 사이의 변(점 번호 범위, 양 끝 포함). 닫힌 획은 마지막 모서리에서 처음 모서리로 이어지는 변이 고리를 넘어간다.
  static func sideRanges(_ corners: [Int], count n: Int, closed: Bool) -> [[Int]] {
    guard !corners.isEmpty else { return closed ? [] : [Array(0..<n)] }
    if !closed {
      return zip(corners, corners.dropFirst()).map { Array($0...$1) }
    }
    guard corners.count >= 2 else { return [] }
    return corners.indices.map { k in
      let a = corners[k]
      let b = corners[(k + 1) % corners.count]
      if b > a { return Array(a...b) }
      // 처음 점이 모서리면 끝 점에서 처음 점으로 건너뛰는 틈은 변에 넣지 않는다 — 처음 점 옆으로 비껴 끝낸 획도
      // 마지막 변은 곧다. 모서리는 두 변의 직선이 만나는 곳으로 옮기므로 틈은 저절로 메워진다.
      return b == 0 ? Array(a..<n) : Array(a..<n) + Array(0...b)
    }
  }

  static func isStraight(_ samples: [CGPoint], _ side: [Int]) -> Bool {
    guard let first = side.first, let last = side.last else { return false }
    let (a, b) = (samples[first], samples[last])
    let length = distance(a, b)
    let worst = side.reduce(0.0) { max($0, lineDistance(samples[$1], a, b)) }
    return worst <= straightness * length + straightSlack
  }

  /// 모서리를 이웃한 두 변에 맞춘 직선의 만나는 점으로 옮긴다 — 손으로 둥글게 돈 모서리도 반듯한 꼭짓점이 되게.
  /// 두 직선이 거의 나란하거나 만나는 점이 모서리에서 너무 멀면 그 모서리 점을 그대로 쓴다. 열린 획의 양 끝은 그대로다.
  static func refinedCorners(_ samples: [CGPoint], sides: [[Int]], closed: Bool) -> [CGPoint] {
    let lines = sides.map { fitLine(samples, $0) }
    let count = closed ? sides.count : sides.count + 1
    return (0..<count).map { k -> CGPoint in
      if !closed && (k == 0 || k == count - 1) {
        return samples[k == 0 ? sides[0][0] : sides[sides.count - 1].last!]
      }
      let incoming = lines[(k - 1 + sides.count) % sides.count]
      let outgoing = lines[k % sides.count]
      let corner = samples[sides[k % sides.count][0]]
      guard let cross = intersect(incoming, outgoing) else { return corner }
      let reach =
        0.35
        * min(
          sideLength(samples, sides[(k - 1 + sides.count) % sides.count]),
          sideLength(samples, sides[k % sides.count]))
      return distance(cross, corner) <= reach ? cross : corner
    }
  }

  static func sideLength(_ samples: [CGPoint], _ side: [Int]) -> Double {
    distance(samples[side[0]], samples[side[side.count - 1]])
  }

  /// 변 위 점들에 가장 잘 맞는 직선(지나는 점, 방향). 모서리 근처 점은 둥글게 돈 자리라 양 끝 15%는 뺀다.
  static func fitLine(_ samples: [CGPoint], _ side: [Int]) -> (point: CGPoint, direction: CGVector)
  {
    let trim = side.count >= 8 ? side.count * 15 / 100 : 0
    let used = side[trim..<(side.count - trim)].map { samples[$0] }
    let n = Double(used.count)
    let mx = used.reduce(0.0) { $0 + Double($1.x) } / n
    let my = used.reduce(0.0) { $0 + Double($1.y) } / n
    var (sxx, syy, sxy) = (0.0, 0.0, 0.0)
    for p in used {
      let (dx, dy) = (Double(p.x) - mx, Double(p.y) - my)
      sxx += dx * dx
      syy += dy * dy
      sxy += dx * dy
    }
    let angle = 0.5 * atan2(2 * sxy, sxx - syy)
    return (CGPoint(x: mx, y: my), CGVector(dx: cos(angle), dy: sin(angle)))
  }

  static func intersect(
    _ l1: (point: CGPoint, direction: CGVector), _ l2: (point: CGPoint, direction: CGVector)
  ) -> CGPoint? {
    let (d1, d2) = (l1.direction, l2.direction)
    let det = Double(d1.dx * d2.dy - d1.dy * d2.dx)
    // 20°보다 덜 벌어진 두 직선은 만나는 점이 흔들린다.
    guard abs(det) > sin(20 * Double.pi / 180) else { return nil }
    let (wx, wy) = (Double(l2.point.x - l1.point.x), Double(l2.point.y - l1.point.y))
    let t = (wx * Double(d2.dy) - wy * Double(d2.dx)) / det
    return CGPoint(
      x: Double(l1.point.x) + t * Double(d1.dx), y: Double(l1.point.y) + t * Double(d1.dy))
  }

  static func isConvex(_ quad: [CGPoint]) -> Bool {
    guard quad.count == 4 else { return false }
    var sign = 0.0
    for k in 0..<4 {
      let (a, b, c) = (quad[k], quad[(k + 1) % 4], quad[(k + 2) % 4])
      let cross = Double((b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x))
      guard abs(cross) > 1e-9 else { return false }
      if sign == 0 { sign = cross } else if (cross > 0) != (sign > 0) { return false }
    }
    return true
  }

  // MARK: 타원

  /// 점들의 주축(분산이 큰 방향)으로 돌린 뒤 A·u² + B·v² + C·u + D·v = 1을 최소제곱으로 맞춘다.
  static func fitEllipse(_ samples: [CGPoint]) -> DrawnShape? {
    let n = Double(samples.count)
    guard n >= 8 else { return nil }
    let mx = samples.reduce(0.0) { $0 + Double($1.x) } / n
    let my = samples.reduce(0.0) { $0 + Double($1.y) } / n
    var (sxx, syy, sxy) = (0.0, 0.0, 0.0)
    for p in samples {
      let (dx, dy) = (Double(p.x) - mx, Double(p.y) - my)
      sxx += dx * dx
      syy += dy * dy
      sxy += dx * dy
    }
    let angle = 0.5 * atan2(2 * sxy, sxx - syy)
    let (cosA, sinA) = (cos(angle), sin(angle))
    let uv = samples.map { p -> (Double, Double) in
      let (dx, dy) = (Double(p.x) - mx, Double(p.y) - my)
      return (dx * cosA + dy * sinA, -dx * sinA + dy * cosA)
    }
    // 정규 방정식 4×4.
    var m = [[Double]](repeating: [Double](repeating: 0, count: 4), count: 4)
    var r = [Double](repeating: 0, count: 4)
    for (u, v) in uv {
      let row = [u * u, v * v, u, v]
      for i in 0..<4 {
        r[i] += row[i]
        for j in 0..<4 { m[i][j] += row[i] * row[j] }
      }
    }
    guard let x = solve(m, r) else { return nil }
    let (a, b, c, d) = (x[0], x[1], x[2], x[3])
    guard a > 0, b > 0 else { return nil }
    let u0 = -c / (2 * a)
    let v0 = -d / (2 * b)
    let g = 1 + c * c / (4 * a) + d * d / (4 * b)
    guard g > 0 else { return nil }
    var ru = (g / a).squareRoot()
    var rv = (g / b).squareRoot()
    guard ru.isFinite, rv.isFinite, min(ru, rv) / max(ru, rv) >= ellipseMinAspect else {
      return nil
    }
    var total = 0.0
    var worst = 0.0
    for (u, v) in uv {
      let e = abs((pow((u - u0) / ru, 2) + pow((v - v0) / rv, 2)).squareRoot() - 1)
      total += e
      worst = max(worst, e)
    }
    guard total / n <= ellipseMeanError, worst <= ellipseMaxError else { return nil }
    if min(ru, rv) / max(ru, rv) >= circleAspect {
      let mean = (ru + rv) / 2
      (ru, rv) = (mean, mean)
    }
    let center = CGPoint(x: mx + u0 * cosA - v0 * sinA, y: my + u0 * sinA + v0 * cosA)
    return .ellipse(center: center, radii: CGSize(width: ru, height: rv), rotation: angle)
  }

  /// 가우스 소거(부분 피벗). 풀 수 없으면 nil.
  static func solve(_ matrix: [[Double]], _ rhs: [Double]) -> [Double]? {
    var m = matrix
    var r = rhs
    let n = r.count
    for col in 0..<n {
      guard let pivot = (col..<n).max(by: { abs(m[$0][col]) < abs(m[$1][col]) }),
        abs(m[pivot][col]) > 1e-12
      else { return nil }
      m.swapAt(col, pivot)
      r.swapAt(col, pivot)
      for row in (col + 1)..<n {
        let f = m[row][col] / m[col][col]
        for k in col..<n { m[row][k] -= f * m[col][k] }
        r[row] -= f * r[col]
      }
    }
    var x = [Double](repeating: 0, count: n)
    for row in stride(from: n - 1, through: 0, by: -1) {
      var s = r[row]
      for k in (row + 1)..<n { s -= m[row][k] * x[k] }
      x[row] = s / m[row][row]
    }
    return x
  }
}

/// 모양 그리기의 굵기(명세: 그 획의 평균 필압). 그은 길이로 가중한다 — 멈춰 있던 동안 같은 자리에 쌓인 점이 평균을 끌지 않게.
/// 움직인 길이가 없으면 단순 평균, 점이 없으면 1.
public func averagePressure(_ inputs: [StrokeInput]) -> Double {
  guard !inputs.isEmpty else { return 1 }
  var weighted = 0.0
  var length = 0.0
  for (a, b) in zip(inputs, inputs.dropFirst()) {
    let d = Double(hypot(b.location.x - a.location.x, b.location.y - a.location.y))
    weighted += d * (a.pressure + b.pressure) / 2
    length += d
  }
  guard length > 0 else { return inputs.reduce(0) { $0 + $1.pressure } / Double(inputs.count) }
  return weighted / length
}
