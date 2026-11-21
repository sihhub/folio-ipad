import CoreGraphics
import Foundation

public struct StrokeInput: Sendable, Equatable {
  public var location: CGPoint
  public var pressure: Double

  public init(location: CGPoint, pressure: Double) {
    self.location = location
    self.pressure = pressure
  }
}

public struct Stamp: Sendable, Equatable {
  public var center: CGPoint
  public var diameter: Double
  public var alpha: Double
  /// 끝 모양을 좌우로 뒤집어 찍는다 — 좌우 대칭(명세 10단계)으로 반대쪽에 그린 점. 가져온 끝 모양은 좌우가 다를 수 있다.
  public var flipped = false

  public init(center: CGPoint, diameter: Double, alpha: Double, flipped: Bool = false) {
    self.center = center
    self.diameter = diameter
    self.alpha = alpha
    self.flipped = flipped
  }
}

/// 펜슬 입력 점 사이를 브러시 간격대로 채운다. 좌표는 캔버스 px 실수 그대로 쓴다(명세: 반올림하지 않는다).
public struct StrokeSampler: Sendable {
  public let brush: Brush
  private var last: (point: CGPoint, pressure: Double)?
  private var distanceToNext: Double = 0
  public private(set) var bounds: CGRect = .null

  // 간격이 너무 좁으면 점이 폭증하므로 0.3 px 아래로는 내리지 않는다.
  private static let minimumStep = 0.3

  public init(brush: Brush) {
    self.brush = brush
  }

  public mutating func add(_ input: StrokeInput) -> [Stamp] {
    guard let last else {
      self.last = (input.location, input.pressure)
      distanceToNext = step(input.pressure)
      return [stamp(at: input.location, pressure: input.pressure)]
    }
    // 손떨림 보정: 새 점 쪽으로 일부만 따라간다. 1이어도 멈추지 않게 0.1은 따라간다.
    let follow = 1 - min(max(brush.smoothing, 0), 1) * 0.9
    let target = CGPoint(
      x: last.point.x + (input.location.x - last.point.x) * follow,
      y: last.point.y + (input.location.y - last.point.y) * follow)
    return segment(to: target, pressure: input.pressure)
  }

  /// 손떨림 보정으로 뒤처진 끝을 펜을 뗀 자리까지 잇는다.
  public mutating func finish(at input: StrokeInput?) -> [Stamp] {
    guard let input, last != nil else { return [] }
    return segment(to: input.location, pressure: input.pressure)
  }

  private mutating func segment(to b: CGPoint, pressure pb: Double) -> [Stamp] {
    guard let (a, pa) = last else { return [] }
    let length = hypot(b.x - a.x, b.y - a.y)
    last = (b, pb)
    guard length > 0 else { return [] }
    var stamps: [Stamp] = []
    var traveled = 0.0
    while distanceToNext <= length - traveled {
      traveled += distanceToNext
      let t = traveled / length
      let p = pa + (pb - pa) * t
      stamps.append(
        stamp(at: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), pressure: p))
      distanceToNext = step(p)
    }
    distanceToNext -= length - traveled
    return stamps
  }

  private func step(_ pressure: Double) -> Double {
    max(Self.minimumStep, brush.spacing * brush.diameter(pressure: pressure))
  }

  private mutating func stamp(at point: CGPoint, pressure: Double) -> Stamp {
    let s = Stamp(
      center: point, diameter: brush.diameter(pressure: pressure),
      alpha: brush.stampAlpha(pressure: pressure))
    let r = s.diameter / 2 + 1
    bounds = bounds.union(CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2))
    return s
  }
}
