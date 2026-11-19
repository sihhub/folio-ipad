import CoreGraphics
import Foundation

// 명세 5단계 「원근 격자」: 기본 세계를 고르지 않은 세계관 스케치(빈 캔버스, 참고 그림에서 시작한 것)에 까는 2D 원근 가이드.
// 형식은 앱 내부용이라 약속에 들지 않는다.

/// 1·2·3점 투시 격자. 자리는 모두 캔버스 폭·높이에 대한 비율(왼쪽 위 0)이다.
public struct PerspectiveGrid: Codable, Equatable, Sendable {
  public enum Kind: String, CaseIterable, Codable, Sendable {
    case one, two, three

    public var label: String {
      switch self {
      case .one: "1점"
      case .two: "2점"
      case .three: "3점"
      }
    }
  }

  public var kind: Kind
  /// 지평선(눈높이). 가로 소실점은 모두 이 위에 있다.
  public var horizon: HorizonLine
  /// 지평선 위 소실점의 가로 자리(캔버스 폭 비율, 캔버스 밖일 수 있다). 1점은 `left`만, 2·3점은 둘 다 쓴다.
  public var left: Double
  public var right: Double
  /// 3점 투시의 세로 소실점. 위(올려다봄)나 아래(내려다봄)에 둔다.
  public var vertical: CGPoint
  /// 소실점마다 원근선 수.
  public var density: Int
  /// 근경·중경·원경 띠.
  public var showsDepthBands: Bool
  public var isVisible: Bool

  public static let densityRange = 8...48
  public static let defaultDensity = 20

  public init(
    kind: Kind, horizon: HorizonLine, left: Double, right: Double,
    vertical: CGPoint = CGPoint(x: 0.5, y: 3), density: Int = defaultDensity,
    showsDepthBands: Bool = true, isVisible: Bool = true
  ) {
    self.kind = kind
    self.horizon = horizon
    self.left = left
    self.right = right
    self.vertical = vertical
    self.density = min(max(density, Self.densityRange.lowerBound), Self.densityRange.upperBound)
    self.showsDepthBands = showsDepthBands
    self.isVisible = isVisible
  }

  /// 처음 까는 격자: 사람 눈높이쯤(위에서 45%)의 지평선과 캔버스 양옆 밖의 두 소실점 — 건물 모퉁이를 보는 흔한 2점 투시.
  public static let standard = PerspectiveGrid(
    kind: .two, horizon: HorizonLine(height: 0.45), left: -0.35, right: 1.35)

  /// 종류를 바꾼다. 1점으로 가면 하나뿐인 소실점을 두 점의 가운데에, 1점에서 2점으로 가면 그 점 양옆에 둔다.
  public mutating func setKind(_ kind: Kind) {
    guard kind != self.kind else { return }
    if kind == .one, self.kind != .one {
      left = (left + right) / 2
    } else if self.kind == .one, kind != .one {
      let center = left
      left = center - 0.85
      right = center + 0.85
    }
    self.kind = kind
  }

  /// 지평선 위 소실점들과(3점이면) 세로 소실점(캔버스 비율). `aspect`는 캔버스 가로 ÷ 세로.
  public func horizontalPoints(aspect: Double) -> [CGPoint] {
    let xs = kind == .one ? [left] : [left, right]
    return xs.map { CGPoint(x: $0, y: horizon.height(at: $0, aspect: aspect)) }
  }

  public func vanishingPoints(aspect: Double) -> [CGPoint] {
    horizontalPoints(aspect: aspect) + (kind == .three ? [vertical] : [])
  }
}

extension PerspectiveGrid {
  /// 읽은 구도로 만든 격자: 셀 수 있는 가로 소실점이 하나면 1점, 둘 넘으면 2점(가장 강한 둘), 세로 소실점까지 있으면 3점.
  /// 참고 그림이 캔버스를 덮게 놓인 자리(`ReferenceFrame`)로 옮긴다. 가로 소실점이 없으면 nil — 처음 격자를 그대로 쓰고,
  /// 그렇다는 것은 화면이 알린다(읽은 것처럼 꾸미지 않는다).
  public init?(reading c: ReadComposition, canvas: FrameAspect) {
    let (w, h) = canvas.canvasSize
    let size = CGSize(width: w, height: h)
    let frame = ReferenceFrame(aspect: c.aspect, canvas: size)
    func toCanvas(_ p: CGPoint) -> CGPoint {
      let q = frame.point(p)
      return CGPoint(x: q.x / size.width, y: q.y / size.height)
    }
    let counted = c.countedVanishingPoints
    let horizontals = counted.filter { $0.role == .horizontal }.map { toCanvas($0.position) }
    guard let first = horizontals.first else { return nil }
    let aspect = size.width / size.height
    let tilt = c.horizon?.tilt ?? 0
    // 지평선은 첫 소실점을 지나게 맞춘다 — 읽은 지평선이 소실점에서 조금 떠 있어도 격자의 원근선이 한 점으로 모이게.
    func height(through p: CGPoint) -> Double {
      p.y - (p.x - 0.5) * aspect * tan(tilt * .pi / 180)
    }
    let horizon = HorizonLine(height: height(through: first), tilt: tilt)
    let kind: Kind
    var (left, right) = (first.x, first.x)
    if horizontals.count >= 2 {
      kind = .two
      (left, right) = (min(first.x, horizontals[1].x), max(first.x, horizontals[1].x))
    } else {
      kind = .one
    }
    var grid = PerspectiveGrid(kind: kind, horizon: horizon, left: left, right: right)
    if kind == .two, let up = counted.first(where: { $0.role == .vertical }) {
      grid.kind = .three
      grid.vertical = toCanvas(up.position)
    }
    self = grid
  }
}

/// 격자의 한 획. 좌표는 캔버스 px.
public struct PerspectiveStroke: Equatable, Sendable {
  public enum Kind: Sendable, Equatable {
    /// 지평선 — 구조선이라 원근선보다 진하다.
    case horizon
    /// 소실점에서 퍼지는 원근선·세로선·깊이 가로선.
    case ray
    /// 근경·중경·원경 경계(점선).
    case band
    /// 캔버스 안 소실점 표시.
    case marker
  }

  public var kind: Kind
  public var points: [CGPoint]

  public init(kind: Kind, points: [CGPoint]) {
    self.kind = kind
    self.points = points
  }

  /// 명세 「가이드 그림체」의 옅은 파랑 색연필 느낌. 원근선은 구조선보다 옅게 긋는다.
  public var ink: GuideInk {
    switch kind {
    case .horizon: return GuideInk(GuideInk.pencilBlue, 0.75, 4.5, pencil: false)
    case .ray: return GuideInk(GuideInk.pencilBlue, 0.22, 2, pencil: false)
    case .band:
      var ink = GuideInk(GuideInk.pencilBlue, 0.45, 2.5, pencil: false)
      ink.dashed = true
      return ink
    case .marker: return GuideInk(GuideInk.pencilBlue, 0.8, 4, pencil: false)
    }
  }
}

/// 근경·중경·원경 띠의 경계: 지평선에서 캔버스 아래 끝까지를 깊이로 나눈 자리(지평선에서 잰 몫). 바닥은 멀수록 지평선에
/// 바짝 붙으므로 원경은 지평선 바로 아래 좁은 띠다.
public let depthBandStops: [(label: String, fraction: Double)] = [
  ("원경", 0.12), ("중경", 0.4),
]

extension PerspectiveGrid {
  /// 캔버스에 긋는다. 지평선·원근선은 캔버스 안만 남긴다.
  public func strokes(canvasSize size: CGSize) -> [PerspectiveStroke] {
    guard isVisible, size.width > 0, size.height > 0 else { return [] }
    let canvas = CGRect(origin: .zero, size: size)
    let aspect = size.width / size.height
    func px(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }
    let r = horizon.tilt * .pi / 180
    let along = CGPoint(x: cos(r), y: sin(r))
    let down = CGPoint(x: -sin(r), y: cos(r))
    let center = px(CGPoint(x: 0.5, y: horizon.height))
    let reach = hypot(size.width, size.height) * 4
    func clipped(_ a: CGPoint, _ b: CGPoint) -> [CGPoint]? {
      guard let (t0, t1) = rectInterval(a, b, canvas), t1 > t0 else { return nil }
      return [lerp2(a, b, t0), lerp2(a, b, t1)]
    }
    func line(through p: CGPoint, direction d: CGPoint) -> [CGPoint]? {
      clipped(
        CGPoint(x: p.x - d.x * reach, y: p.y - d.y * reach),
        CGPoint(x: p.x + d.x * reach, y: p.y + d.y * reach))
    }
    var strokes: [PerspectiveStroke] = []
    let points = horizontalPoints(aspect: aspect).map(px)
    for v in points {
      strokes += fan(from: v, count: density, in: canvas).map {
        PerspectiveStroke(kind: .ray, points: $0)
      }
    }
    switch kind {
    case .one:
      // 1점: 정면 벽의 세로선과, 바닥·천장에서 같은 깊이 간격으로 놓인 가로선(지평선에서 멀어질수록 넓어진다).
      strokes += evenVerticals(count: max(4, density / 2), down: down, in: canvas).map {
        PerspectiveStroke(kind: .ray, points: $0)
      }
      let below = max(0, (canvas.maxY - center.y))
      let above = max(0, (center.y - canvas.minY))
      for k in 1...max(2, density / 3) {
        let step = 1 / Double(k)
        for (span, sign) in [(below, 1.0), (above, -1.0)] where span > 0 {
          let p = CGPoint(
            x: center.x + down.x * span * step * sign, y: center.y + down.y * span * step * sign)
          if let l = line(through: p, direction: along) {
            strokes.append(PerspectiveStroke(kind: .ray, points: l))
          }
        }
      }
    case .two:
      strokes += evenVerticals(count: max(4, density / 2), down: down, in: canvas).map {
        PerspectiveStroke(kind: .ray, points: $0)
      }
    case .three:
      strokes += fan(from: px(vertical), count: density, in: canvas).map {
        PerspectiveStroke(kind: .ray, points: $0)
      }
      if canvas.contains(px(vertical)) { strokes += marker(px(vertical), size: size) }
    }
    for v in points where canvas.contains(v) { strokes += marker(v, size: size) }
    if showsDepthBands {
      let bottom = canvas.maxY
      // 지평선이 캔버스 아래로 내려가면(올려다본 그림) 바닥이 보이지 않아 띠가 없다.
      let span = bottom - center.y
      if span > 0 {
        for stop in depthBandStops {
          let p = CGPoint(
            x: center.x + down.x * span * stop.fraction, y: center.y + down.y * span * stop.fraction
          )
          if let l = line(through: p, direction: along) {
            strokes.append(PerspectiveStroke(kind: .band, points: l))
          }
        }
      }
    }
    if let l = line(through: center, direction: along) {
      strokes.append(PerspectiveStroke(kind: .horizon, points: l))
    }
    return strokes
  }

  /// 근경·중경·원경 이름을 붙일 자리(캔버스 px): 각 띠의 가운데, 캔버스 왼쪽 가장자리 가까이. 띠가 없으면 빈 배열.
  public func depthBandLabels(canvasSize size: CGSize) -> [(label: String, point: CGPoint)] {
    guard isVisible, showsDepthBands, size.height > 0 else { return [] }
    let horizonY = horizon.height(at: 0.04, aspect: size.width / size.height) * size.height
    let span = size.height - horizonY
    guard span > 0 else { return [] }
    let fractions = [0.0] + depthBandStops.map(\.fraction) + [1.0]
    let labels = ["원경", "중경", "근경"]
    return labels.enumerated().compactMap { i, label in
      let mid = horizonY + span * (fractions[i] + fractions[i + 1]) / 2
      guard mid > 0, mid < size.height else { return nil }
      return (label, CGPoint(x: size.width * 0.02, y: mid))
    }
  }
}

/// 소실점에서 캔버스로 퍼지는 원근선 `count`개. 소실점이 캔버스 밖이면 먼 쪽 캔버스를 가로지르는 기준선 위에 같은 간격으로
/// 점을 찍고 그 점들을 지나게 긋는다 — 각도로 고르게 나누면 먼 쪽이 성기고 가까운 쪽이 빽빽해서 바닥 격자처럼 보이지 않는다.
/// 캔버스 안이면 둘레를 고르게 나눈다.
func fan(from v: CGPoint, count: Int, in canvas: CGRect) -> [[CGPoint]] {
  guard count > 0 else { return [] }
  let corners = [
    CGPoint(x: canvas.minX, y: canvas.minY), CGPoint(x: canvas.maxX, y: canvas.minY),
    CGPoint(x: canvas.maxX, y: canvas.maxY), CGPoint(x: canvas.minX, y: canvas.maxY),
  ]
  let reach = (corners.map { hypot($0.x - v.x, $0.y - v.y) }.max() ?? 1) * 1.05
  var targets: [CGPoint] = []
  if canvas.contains(v) {
    targets = (0..<(count * 2)).map { i in
      let a = Double(i) / Double(count * 2) * 2 * .pi
      return CGPoint(x: v.x + cos(a) * reach, y: v.y + sin(a) * reach)
    }
  } else {
    let toCenter = atan2(canvas.midY - v.y, canvas.midX - v.x)
    let u = CGPoint(x: cos(toCenter), y: sin(toCenter))
    let n = CGPoint(x: -u.y, y: u.x)
    // 기준선: 소실점에서 가장 먼 모서리까지의 깊이에 놓인, 가운데 방향에 수직인 선.
    let depth = corners.map { ($0.x - v.x) * u.x + ($0.y - v.y) * u.y }.max() ?? 1
    let offsets = corners.map { c -> Double in
      let along = (c.x - v.x) * u.x + (c.y - v.y) * u.y
      let side = (c.x - v.x) * n.x + (c.y - v.y) * n.y
      return along > 1e-9 ? side * depth / along : side.sign == .minus ? -1e9 : 1e9
    }
    let (lo, hi) = (max(offsets.min() ?? 0, -depth * 50), min(offsets.max() ?? 0, depth * 50))
    targets = (0..<count).map { i in
      let t = lo + (hi - lo) * (Double(i) + 0.5) / Double(count)
      return CGPoint(x: v.x + u.x * depth + n.x * t, y: v.y + u.y * depth + n.y * t)
    }
  }
  return targets.compactMap { target in
    let d = hypot(target.x - v.x, target.y - v.y)
    guard d > 1e-9 else { return nil }
    let end = CGPoint(x: v.x + (target.x - v.x) / d * reach, y: v.y + (target.y - v.y) / d * reach)
    guard let (t0, t1) = rectInterval(v, end, canvas), t1 > t0 else { return nil }
    return [lerp2(v, end, t0), lerp2(v, end, t1)]
  }
}

/// 지평선에 직각인 세로선(지평선이 기울면 함께 기운다)을 캔버스 너비에 고르게.
private func evenVerticals(count: Int, down: CGPoint, in canvas: CGRect) -> [[CGPoint]] {
  let reach = hypot(canvas.width, canvas.height) * 2
  return (0..<count).compactMap { i in
    let x = canvas.minX + canvas.width * (Double(i) + 0.5) / Double(count)
    let p = CGPoint(x: x, y: canvas.midY)
    let a = CGPoint(x: p.x - down.x * reach, y: p.y - down.y * reach)
    let b = CGPoint(x: p.x + down.x * reach, y: p.y + down.y * reach)
    guard let (t0, t1) = rectInterval(a, b, canvas), t1 > t0 else { return nil }
    return [lerp2(a, b, t0), lerp2(a, b, t1)]
  }
}

private func marker(_ p: CGPoint, size: CGSize) -> [PerspectiveStroke] {
  let r = max(size.width, size.height) * 0.01
  return [
    PerspectiveStroke(
      kind: .marker, points: [CGPoint(x: p.x - r, y: p.y), CGPoint(x: p.x + r, y: p.y)]),
    PerspectiveStroke(
      kind: .marker, points: [CGPoint(x: p.x, y: p.y - r), CGPoint(x: p.x, y: p.y + r)]),
  ]
}
