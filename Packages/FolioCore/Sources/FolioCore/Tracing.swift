import CoreGraphics
import Foundation

// 명세 9단계 「따라 그리기」의 계산: 넣은 그림의 자리(놓기)와 올가미 지우기.

/// 넣은 그림이 캔버스 위에 떠 있는 자리(명세 9단계 「놓기」). 그림 px(위가 0)을 캔버스 px로 옮긴다:
/// 그림 가운데를 `center`에 두고, `scale`배로 키우고, `rotation`만큼 돌린다. `flipped`면 그림 자신의 세로축으로 뒤집어 둔다.
public struct PicturePlacement: Equatable, Sendable {
  /// 그림 픽셀 크기.
  public var pictureSize: CGSize
  /// 그림 가운데가 놓인 캔버스 px.
  public var center: CGPoint
  /// 캔버스 px ÷ 그림 px.
  public var scale: Double
  /// 라디안. 화면(y가 아래로 +)에서 시계 방향이 +.
  public var rotation: Double
  public var flipped: Bool

  /// 그림 긴 변이 캔버스 px로 이 범위 안에 있게 한다 — 너무 작아 손가락으로 다시 잡지 못하거나, 끝없이 커지지 않게.
  public static let longSideRange: ClosedRange<Double> = 16...24000

  public init(
    pictureSize: CGSize, center: CGPoint, scale: Double, rotation: Double = 0,
    flipped: Bool = false
  ) {
    self.pictureSize = pictureSize
    self.center = center
    self.scale = scale
    self.rotation = rotation
    self.flipped = flipped
  }

  /// 처음 자리: `area` 안에 다 들어오는 가장 큰 크기로, 가운데.
  public static func fitting(pictureSize: CGSize, in area: CGRect) -> PicturePlacement {
    let w = max(Double(pictureSize.width), 1)
    let h = max(Double(pictureSize.height), 1)
    let scale = min(Double(area.width) / w, Double(area.height) / h)
    return PicturePlacement(
      pictureSize: pictureSize, center: CGPoint(x: area.midX, y: area.midY),
      scale: scale > 0 && scale.isFinite ? scale : 1)
  }

  /// 처음 자리를 잡는 곳: 칸이 있는 문서(설정화·메카·소품)는 정면 칸, 미술·장면은 캔버스 전체.
  public static func startArea(canvas: CGSize, panelled: Bool) -> CGRect {
    panelled ? Format.panels[0].rect : CGRect(origin: .zero, size: canvas)
  }

  /// 그림 px → 캔버스 px.
  public var transform: CGAffineTransform {
    let s = scale
    let f = flipped ? -1.0 : 1.0
    let (cosR, sinR) = (cos(rotation), sin(rotation))
    let a = cosR * f * s
    let b = sinR * f * s
    let c = -sinR * s
    let d = cosR * s
    let hw = Double(pictureSize.width) / 2
    let hh = Double(pictureSize.height) / 2
    return CGAffineTransform(
      a: a, b: b, c: c, d: d, tx: Double(center.x) - a * hw - c * hh,
      ty: Double(center.y) - b * hw - d * hh)
  }

  /// 그림 네 귀퉁이(그림의 왼쪽 위 · 오른쪽 위 · 오른쪽 아래 · 왼쪽 아래)의 캔버스 px.
  public var corners: [CGPoint] {
    let (w, h) = (pictureSize.width, pictureSize.height)
    let t = transform
    return [
      CGPoint(x: 0, y: 0), CGPoint(x: w, y: 0), CGPoint(x: w, y: h), CGPoint(x: 0, y: h),
    ].map { $0.applying(t) }
  }

  /// CoreGraphics 비트맵(아래가 0, 높이 `canvasHeight`)에 그림을 `CGRect(0, 0, 그림 폭, 그림 높이)`로 그릴 때 걸 변환.
  /// 비트맵의 맨 위 줄이 캔버스 y 0이 되게 위아래를 두 번 뒤집는다 — 그림 쪽 한 번, 캔버스 쪽 한 번.
  public func bitmapTransform(canvasHeight: Double) -> CGAffineTransform {
    let picture = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: pictureSize.height)
    let canvas = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: canvasHeight)
    return picture.concatenating(transform).concatenating(canvas)
  }

  public mutating func move(by delta: CGVector) {
    center.x += delta.dx
    center.y += delta.dy
  }

  /// 두 손가락이 `from`의 두 점에서 `to`의 두 점으로 갔다 — 손가락 아래의 그림 점이 손가락을 따라오게 옮기고 키우고 돌린다.
  /// 크기가 `longSideRange`를 넘으면 그 끝에서 멈추고, 옮기기·돌리기는 두 손가락 가운데를 기준으로 그대로 한다.
  public mutating func follow(from: (CGPoint, CGPoint), to: (CGPoint, CGPoint)) {
    let m0 = CGPoint(x: (from.0.x + from.1.x) / 2, y: (from.0.y + from.1.y) / 2)
    let m1 = CGPoint(x: (to.0.x + to.1.x) / 2, y: (to.0.y + to.1.y) / 2)
    let v0 = CGVector(dx: from.1.x - from.0.x, dy: from.1.y - from.0.y)
    let v1 = CGVector(dx: to.1.x - to.0.x, dy: to.1.y - to.0.y)
    let l0 = hypot(v0.dx, v0.dy)
    let l1 = hypot(v1.dx, v1.dy)
    // 두 손가락이 한 점에 겹치면 크기·방향을 잴 수 없어 옮기기만 한다.
    guard l0 > 1e-6, l1 > 1e-6 else {
      move(by: CGVector(dx: m1.x - m0.x, dy: m1.y - m0.y))
      return
    }
    var factor = l1 / l0
    let side = max(Double(pictureSize.width), Double(pictureSize.height)) * scale
    if side > 0 {
      let range = Self.longSideRange
      factor = min(max(factor, range.lowerBound / side), range.upperBound / side)
    }
    let turn = atan2(v1.dy, v1.dx) - atan2(v0.dy, v0.dx)
    let (cosT, sinT) = (cos(turn), sin(turn))
    let dx = (center.x - m0.x) * factor
    let dy = (center.y - m0.y) * factor
    center = CGPoint(x: m1.x + cosT * dx - sinT * dy, y: m1.y + sinT * dx + cosT * dy)
    scale *= factor
    rotation = Self.normalized(rotation + turn)
  }

  /// 「좌우 뒤집기」: 화면의 세로선(그림 가운데를 지나는)으로 거울에 비춘다. 돌린 그림은 기울기도 거울처럼 반대가 된다.
  public mutating func flipHorizontally() {
    flipped.toggle()
    rotation = Self.normalized(-rotation)
  }

  /// −π < 각 ≤ π.
  static func normalized(_ angle: Double) -> Double {
    var a = angle.truncatingRemainder(dividingBy: 2 * .pi)
    if a <= -.pi { a += 2 * .pi }
    if a > .pi { a -= 2 * .pi }
    return a
  }
}

/// 올가미로 지울 때 지우는 쪽(명세 9단계 「올가미로 지우기」).
public enum LassoSide: Sendable {
  case inside, outside
}

/// 올가미로 지울 양. `alpha`는 0(그대로) ~ 255(다 지움), `rect` 안의 픽셀을 위 행부터 담는다. `rect` 밖은 지우지 않는다.
public struct LassoMask: Equatable, Sendable {
  public let x: Int
  public let y: Int
  public let width: Int
  public let height: Int
  public var alpha: [UInt8]

  /// 캔버스 px 한 칸의 지울 양.
  public func value(x px: Int, y py: Int) -> UInt8 {
    guard px >= x, py >= y, px < x + width, py < y + height else { return 0 }
    return alpha[(py - y) * width + (px - x)]
  }
}

/// 둘러 그린 올가미(캔버스 px). 펜슬 점을 반올림하지 않고 그대로 담고, 마지막 점과 처음 점을 이어 닫힌 모양으로 본다.
/// 안쪽은 0이 아닌 감김 수로 정한다 — 끝에서 처음 점을 조금 지나쳐 겹친 자리도 안쪽이다(홀짝으로 정하면 빈다).
public struct Lasso: Equatable, Sendable {
  public private(set) var points: [CGPoint]

  /// 지울 양을 부드럽게 내리는 폭(px). 가장자리 1~2 px에서 0에서 255로 바뀐다(명세).
  public static let softEdge = 2

  public init(points: [CGPoint] = []) {
    self.points = []
    for p in points { add(p) }
  }

  /// 바로 앞 점과 똑같은 점만 버린다(그 밖의 점은 모두 둔다).
  public mutating func add(_ p: CGPoint) {
    guard p.x.isFinite, p.y.isFinite, points.last != p else { return }
    points.append(p)
  }

  public var bounds: CGRect {
    guard let first = points.first else { return .null }
    var (minX, minY, maxX, maxY) = (first.x, first.y, first.x, first.y)
    for p in points {
      minX = min(minX, p.x)
      minY = min(minY, p.y)
      maxX = max(maxX, p.x)
      maxY = max(maxY, p.y)
    }
    return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
  }

  /// 닫힌 모양의 넓이(px²).
  public var area: Double {
    guard points.count >= 3 else { return 0 }
    var sum = 0.0
    for i in points.indices {
      let a = points[i]
      let b = points[(i + 1) % points.count]
      sum += Double(a.x * b.y - b.x * a.y)
    }
    return abs(sum) / 2
  }

  /// 손을 뗐을 때 닫힌 모양이 되는지 — 점 하나나 선 하나처럼 넓이가 없으면 지울 곳이 없다.
  public var canClose: Bool { points.count >= 3 && area >= 1 }

  /// `p`가 닫힌 모양의 안쪽인지(감김 수 ≠ 0).
  public func contains(_ p: CGPoint) -> Bool {
    guard points.count >= 3 else { return false }
    var winding = 0
    for i in points.indices {
      let a = points[i]
      let b = points[(i + 1) % points.count]
      guard (a.y <= p.y) != (b.y <= p.y) else { continue }
      let x = a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x)
      if x > p.x { winding += b.y > a.y ? 1 : -1 }
    }
    return winding != 0
  }

  /// 그 캔버스에서 지울 양. 안쪽이면 올가미 둘레(가장자리 몫을 더한 것)만, 바깥이면 캔버스 전체를 담는다.
  /// 안쪽을 지우는데 올가미가 캔버스 밖에만 있으면 nil.
  public func eraseMask(canvasWidth: Int, canvasHeight: Int, side: LassoSide) -> LassoMask? {
    guard canClose, canvasWidth > 0, canvasHeight > 0 else { return nil }
    let canvas = CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight)
    let margin = CGFloat(Self.softEdge + 1)
    let region = bounds.insetBy(dx: -margin, dy: -margin).integral.intersection(canvas)
    var inside: LassoMask?
    if !region.isNull, region.width >= 1, region.height >= 1 {
      inside = softInside(
        x: Int(region.minX), y: Int(region.minY), width: Int(region.width),
        height: Int(region.height))
    }
    switch side {
    case .inside:
      return inside
    case .outside:
      var alpha = [UInt8](repeating: 255, count: canvasWidth * canvasHeight)
      if let inside {
        alpha.withUnsafeMutableBufferPointer { out in
          inside.alpha.withUnsafeBufferPointer { src in
            for row in 0..<inside.height {
              let o = (inside.y + row) * canvasWidth + inside.x
              let s = row * inside.width
              for col in 0..<inside.width { out[o + col] = 255 - src[s + col] }
            }
          }
        }
      }
      return LassoMask(x: 0, y: 0, width: canvasWidth, height: canvasHeight, alpha: alpha)
    }
  }

  /// 픽셀 가운데로 안쪽을 가른 뒤(줄마다 감김 수), 가로·세로로 [1 2 1] 흐리게 해서 가장자리를 2 px에 걸쳐 내린다.
  /// 흐리게 하면 안쪽끼리 맞닿는 선(제 몸과 겹친 곳)은 그대로 다 지우고, 안팎이 갈리는 곳만 부드러워진다.
  private func softInside(x rx: Int, y ry: Int, width rw: Int, height rh: Int) -> LassoMask {
    var hard = [UInt8](repeating: 0, count: rw * rh)
    let n = points.count
    var crossings: [(x: Double, dir: Int)] = []
    crossings.reserveCapacity(64)
    hard.withUnsafeMutableBufferPointer { out in
      points.withUnsafeBufferPointer { pts in
        for row in 0..<rh {
          let yc = Double(ry + row) + 0.5
          crossings.removeAll(keepingCapacity: true)
          for i in 0..<n {
            let a = pts[i]
            let b = pts[i + 1 == n ? 0 : i + 1]
            let (ay, by) = (Double(a.y), Double(b.y))
            guard (ay <= yc) != (by <= yc) else { continue }
            let t = (yc - ay) / (by - ay)
            crossings.append((Double(a.x) + t * (Double(b.x) - Double(a.x)), by > ay ? 1 : -1))
          }
          guard crossings.count >= 2 else { continue }
          crossings.sort { $0.x < $1.x }
          var winding = 0
          for k in 0..<(crossings.count - 1) {
            winding += crossings[k].dir
            guard winding != 0 else { continue }
            // 가운데(열 + 0.5)가 [x0, x1)에 드는 열.
            let first = max(Int((crossings[k].x - 0.5 - Double(rx)).rounded(.up)), 0)
            let last = min(Int((crossings[k + 1].x - 0.5 - Double(rx)).rounded(.up)) - 1, rw - 1)
            guard first <= last else { continue }
            let base = row * rw
            for col in first...last { out[base + col] = 255 }
          }
        }
      }
    }
    return LassoMask(x: rx, y: ry, width: rw, height: rh, alpha: Self.blur121(hard, rw, rh))
  }

  /// 가로·세로 [1 2 1] ÷ 4. 끝에서는 끝 픽셀을 늘려 읽는다 — 캔버스 끝까지 두른 올가미가 끝에서 옅어지지 않게.
  static func blur121(_ src: [UInt8], _ w: Int, _ h: Int) -> [UInt8] {
    guard w > 0, h > 0 else { return src }
    var mid = [UInt8](repeating: 0, count: w * h)
    var out = [UInt8](repeating: 0, count: w * h)
    src.withUnsafeBufferPointer { s in
      mid.withUnsafeMutableBufferPointer { m in
        for row in 0..<h {
          let base = row * w
          for col in 0..<w {
            let l = Int(s[base + max(col - 1, 0)])
            let c = Int(s[base + col])
            let r = Int(s[base + min(col + 1, w - 1)])
            m[base + col] = UInt8((l + 2 * c + r + 2) / 4)
          }
        }
      }
    }
    mid.withUnsafeBufferPointer { m in
      out.withUnsafeMutableBufferPointer { o in
        for row in 0..<h {
          let up = max(row - 1, 0) * w
          let base = row * w
          let down = min(row + 1, h - 1) * w
          for col in 0..<w {
            let v = Int(m[up + col]) + 2 * Int(m[base + col]) + Int(m[down + col])
            o[base + col] = UInt8((v + 2) / 4)
          }
        }
      }
    }
    return out
  }
}
