import CoreGraphics
import Foundation

// 명세 6단계 「구도 읽기」의 직선 찾기. LSD(von Gioi 외, 「LSD: a Line Segment Detector」)를 줄여 옮긴 것이다:
// 밝기 기울기가 같은 방향인 픽셀을 이어 영역을 키우고, 그 영역을 직사각형으로 맞춘 뒤, 우연히 그만큼 줄 맞을 확률(NFA)이
// 낮은 것만 선분으로 남긴다. 붓질·질감처럼 방향이 흩어진 곳은 영역이 자라지 않거나 NFA에서 떨어진다.
// Vision 윤곽을 다각형으로 펴는 방식은 명화에서 건물 선을 거의 못 주워서 바꿨다. 순수 계산이라 맥에서 실제 그림으로 시험한다.

/// 회색조 그림(0~255, 위 행부터).
public struct GrayImage: Sendable {
  public let width: Int
  public let height: Int
  public var pixels: [Float]

  public init(width: Int, height: Int, pixels: [Float]) {
    precondition(pixels.count == width * height)
    self.width = width
    self.height = height
    self.pixels = pixels
  }

  /// 긴 변을 `maxSide`로 줄여(그보다 작으면 그대로) 회색조로 그린다.
  public init?(_ image: CGImage, maxSide: Int) {
    let scale = min(1, Double(maxSide) / Double(max(image.width, image.height, 1)))
    let w = max(1, Int((Double(image.width) * scale).rounded()))
    let h = max(1, Int((Double(image.height) * scale).rounded()))
    var bytes = [UInt8](repeating: 0, count: w * h)
    let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let ctx = CGContext(
          data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return false }
      ctx.interpolationQuality = .high
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
      return true
    }
    guard drawn else { return nil }
    self.init(width: w, height: h, pixels: bytes.map(Float.init))
  }
}

/// 선분 찾기의 값. 기본값은 LSD 논문 값이다.
public struct LineDetectorOptions: Sendable {
  /// 줄 맞춤으로 보는 각도(도).
  public var angleTolerance = 22.5
  /// 밝기 양자화 오차 — 기울기가 이보다 작은 곳은 방향을 믿을 수 없다.
  public var quantization = 2.0
  /// 영역을 맞춘 직사각형 안에서 줄 맞은 픽셀의 최소 비율.
  public var density = 0.7
  /// 이보다 짧은 선분은 버린다(px).
  public var minimumLength = 12.0
  /// 그리기 전에 흐리게 하는 정도(가우스 σ, px). 줄인 그림의 계단과 붓 자국을 누른다.
  public var blur = 0.8

  public init() {}
}

/// 그림에서 곧은 선분을 찾는다. 좌표는 그림 px(왼쪽 위 0, 아래 +), 긴 것부터.
public func detectLineSegments(_ image: GrayImage, options: LineDetectorOptions = .init())
  -> [LineSegment]
{
  let (w, h) = (image.width, image.height)
  guard w >= 3, h >= 3 else { return [] }
  let smooth = gaussianBlur(image, sigma: options.blur)
  let tau = options.angleTolerance * .pi / 180
  let rho = options.quantization / sin(tau)
  // 기울기: 2×2 창(LSD와 같다). 방향은 밝기 경계를 따라가는 선(level line)의 방향.
  let gw = w - 1
  let gh = h - 1
  var magnitude = [Double](repeating: 0, count: gw * gh)
  var angle = [Double](repeating: .nan, count: gw * gh)
  smooth.withUnsafeBufferPointer { px in
    for y in 0..<gh {
      for x in 0..<gw {
        let a = Double(px[y * w + x])
        let b = Double(px[y * w + x + 1])
        let c = Double(px[(y + 1) * w + x])
        let d = Double(px[(y + 1) * w + x + 1])
        let gx = (b + d - a - c) / 2
        let gy = (c + d - a - b) / 2
        let m = (gx * gx + gy * gy).squareRoot()
        let i = y * gw + x
        magnitude[i] = m
        if m > rho { angle[i] = atan2(gx, -gy) }
      }
    }
  }
  // 기울기가 센 픽셀부터 씨앗으로 쓴다(LSD의 대략 정렬: 1024칸 버킷).
  let maxMagnitude = magnitude.max() ?? 0
  guard maxMagnitude > rho else { return [] }
  let bins = 1024
  var buckets = [[Int32]](repeating: [], count: bins)
  for i in 0..<(gw * gh) where !angle[i].isNaN {
    let b = min(bins - 1, Int(magnitude[i] / maxMagnitude * Double(bins - 1)))
    buckets[b].append(Int32(i))
  }
  var used = [Bool](repeating: false, count: gw * gh)
  let logTests = 2.5 * (log10(Double(gw)) + log10(Double(gh)))
  let p = options.angleTolerance / 180
  var segments: [(LineSegment, Double)] = []
  var region: [Int] = []
  region.reserveCapacity(4096)
  // 영역 키우기: 씨앗에서 이웃 8칸 가운데 영역 방향과 허용각 안으로 줄 맞은 픽셀을 붙인다. 붙은 픽셀은 쓴 것으로 둔다.
  func grow(from seed: Int, tolerance: Double) -> Double {
    region.removeAll(keepingCapacity: true)
    region.append(seed)
    used[seed] = true
    var sx = cos(angle[seed])
    var sy = sin(angle[seed])
    var regionAngle = angle[seed]
    var k = 0
    while k < region.count {
      let i = region[k]
      k += 1
      let (x, y) = (i % gw, i / gw)
      for dy in -1...1 {
        let ny = y + dy
        guard ny >= 0, ny < gh else { continue }
        for dx in -1...1 where dx != 0 || dy != 0 {
          let nx = x + dx
          guard nx >= 0, nx < gw else { continue }
          let j = ny * gw + nx
          guard !used[j], !angle[j].isNaN, angleDiff(angle[j], regionAngle) <= tolerance else {
            continue
          }
          used[j] = true
          region.append(j)
          sx += cos(angle[j])
          sy += sin(angle[j])
          regionAngle = atan2(sy, sx)
        }
      }
    }
    return regionAngle
  }
  func release(_ pixels: [Int]) { for i in pixels { used[i] = false } }
  func density(_ rect: Rectangle) -> Double { Double(region.count) / (rect.length * rect.width) }

  for b in stride(from: bins - 1, through: 0, by: -1) {
    for seed32 in buckets[b] {
      let seed = Int(seed32)
      guard !used[seed] else { continue }
      var regionAngle = grow(from: seed, tolerance: tau)
      guard region.count >= 8,
        var rect = fitRectangle(region, width: gw, magnitude: magnitude, angle: regionAngle)
      else { continue }
      // 영역이 직사각형을 고르게 채우지 않으면(모서리를 돌아 번졌거나 굵은 경계) LSD처럼 다듬는다:
      // 씨앗 둘레의 방향 흩어짐으로 허용각을 좁혀 다시 키우고, 그래도 모자라면 씨앗에서 먼 픽셀부터 덜어 낸다.
      if density(rect) < options.density {
        let (cx, cy) = (seed % gw, seed / gw)
        var sum = 0.0
        var squares = 0.0
        var n = 0.0
        for i in region {
          let (x, y) = (i % gw, i / gw)
          guard Double((x - cx) * (x - cx) + (y - cy) * (y - cy)) < rect.width * rect.width else {
            continue
          }
          var d = angle[i] - angle[seed]
          while d > .pi { d -= 2 * .pi }
          while d < -.pi { d += 2 * .pi }
          sum += d
          squares += d * d
          n += 1
        }
        let mean = n > 0 ? sum / n : 0
        let narrowed = n > 0 ? 2 * max(squares / n - mean * mean, 0).squareRoot() : tau
        release(region)
        regionAngle = grow(from: seed, tolerance: min(max(narrowed, 1e-3), tau))
        guard region.count >= 8,
          let regrown = fitRectangle(region, width: gw, magnitude: magnitude, angle: regionAngle)
        else { continue }
        rect = regrown
        var radius = max(
          hypot(rect.a.x - Double(cx), rect.a.y - Double(cy)),
          hypot(rect.b.x - Double(cx), rect.b.y - Double(cy)))
        while density(rect) < options.density, region.count >= 8 {
          radius *= 0.75
          let far = region.filter { i in
            let (x, y) = (Double(i % gw - cx), Double(i / gw - cy))
            return x * x + y * y > radius * radius
          }
          release(far)
          let kept = Set(far)
          region.removeAll { kept.contains($0) }
          guard region.count >= 8,
            let smaller = fitRectangle(region, width: gw, magnitude: magnitude, angle: regionAngle)
          else { break }
          rect = smaller
        }
        guard region.count >= 8, density(rect) >= options.density else { continue }
      }
      guard rect.length >= options.minimumLength else { continue }
      let nfa = logNFA(
        rect, angle: angle, width: gw, height: gh, tau: tau, p: p, logTests: logTests)
      guard nfa < 0 else { continue }
      // 2×2 창의 가운데는 픽셀 사이라 반 칸 옮긴다.
      let a = CGPoint(x: rect.a.x + 0.5, y: rect.a.y + 0.5)
      let c = CGPoint(x: rect.b.x + 0.5, y: rect.b.y + 0.5)
      segments.append((LineSegment(a, c), rect.length))
    }
  }
  return segments.sorted { $0.1 > $1.1 }.map(\.0)
}

/// 두 방향(라디안)의 차, 0~π.
@inline(__always)
private func angleDiff(_ a: Double, _ b: Double) -> Double {
  var d = abs(a - b).truncatingRemainder(dividingBy: 2 * .pi)
  if d > .pi { d = 2 * .pi - d }
  return d
}

private struct Rectangle {
  var a: CGPoint
  var b: CGPoint
  var center: CGPoint
  /// 선 방향의 단위 벡터.
  var dx: Double
  var dy: Double
  var length: Double
  var width: Double
  var angle: Double
}

/// 영역을 기울기 크기로 무게를 둔 2차 모멘트의 주축 방향 직사각형으로 맞춘다(LSD의 region2rect).
private func fitRectangle(_ region: [Int], width gw: Int, magnitude: [Double], angle: Double)
  -> Rectangle?
{
  var sum = 0.0
  var cx = 0.0
  var cy = 0.0
  for i in region {
    let m = magnitude[i]
    cx += Double(i % gw) * m
    cy += Double(i / gw) * m
    sum += m
  }
  guard sum > 0 else { return nil }
  cx /= sum
  cy /= sum
  var ixx = 0.0
  var iyy = 0.0
  var ixy = 0.0
  for i in region {
    let m = magnitude[i]
    let (x, y) = (Double(i % gw) - cx, Double(i / gw) - cy)
    ixx += m * y * y
    iyy += m * x * x
    ixy -= m * x * y
  }
  ixx /= sum
  iyy /= sum
  ixy /= sum
  // 가장 작은 고윳값의 고유벡터가 선 방향이다.
  let lambda = 0.5 * (ixx + iyy - ((ixx - iyy) * (ixx - iyy) + 4 * ixy * ixy).squareRoot())
  var theta =
    abs(ixx) > abs(iyy) ? atan2(lambda - ixx, ixy) : atan2(ixy, lambda - iyy)
  // 영역 방향과 반대면 뒤집어 극성을 지킨다.
  if angleDiff(theta, angle) > .pi / 2 { theta += .pi }
  let (dx, dy) = (cos(theta), sin(theta))
  var lMin = 0.0
  var lMax = 0.0
  var wMin = 0.0
  var wMax = 0.0
  for i in region {
    let (x, y) = (Double(i % gw) - cx, Double(i / gw) - cy)
    let l = x * dx + y * dy
    let wv = -x * dy + y * dx
    lMin = min(lMin, l)
    lMax = max(lMax, l)
    wMin = min(wMin, wv)
    wMax = max(wMax, wv)
  }
  let a = CGPoint(x: cx + lMin * dx, y: cy + lMin * dy)
  let b = CGPoint(x: cx + lMax * dx, y: cy + lMax * dy)
  return Rectangle(
    a: a, b: b, center: CGPoint(x: cx, y: cy), dx: dx, dy: dy, length: lMax - lMin,
    width: max(wMax - wMin, 1), angle: theta)
}

/// 직사각형 안 픽셀 n개 가운데 k개가 줄 맞았을 때 log10(NFA). 0보다 작으면 우연으로 보기 어렵다(ε = 1).
private func logNFA(
  _ rect: Rectangle, angle: [Double], width gw: Int, height gh: Int, tau: Double, p: Double,
  logTests: Double
) -> Double {
  let halfL = rect.length / 2 + 0.5
  let halfW = rect.width / 2 + 0.5
  let mid = CGPoint(x: (rect.a.x + rect.b.x) / 2, y: (rect.a.y + rect.b.y) / 2)
  let reach = halfL + halfW
  let x0 = max(0, Int((mid.x - reach).rounded(.down)))
  let x1 = min(gw - 1, Int((mid.x + reach).rounded(.up)))
  let y0 = max(0, Int((mid.y - reach).rounded(.down)))
  let y1 = min(gh - 1, Int((mid.y + reach).rounded(.up)))
  guard x0 <= x1, y0 <= y1 else { return .infinity }
  var n = 0
  var k = 0
  for y in y0...y1 {
    for x in x0...x1 {
      let (rx, ry) = (Double(x) - mid.x, Double(y) - mid.y)
      guard abs(rx * rect.dx + ry * rect.dy) <= halfL, abs(-rx * rect.dy + ry * rect.dx) <= halfW
      else { continue }
      n += 1
      let a = angle[y * gw + x]
      if !a.isNaN, angleDiff(a, rect.angle) <= tau { k += 1 }
    }
  }
  guard n > 0 else { return .infinity }
  return logTests + logBinomialTail(n: n, k: k, p: p)
}

/// log10 P(X ≥ k), X ~ 이항(n, p). 첫 항부터 더하다 남은 항이 무시할 만해지면 멈춘다.
func logBinomialTail(n: Int, k: Int, p: Double) -> Double {
  guard k > 0 else { return 0 }
  guard k <= n else { return -.infinity }
  let (nd, q) = (Double(n), 1 - p)
  func logTerm(_ i: Int) -> Double {
    let id = Double(i)
    return lgamma(nd + 1) - lgamma(id + 1) - lgamma(nd - id + 1) + id * log(p) + (nd - id) * log(q)
  }
  let first = logTerm(k)
  var sum = 1.0
  var term = 1.0
  var i = k
  while i < n {
    // 다음 항 ÷ 이번 항 = (n − i)/(i + 1) · p/q
    term *= Double(n - i) / Double(i + 1) * (p / q)
    sum += term
    i += 1
    if term < sum * 1e-12 { break }
  }
  return (first + log(sum)) / log(10)
}

/// 분리 가능한 가우스 흐림(가장자리는 끝값을 늘인다).
func gaussianBlur(_ image: GrayImage, sigma: Double) -> [Float] {
  let (w, h) = (image.width, image.height)
  guard sigma > 0 else { return image.pixels }
  let radius = max(1, Int((sigma * 3).rounded(.up)))
  var kernel = (-radius...radius).map { Float(exp(-Double($0 * $0) / (2 * sigma * sigma))) }
  let total = kernel.reduce(0, +)
  kernel = kernel.map { $0 / total }
  var temp = [Float](repeating: 0, count: w * h)
  var out = [Float](repeating: 0, count: w * h)
  image.pixels.withUnsafeBufferPointer { src in
    temp.withUnsafeMutableBufferPointer { dst in
      for y in 0..<h {
        for x in 0..<w {
          var v: Float = 0
          for (k, weight) in kernel.enumerated() {
            let sx = min(max(x + k - radius, 0), w - 1)
            v += src[y * w + sx] * weight
          }
          dst[y * w + x] = v
        }
      }
    }
  }
  temp.withUnsafeBufferPointer { src in
    out.withUnsafeMutableBufferPointer { dst in
      for y in 0..<h {
        for x in 0..<w {
          var v: Float = 0
          for (k, weight) in kernel.enumerated() {
            let sy = min(max(y + k - radius, 0), h - 1)
            v += src[sy * w + x] * weight
          }
          dst[y * w + x] = v
        }
      }
    }
  }
  return out
}

/// 곡선을 잘게 끊은 조각을 뺀다. 끝이 맞닿은(`gap` px 안) 두 선분의 방향이 3°~20° 꺾이면 둘 다 곡선(아치·물결·옷 주름)의
/// 조각으로 본다 — 이런 조각은 곡선 바깥의 한 점으로 모이는 것처럼 보여 가짜 소실점을 만든다. 곧은 선이 끊긴 것(꺾임 3° 안)과
/// 모서리(20° 넘게 꺾임 — 바닥 무늬처럼 원근선이 가로선과 만나는 곳)는 남긴다.
public func removingCurvePieces(_ segments: [LineSegment], gap: Double = 3) -> [LineSegment] {
  let n = segments.count
  guard n >= 2 else { return segments }
  var curved = [Bool](repeating: false, count: n)
  let angles = segments.map { atan2($0.b.y - $0.a.y, $0.b.x - $0.a.x) }
  // 끝점을 격자 칸에 넣어 가까운 끝점만 견준다.
  let cell = max(gap, 1)
  var grid: [Int: [(index: Int, point: CGPoint)]] = [:]
  func key(_ p: CGPoint) -> Int {
    Int((p.x / cell).rounded(.down)) &* 73_856_093 ^ Int((p.y / cell).rounded(.down)) &* 19_349_663
  }
  for (i, s) in segments.enumerated() {
    for p in [s.a, s.b] { grid[key(p), default: []].append((i, p)) }
  }
  for (i, s) in segments.enumerated() {
    for p in [s.a, s.b] {
      let (cx, cy) = (Int((p.x / cell).rounded(.down)), Int((p.y / cell).rounded(.down)))
      for dx in -1...1 {
        for dy in -1...1 {
          let k = (cx + dx) &* 73_856_093 ^ (cy + dy) &* 19_349_663
          for other in grid[k] ?? [] where other.index != i {
            guard hypot(other.point.x - p.x, other.point.y - p.y) <= gap else { continue }
            var d = abs(angles[i] - angles[other.index]).truncatingRemainder(dividingBy: .pi)
            if d > .pi / 2 { d = .pi - d }
            let degrees = d * 180 / .pi
            if degrees > 3, degrees < 20 {
              curved[i] = true
              curved[other.index] = true
            }
          }
        }
      }
    }
  }
  return segments.enumerated().filter { !curved[$0.offset] }.map(\.element)
}
