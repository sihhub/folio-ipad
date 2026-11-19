import CoreGraphics
import Foundation

/// 세계관 가이드를 캔버스 크기 RGBA(미리 곱한 알파)로 굳힌다. 「가이드 그림체」의 옅은 파랑 색연필처럼 —
/// 굵기가 조금씩 흔들리고, 꼭짓점 끝은 가늘게 빠지며 살짝 넘어가고, 종이 결에 걸린 듯 얼룩진다.
/// CPU로 그려서 테스트와 미리보기가 앱과 같은 그림을 낸다.
public enum WorldGuideRaster {
  /// 색연필 색(sRGB).
  public static let color = (r: 0.32, g: 0.54, b: 0.80)

  struct Style {
    /// 3840 px 캔버스에서 가장 가까울 때의 굵기.
    var width: Double
    var alpha: Double
    /// 멀어져도 남는 진하기(0이면 멀면 사라진다).
    var floor: Double
  }

  static func style(_ kind: WorldStroke.Kind) -> Style {
    switch kind {
    case .outline: Style(width: 5.4, alpha: 0.92, floor: 0.22)
    case .contact: Style(width: 4.6, alpha: 0.86, floor: 0.22)
    case .edge: Style(width: 3.8, alpha: 0.74, floor: 0.2)
    case .valley: Style(width: 2.8, alpha: 0.52, floor: 0.18)
    case .horizon: Style(width: 3.4, alpha: 0.72, floor: 1)
    case .grid: Style(width: 2.4, alpha: 0.5, floor: 0)
    case .perspective: Style(width: 1.8, alpha: 0.2, floor: 1)
    }
  }

  /// `scale`만큼 줄인 크기로 그린다(1이면 캔버스 크기). 돌려주는 크기도 함께 준다.
  public static func render(_ guide: WorldGuide, scale: Double = 1) -> (
    rgba: [UInt8], width: Int, height: Int
  ) {
    let w = Int((guide.canvasSize.width * scale).rounded())
    let h = Int((guide.canvasSize.height * scale).rounded())
    guard w > 0, h > 0 else { return ([], 0, 0) }
    var canvas = Coverage(width: w, height: h)
    let unit = max(guide.canvasSize.width, guide.canvasSize.height) / 3840 * scale
    for (index, stroke) in guide.strokes.enumerated() where stroke.points.count >= 2 {
      draw(stroke, seed: index, scale: scale, unit: unit, into: &canvas)
    }
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    let (r, g, b) = (color.r, color.g, color.b)
    for i in 0..<(w * h) {
      let a = Double(min(canvas.values[i], 1))
      guard a > 0 else { continue }
      bytes[i * 4] = UInt8((r * a * 255).rounded())
      bytes[i * 4 + 1] = UInt8((g * a * 255).rounded())
      bytes[i * 4 + 2] = UInt8((b * a * 255).rounded())
      bytes[i * 4 + 3] = UInt8((a * 255).rounded())
    }
    return (bytes, w, h)
  }

  /// 획 하나를 점마다 굵기·진하기가 다른 선분들로 나눠 칠한다. 겹친 곳은 진한 쪽을 남겨(max) 이음매에 점이 맺히지 않는다.
  private static func draw(
    _ stroke: WorldStroke, seed: Int, scale: Double, unit: Double, into canvas: inout Coverage
  ) {
    let style = style(stroke.kind)
    var points = stroke.points.map { CGPoint(x: $0.x * scale, y: $0.y * scale) }
    var strengths = stroke.strengths
    let solid = [WorldStroke.Kind.outline, .edge, .valley, .contact].contains(stroke.kind)
    var startsFree = stroke.startsAtCorner
    var endsFree = stroke.endsAtCorner
    // 꼭짓점 끝은 손으로 그은 모서리처럼 조금 넘겨 긋는다. 짧은 획은 넘기지도 빼지도 않는다 — 물방울처럼 맺힌다.
    let total = polylineLength(points)
    if solid, total > 30 * unit {
      let reach = min(7 * unit, total * 0.04)
      if startsFree {
        points.insert(extend(points[0], from: points[1], by: reach), at: 0)
        strengths.insert(strengths[0], at: 0)
      }
      if endsFree {
        let n = points.count
        points.append(extend(points[n - 1], from: points[n - 2], by: reach))
        strengths.append(strengths[strengths.count - 1])
      }
    } else {
      startsFree = false
      endsFree = false
    }
    var arc = [0.0]
    for i in 1..<points.count { arc.append(arc[i - 1] + distance(points[i - 1], points[i])) }
    let length = arc[arc.count - 1]
    guard length > 0 else { return }
    let taper = min(length * 0.3, 42 * unit)
    let phase = Double(seed % 97) * 13.7
    func shape(_ i: Int) -> (radius: Double, alpha: Double) {
      let s = strengths[min(i, strengths.count - 1)]
      var width = style.width * unit * (0.3 + 0.7 * s)
      var alpha = style.alpha * (style.floor + (1 - style.floor) * s)
      // 색연필 굵기가 천천히 흔들린다.
      width *= 1 + 0.14 * wobble(arc[i] / (70 * unit) + phase)
      var end = 1.0
      if startsFree { end = min(end, smoothstep(0, taper, arc[i])) }
      if endsFree { end = min(end, smoothstep(0, taper, length - arc[i])) }
      width *= 0.35 + 0.65 * end
      alpha *= 0.5 + 0.5 * end
      // 1 px보다 가는 선은 굵기 대신 진하기를 줄인다 — 줄인 미리보기에서도 선이 끊기지 않게.
      if width < 1 {
        alpha *= max(width, 0.15)
        width = 1
      }
      return (width / 2, alpha)
    }
    let shapes = points.indices.map(shape)
    for i in 1..<points.count {
      canvas.segment(
        points[i - 1], points[i], shapes[i - 1], shapes[i], grainScale: max(unit, 0.35))
    }
  }

  private static func extend(_ p: CGPoint, from q: CGPoint, by reach: Double) -> CGPoint {
    let l = distance(p, q)
    guard l > 1e-9 else { return p }
    return CGPoint(x: p.x + (p.x - q.x) / l * reach, y: p.y + (p.y - q.y) / l * reach)
  }

  private static func wobble(_ x: Double) -> Double {
    sin(x) * 0.6 + sin(x * 2.3 + 1.7) * 0.4
  }
}

private func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(b.x - a.x, b.y - a.y) }

private func polylineLength(_ p: [CGPoint]) -> Double {
  zip(p, p.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) }
}

/// 칸마다 선의 진하기(0~1).
private struct Coverage {
  let width: Int
  let height: Int
  var values: [Float]

  init(width: Int, height: Int) {
    self.width = width
    self.height = height
    values = [Float](repeating: 0, count: width * height)
  }

  /// 굵기·진하기가 a에서 b로 곧게 바뀌는 둥근 끝 선분. 길면 잘게 나눠 둘레 상자를 작게 둔다.
  mutating func segment(
    _ a: CGPoint, _ b: CGPoint, _ sa: (radius: Double, alpha: Double),
    _ sb: (radius: Double, alpha: Double), grainScale: Double
  ) {
    let l = hypot(b.x - a.x, b.y - a.y)
    let pieces = max(1, Int((l / 24).rounded(.up)))
    for k in 0..<pieces {
      let t0 = Double(k) / Double(pieces)
      let t1 = Double(k + 1) / Double(pieces)
      let p0 = CGPoint(x: a.x + (b.x - a.x) * t0, y: a.y + (b.y - a.y) * t0)
      let p1 = CGPoint(x: a.x + (b.x - a.x) * t1, y: a.y + (b.y - a.y) * t1)
      let r0 = sa.radius + (sb.radius - sa.radius) * t0
      let r1 = sa.radius + (sb.radius - sa.radius) * t1
      let a0 = sa.alpha + (sb.alpha - sa.alpha) * t0
      let a1 = sa.alpha + (sb.alpha - sa.alpha) * t1
      capsule(p0, p1, r0, r1, a0, a1, grainScale: grainScale)
    }
  }

  private mutating func capsule(
    _ a: CGPoint, _ b: CGPoint, _ ra: Double, _ rb: Double, _ aa: Double, _ ab: Double,
    grainScale: Double
  ) {
    guard aa > 0 || ab > 0 else { return }
    let r = max(ra, rb) + 1
    let minX = max(0, Int((min(a.x, b.x) - r).rounded(.down)))
    let maxX = min(width - 1, Int((max(a.x, b.x) + r).rounded(.up)))
    let minY = max(0, Int((min(a.y, b.y) - r).rounded(.down)))
    let maxY = min(height - 1, Int((max(a.y, b.y) + r).rounded(.up)))
    guard minX <= maxX, minY <= maxY else { return }
    let (dx, dy) = (b.x - a.x, b.y - a.y)
    let ll = max(dx * dx + dy * dy, 1e-12)
    let w = width
    let grain = paperGrain
    values.withUnsafeMutableBufferPointer { v in
      for y in minY...maxY {
        let py = Double(y) + 0.5
        for x in minX...maxX {
          let px = Double(x) + 0.5
          let t = min(max(((px - a.x) * dx + (py - a.y) * dy) / ll, 0), 1)
          let qx = a.x + dx * t - px
          let qy = a.y + dy * t - py
          let d = (qx * qx + qy * qy).squareRoot()
          let radius = ra + (rb - ra) * t
          let cover = min(max(radius - d + 0.5, 0), 1)
          guard cover > 0 else { continue }
          let g = grain.sample(px / grainScale, py / grainScale)
          // 선 가장자리일수록 종이 결이 더 드러난다.
          let edge = radius > 0 ? min(d / radius, 1) : 1
          let tooth = 1 - (0.32 + 0.3 * edge) * (1 - g)
          let value = Float(cover * (aa + (ab - aa) * t) * tooth)
          let i = y * w + x
          if value > v[i] { v[i] = value }
        }
      }
    }
  }
}

/// 종이 결: 칸이 반복되는 값 잡음(두 겹). 값은 0~1.
private struct Grain: Sendable {
  static let size = 128
  let values: [Double]

  init() {
    var rng = SplitMix64(0x5EED_F011)
    let n = Self.size
    let coarse = (0..<(n * n)).map { _ in rng.unit() }
    let fine = (0..<(n * n)).map { _ in rng.unit() }
    var v = [Double](repeating: 0, count: n * n)
    for y in 0..<n {
      for x in 0..<n {
        // 굵은 결은 이웃과 섞어 부드럽게, 고운 결은 그대로.
        var sum = 0.0
        for (ox, oy) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
          sum += coarse[((y + oy) % n) * n + (x + ox) % n]
        }
        v[y * n + x] = 0.6 * sum / 4 + 0.4 * fine[y * n + x]
      }
    }
    let lo = v.min()!
    let hi = v.max()!
    values = v.map { ($0 - lo) / (hi - lo) }
  }

  func sample(_ x: Double, _ y: Double) -> Double {
    let n = Self.size
    let xi = Int(x.rounded(.down)) & (n - 1)
    let yi = Int(y.rounded(.down)) & (n - 1)
    return values[yi * n + xi]
  }
}

private let paperGrain = Grain()
