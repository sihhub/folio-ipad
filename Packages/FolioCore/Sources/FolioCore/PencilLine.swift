import CoreGraphics
import Foundation

// 명세 「가이드 그림체」의 선: 작화 밑그림처럼 옅은 파랑 색연필, 굵기가 변하고 끝이 가늘어진다.
// 설정화 기초선과 장면 구도 가이드가 같은 표와 같은 획 모양을 쓰도록 여기 한 곳에 둔다.

/// 선 종류 하나의 색·불투명도·굵기.
public struct GuideInk: Sendable, Equatable {
  public var red: Double
  public var green: Double
  public var blue: Double
  public var alpha: Double
  /// 굵기(px). 장면은 긴 변 3840 px, 설정화는 캔버스 그대로가 기준이다 — 두 캔버스에서 몸 크기가 비슷해 같은 값을 쓴다.
  public var width: Double
  /// 점선(머리카락 부피, 가려진 선).
  public var dashed: Bool
  /// 연필처럼 굵기가 변하는 선. 구도선·지평선·바닥은 자로 그은 고른 선이다.
  public var pencil: Bool

  /// 밑그림 연필(옅은 파랑)과 행동선의 빨간 색연필, 구도용 선 색.
  public static let pencilBlue = (0.24, 0.53, 0.88)
  public static let pencilRed = (0.91, 0.36, 0.33)
  static let frameBlue = (0.184, 0.365, 0.541)
  static let floorTeal = (0.153, 0.478, 0.459)

  init(_ c: (Double, Double, Double), _ alpha: Double, _ width: Double, pencil: Bool = true) {
    (red, green, blue) = c
    self.alpha = alpha
    self.width = width
    dashed = false
    self.pencil = pencil
  }

  /// 진하기 순서는 명세 「깔리는 선」을 따른다: 행동선 > 머리 > 몸통·팔다리 > 손발 > 얼굴 세부 > 안쪽 보조선·관절.
  /// 안쪽 보조선은 윤곽보다 옅게, 머리카락 부피는 늘 점선, 가려진 선은 점선으로 옅게.
  public static func of(_ kind: GuideStroke.Kind, isBehind: Bool = false) -> GuideInk {
    var ink: GuideInk
    switch kind {
    case .composition: ink = GuideInk(frameBlue, 0.32, 3, pencil: false)
    case .horizon: ink = GuideInk(frameBlue, 0.7, 6, pencil: false)
    case .floor: ink = GuideInk(floorTeal, 0.4, 3, pencil: false)
    case .actionLine: ink = GuideInk(pencilRed, 0.75, 9)
    case .head: ink = GuideInk(pencilBlue, 0.9, 6)
    case .torso, .limb: ink = GuideInk(pencilBlue, 0.85, 6)
    case .hand, .foot: ink = GuideInk(pencilBlue, 0.82, 3.6)
    case .faceCross: ink = GuideInk(pencilBlue, 0.75, 3.2)
    case .headDetail: ink = GuideInk(pencilBlue, 0.72, 3.2)
    case .construction: ink = GuideInk(pencilBlue, 0.5, 3)
    case .joint: ink = GuideInk(pencilBlue, 0.5, 2.4)
    case .hair:
      ink = GuideInk(pencilBlue, 0.6, 3.2)
      ink.dashed = true
    }
    if isBehind {
      ink.alpha *= 0.32
      ink.dashed = true
    }
    return ink
  }

  /// 점선 한 칸의 길이와 틈(굵기에 비례).
  public var dash: (on: Double, off: Double) { (width * 3.2, width * 2.6) }
}

/// 연필 획 한 줄을 칠할 윤곽(닫힌 다각형). 양 끝이 가늘고(누르기 시작·뗄 때), 길이를 따라 누르는 힘이 조금씩 바뀐다.
/// 닫힌 선은 끝이 없으므로 가늘어지지 않는다. `seed`는 획마다 힘 변화를 달리하려고 쓴다(같은 값이면 같은 모양).
/// 점은 두 번 모서리를 깎아(Chaikin) 부드럽게 한 뒤 쓴다 — 윤곽을 격자에서 찾은 선이라 그대로 두면 각이 보인다.
public func pencilOutline(
  _ raw: [CGPoint], closed: Bool, width: Double, taper: Double = 0.22, wobble: Double = 0.18,
  seed: Int = 0
) -> [CGPoint] {
  let points = smoothCorners(raw, closed: closed)
  guard points.count >= 2 else { return [] }
  var lengths = [0.0]
  for i in 1..<points.count {
    lengths.append(lengths[i - 1] + distance(points[i - 1], points[i]))
  }
  let total =
    lengths[lengths.count - 1] + (closed ? distance(points[points.count - 1], points[0]) : 0)
  guard total > 1e-9 else { return [] }
  let n = points.count
  let phase = Double(seed % 997) * 1.37
  var left: [CGPoint] = []
  var right: [CGPoint] = []
  let order = closed ? Array(0..<n) + [0] : Array(0..<n)
  for (k, i) in order.enumerated() {
    let previous = closed ? points[(i + n - 1) % n] : points[max(i - 1, 0)]
    let next = closed ? points[(i + 1) % n] : points[min(i + 1, n - 1)]
    let tangentLength = max(distance(previous, next), 1e-12)
    let (tx, ty) = ((next.x - previous.x) / tangentLength, (next.y - previous.y) / tangentLength)
    let s = closed && k == order.count - 1 ? total : lengths[i]
    var pressure = 1.0
    if !closed {
      let fromEnd = min(s, total - s) / total / max(taper, 1e-6)
      pressure = 0.18 + 0.82 * min(1, fromEnd).squareRoot()
    }
    pressure *= 1 + wobble * sin(s / 140 + phase) * sin(s / 61 + phase * 1.7)
    let half = width * pressure / 2
    left.append(CGPoint(x: points[i].x - ty * half, y: points[i].y + tx * half))
    right.append(CGPoint(x: points[i].x + ty * half, y: points[i].y - tx * half))
  }
  return left + right.reversed()
}

/// 점선 조각들. 열린 선 하나를 `on`만큼 긋고 `off`만큼 띄우기를 되풀이한다.
public func dashSegments(_ raw: [CGPoint], closed: Bool, on: Double, off: Double) -> [[CGPoint]] {
  var points = smoothCorners(raw, closed: closed)
  if closed, let first = points.first { points.append(first) }
  guard points.count >= 2, on > 0, off >= 0 else { return [] }
  var result: [[CGPoint]] = []
  var current: [CGPoint] = []
  var used = 0.0
  var drawing = true
  for i in 1..<points.count {
    var a = points[i - 1]
    let b = points[i]
    var remaining = distance(a, b)
    while remaining > 0 {
      let limit = (drawing ? on : off) - used
      if remaining < limit {
        if drawing {
          if current.isEmpty { current.append(a) }
          current.append(b)
        }
        used += remaining
        remaining = 0
      } else {
        let t = limit / remaining
        let m = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        if drawing {
          if current.isEmpty { current.append(a) }
          current.append(m)
          result.append(current)
          current = []
        }
        drawing.toggle()
        used = 0
        remaining -= limit
        a = m
      }
    }
  }
  if current.count >= 2 { result.append(current) }
  return result
}

/// 모서리를 두 번 깎는다(Chaikin). 열린 선의 처음과 끝 점은 그대로 남긴다.
func smoothCorners(_ raw: [CGPoint], closed: Bool, iterations: Int = 2) -> [CGPoint] {
  var p = raw
  for _ in 0..<iterations {
    guard p.count >= 3 else { return p }
    let n = p.count
    var q: [CGPoint] = closed ? [] : [p[0]]
    for i in 0..<(closed ? n : n - 1) {
      let (a, b) = (p[i], p[(i + 1) % n])
      q.append(CGPoint(x: a.x * 0.75 + b.x * 0.25, y: a.y * 0.75 + b.y * 0.25))
      q.append(CGPoint(x: a.x * 0.25 + b.x * 0.75, y: a.y * 0.25 + b.y * 0.75))
    }
    if !closed { q.append(p[n - 1]) }
    p = q
  }
  return p
}

private func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
  hypot(a.x - b.x, a.y - b.y)
}
