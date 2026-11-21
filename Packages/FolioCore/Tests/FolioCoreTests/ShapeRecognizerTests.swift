import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

/// 손으로 그은 것처럼: 정해 둔 길을 따라 촘촘히 찍고, 천천히 흔들리는 떨림과 작은 잡음을 얹는다. 늘 같은 값(정해 둔 씨앗).
private struct Hand {
  var state: UInt64

  init(seed: UInt64) { state = seed }

  mutating func next() -> Double {
    // SplitMix64
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    z ^= z >> 31
    return Double(z >> 11) / Double(1 << 53) * 2 - 1
  }

  /// `path`의 꼭짓점을 차례로 이으며 `spacing` px마다 점을 찍는다. `wobble`은 길게 흔들리는 떨림(px), `jitter`는 점마다의 잡음.
  mutating func stroke(_ path: [CGPoint], spacing: Double = 3, wobble: Double, jitter: Double = 0.4)
    -> [CGPoint]
  {
    var out: [CGPoint] = []
    var phase = (next() + 1) * 3
    for (a, b) in zip(path, path.dropFirst()) {
      let d = Double(hypot(b.x - a.x, b.y - a.y))
      let n = max(Int(d / spacing), 1)
      let (nx, ny) = (-Double(b.y - a.y) / max(d, 1e-9), Double(b.x - a.x) / max(d, 1e-9))
      for i in 0..<n {
        let t = Double(i) / Double(n)
        phase += spacing / 90
        let off = wobble * sin(phase) + jitter * next()
        out.append(
          CGPoint(
            x: Double(a.x) + Double(b.x - a.x) * t + nx * off + jitter * next(),
            y: Double(a.y) + Double(b.y - a.y) * t + ny * off + jitter * next()))
      }
    }
    if let last = path.last { out.append(last) }
    return out
  }
}

private func ellipsePath(
  center: CGPoint, a: Double, b: Double, rotation: Double, from start: Double = 0,
  turns: Double = 1, count: Int = 160
) -> [CGPoint] {
  (0...count).map { i in
    let t = start + Double(i) / Double(count) * 2 * .pi * turns
    let (u, v) = (a * cos(t), b * sin(t))
    return CGPoint(
      x: Double(center.x) + u * cos(rotation) - v * sin(rotation),
      y: Double(center.y) + u * sin(rotation) + v * cos(rotation))
  }
}

private func near(_ a: CGPoint, _ b: CGPoint, _ tolerance: Double) -> Bool {
  hypot(a.x - b.x, a.y - b.y) <= tolerance
}

@Suite("모양 그리기 — 알아보기")
struct ShapeRecognizerTests {
  @Test func 거의_곧게_그은_획은_직선이_되고_끝점은_그은_자리다() {
    var hand = Hand(seed: 1)
    let points = hand.stroke(
      [CGPoint(x: 300, y: 400), CGPoint(x: 1400, y: 760)], wobble: 9, jitter: 0.6)
    guard case .line(let a, let b) = ShapeRecognizer.recognize(points) else {
      Issue.record("직선이 아님: \(String(describing: ShapeRecognizer.recognize(points)))")
      return
    }
    #expect(a == points[0])
    #expect(b == points[points.count - 1])
  }

  @Test func 펜슬을_멈추고_있던_끝의_떨림은_직선을_흐트러뜨리지_않는다() {
    var hand = Hand(seed: 2)
    var points = hand.stroke([CGPoint(x: 100, y: 100), CGPoint(x: 700, y: 120)], wobble: 4)
    let end = points[points.count - 1]
    // 멈춘 0.5초 동안 같은 자리 둘레로 1 px쯤 흔들린 점들.
    for _ in 0..<40 {
      points.append(
        CGPoint(x: Double(end.x) + hand.next() * 0.8, y: Double(end.y) + hand.next() * 0.8))
    }
    guard case .line = ShapeRecognizer.recognize(points) else {
      Issue.record("직선이 아님")
      return
    }
  }

  @Test func 모서리가_있는_열린_획은_꺾은선이다() {
    var hand = Hand(seed: 3)
    let corners = [
      CGPoint(x: 200, y: 900), CGPoint(x: 600, y: 300), CGPoint(x: 1000, y: 880),
      CGPoint(x: 1500, y: 420),
    ]
    let points = hand.stroke(corners, wobble: 6)
    guard case .polyline(let vertices) = ShapeRecognizer.recognize(points) else {
      Issue.record("꺾은선이 아님: \(String(describing: ShapeRecognizer.recognize(points)))")
      return
    }
    #expect(vertices.count == 4)
    #expect(vertices.first == points.first)
    #expect(vertices.last == points.last)
    // 가운데 모서리는 두 변에 맞춘 직선이 만나는 곳이라 그은 꼭짓점 가까이에 온다.
    #expect(near(vertices[1], corners[1], 14))
    #expect(near(vertices[2], corners[2], 14))
  }

  @Test func ㄱ자_한_번_꺾인_획도_꺾은선이다() {
    var hand = Hand(seed: 4)
    let points = hand.stroke(
      [CGPoint(x: 100, y: 100), CGPoint(x: 900, y: 100), CGPoint(x: 900, y: 700)], wobble: 5)
    guard case .polyline(let vertices) = ShapeRecognizer.recognize(points) else {
      Issue.record("꺾은선이 아님")
      return
    }
    #expect(vertices.count == 3)
    #expect(near(vertices[1], CGPoint(x: 900, y: 100), 12))
  }

  @Test func 모서리_넷인_닫힌_획은_사각형이다() {
    var hand = Hand(seed: 5)
    let box = [
      CGPoint(x: 400, y: 300), CGPoint(x: 1400, y: 300), CGPoint(x: 1400, y: 1000),
      CGPoint(x: 400, y: 1000), CGPoint(x: 400, y: 300),
    ]
    let points = hand.stroke(box, wobble: 8)
    guard case .quad(let quad) = ShapeRecognizer.recognize(points) else {
      Issue.record("사각형이 아님: \(String(describing: ShapeRecognizer.recognize(points)))")
      return
    }
    #expect(quad.count == 4)
    for corner in box.dropLast() {
      #expect(quad.contains { near($0, corner, 16) }, "모서리 \(corner)")
    }
  }

  @Test func 원근으로_기운_사각형은_기운_그대로_둔다() {
    var hand = Hand(seed: 6)
    // 위가 좁은 사다리꼴(바닥에 놓인 판을 비스듬히 본 모양). 변 가운데에서 시작해 처음 점을 조금 지나쳐 끝낸다.
    let trapezoid = [
      CGPoint(x: 800, y: 400), CGPoint(x: 1150, y: 400), CGPoint(x: 1500, y: 1100),
      CGPoint(x: 300, y: 1100), CGPoint(x: 600, y: 400), CGPoint(x: 900, y: 400),
    ]
    let points = hand.stroke(trapezoid, wobble: 7)
    guard case .quad(let quad) = ShapeRecognizer.recognize(points) else {
      Issue.record("사각형이 아님: \(String(describing: ShapeRecognizer.recognize(points)))")
      return
    }
    for corner in [
      CGPoint(x: 1150, y: 400), CGPoint(x: 1500, y: 1100), CGPoint(x: 300, y: 1100),
      CGPoint(x: 600, y: 400),
    ] {
      #expect(quad.contains { near($0, corner, 18) }, "모서리 \(corner)")
    }
  }

  @Test func 기울여_그린_사각형도_사각형이다() {
    var hand = Hand(seed: 7)
    let angle = 25.0 * .pi / 180
    let c = CGPoint(x: 1000, y: 800)
    let corners = [(-500.0, -300.0), (500.0, -300.0), (500.0, 300.0), (-500.0, 300.0)].map {
      u, v in
      CGPoint(
        x: Double(c.x) + u * cos(angle) - v * sin(angle),
        y: Double(c.y) + u * sin(angle) + v * cos(angle))
    }
    let points = hand.stroke(corners + [corners[0]], wobble: 6)
    guard case .quad(let quad) = ShapeRecognizer.recognize(points) else {
      Issue.record("사각형이 아님")
      return
    }
    for corner in corners { #expect(quad.contains { near($0, corner, 16) }) }
  }

  @Test func 모서리_없이_닫힌_획은_타원이다() {
    var hand = Hand(seed: 8)
    let path = ellipsePath(
      center: CGPoint(x: 1200, y: 900), a: 600, b: 330, rotation: 0.35, from: 1.1, turns: 1.04)
    let points = hand.stroke(path, wobble: 7)
    guard case .ellipse(let center, let radii, let rotation) = ShapeRecognizer.recognize(points)
    else {
      Issue.record("타원이 아님: \(String(describing: ShapeRecognizer.recognize(points)))")
      return
    }
    #expect(near(center, CGPoint(x: 1200, y: 900), 15))
    #expect(abs(radii.width - 600) < 25)
    #expect(abs(radii.height - 330) < 20)
    // 첫 축의 방향은 반 바퀴마다 같다.
    let d = abs((rotation - 0.35).truncatingRemainder(dividingBy: .pi))
    #expect(min(d, .pi - d) < 0.06)
  }

  @Test func 거의_둥근_타원은_원으로_맞춘다() {
    var hand = Hand(seed: 9)
    let points = hand.stroke(
      ellipsePath(center: CGPoint(x: 500, y: 500), a: 300, b: 290, rotation: 0.2), wobble: 5)
    guard case .ellipse(_, let radii, _) = ShapeRecognizer.recognize(points) else {
      Issue.record("타원이 아님")
      return
    }
    #expect(radii.width == radii.height)
    #expect(abs(radii.width - 295) < 12)
  }

  @Test func 끝이_처음_점에_못_미친_원도_타원이다() {
    var hand = Hand(seed: 10)
    let points = hand.stroke(
      ellipsePath(center: CGPoint(x: 800, y: 800), a: 400, b: 400, rotation: 0, turns: 0.93),
      wobble: 6)
    guard case .ellipse = ShapeRecognizer.recognize(points) else {
      Issue.record("타원이 아님")
      return
    }
  }

  // MARK: 맞는 것 없음

  @Test func 휜_곡선은_바꾸지_않는다() {
    var hand = Hand(seed: 11)
    // 반원 하나, 그리고 S자.
    let arc = ellipsePath(
      center: CGPoint(x: 800, y: 800), a: 500, b: 500, rotation: 0, turns: 0.5)
    #expect(ShapeRecognizer.recognize(hand.stroke(arc, wobble: 3)) == nil)
    let s = (0...200).map { i -> CGPoint in
      let t = Double(i) / 200
      return CGPoint(x: 200 + t * 1200, y: 600 + sin(t * 2 * .pi) * 300)
    }
    #expect(ShapeRecognizer.recognize(hand.stroke(s, wobble: 2)) == nil)
    // 조금만 휜 넓은 호(90°).
    let quarter = ellipsePath(
      center: CGPoint(x: 1000, y: 1000), a: 800, b: 800, rotation: 0, turns: 0.25)
    #expect(ShapeRecognizer.recognize(hand.stroke(quarter, wobble: 2)) == nil)
  }

  @Test func 마구_그은_낙서는_바꾸지_않는다() {
    var hand = Hand(seed: 12)
    var points: [CGPoint] = []
    var p = CGPoint(x: 800, y: 800)
    var heading = 0.0
    for _ in 0..<400 {
      heading += hand.next() * 0.9
      p = CGPoint(x: Double(p.x) + cos(heading) * 6, y: Double(p.y) + sin(heading) * 6)
      points.append(p)
    }
    #expect(ShapeRecognizer.recognize(points) == nil)
  }

  @Test func 세모와_다섯모는_명세에_없어_바꾸지_않는다() {
    var hand = Hand(seed: 13)
    let triangle = [
      CGPoint(x: 800, y: 200), CGPoint(x: 1300, y: 1000), CGPoint(x: 300, y: 1000),
      CGPoint(x: 800, y: 200),
    ]
    #expect(ShapeRecognizer.recognize(hand.stroke(triangle, wobble: 5)) == nil)
    let pentagon = (0...5).map { i -> CGPoint in
      let t = -Double.pi / 2 + Double(i) * 2 * .pi / 5
      return CGPoint(x: 800 + 500 * cos(t), y: 800 + 500 * sin(t))
    }
    #expect(ShapeRecognizer.recognize(hand.stroke(pentagon, wobble: 4)) == nil)
  }

  @Test func 점_하나를_누르고_있으면_바꾸지_않는다() {
    var hand = Hand(seed: 14)
    let dot = (0..<60).map { _ in CGPoint(x: 500 + hand.next() * 1.5, y: 500 + hand.next() * 1.5) }
    #expect(ShapeRecognizer.recognize(dot) == nil)
    #expect(ShapeRecognizer.recognize([]) == nil)
    #expect(ShapeRecognizer.recognize([CGPoint(x: 1, y: 1)]) == nil)
  }

  @Test func 오가며_그은_선은_바꾸지_않는다() {
    var hand = Hand(seed: 15)
    let points = hand.stroke(
      [CGPoint(x: 200, y: 500), CGPoint(x: 1200, y: 520), CGPoint(x: 210, y: 505)], wobble: 3)
    #expect(ShapeRecognizer.recognize(points) == nil)
  }

  // MARK: 바뀐 뒤 고치기 · 찍을 길

  @Test func 바뀐_뒤_움직이면_직선은_끝점이_꺾은선은_마지막_점이_따라간다() {
    let line = DrawnShape.line(CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0))
    #expect(
      line.adjusted(grab: CGPoint(x: 100, y: 0), to: CGPoint(x: 130, y: 40))
        == .line(CGPoint(x: 0, y: 0), CGPoint(x: 130, y: 40)))
    let poly = DrawnShape.polyline([
      CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 50), CGPoint(x: 100, y: 0),
    ])
    #expect(
      poly.adjusted(grab: CGPoint(x: 101, y: 1), to: CGPoint(x: 121, y: -9))
        == .polyline([CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 50), CGPoint(x: 120, y: -10)]))
  }

  @Test func 바뀐_뒤_움직이면_사각형과_타원은_가운데를_기준으로_크기가_바뀐다() {
    let quad = DrawnShape.quad([
      CGPoint(x: 0, y: 0), CGPoint(x: 200, y: 0), CGPoint(x: 200, y: 100), CGPoint(x: 0, y: 100),
    ])
    // 가운데 (100, 50)에서 펜슬까지 거리가 두 배가 됐다.
    let bigger = quad.adjusted(grab: CGPoint(x: 0, y: 50), to: CGPoint(x: -100, y: 50))
    #expect(
      bigger
        == .quad([
          CGPoint(x: -100, y: -50), CGPoint(x: 300, y: -50), CGPoint(x: 300, y: 150),
          CGPoint(x: -100, y: 150),
        ]))
    let ellipse = DrawnShape.ellipse(
      center: CGPoint(x: 10, y: 10), radii: CGSize(width: 40, height: 20), rotation: 0.3)
    guard
      case .ellipse(let c, let r, let rot) = ellipse.adjusted(
        grab: CGPoint(x: 50, y: 10), to: CGPoint(x: 30, y: 10))
    else {
      Issue.record("타원이 아님")
      return
    }
    #expect(c == CGPoint(x: 10, y: 10))
    #expect(abs(r.width - 20) < 1e-9 && abs(r.height - 10) < 1e-9)
    #expect(rot == 0.3)
  }

  @Test func 닫힌_모양의_찍을_길은_처음_점으로_돌아온다() {
    let quad = DrawnShape.quad([
      CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10), CGPoint(x: 0, y: 10),
    ])
    let path = quad.path()
    #expect(path.count == 5)
    #expect(path.first == path.last)
    let ellipse = DrawnShape.ellipse(
      center: CGPoint(x: 500, y: 500), radii: CGSize(width: 300, height: 100), rotation: 0.5)
    let points = ellipse.path()
    #expect(points.first == points.last)
    // 모든 점이 그 타원 위에 있다.
    for p in points {
      let (dx, dy) = (Double(p.x) - 500, Double(p.y) - 500)
      let u = dx * cos(0.5) + dy * sin(0.5)
      let v = -dx * sin(0.5) + dy * cos(0.5)
      #expect(abs((u * u / 90000 + v * v / 10000).squareRoot() - 1) < 1e-9)
    }
  }

  @Test func 굵기는_그은_길이로_가중한_평균_필압이다() {
    // 0.2로 100 px, 0.8로 100 px — 끝에서 멈춰 0.8로 누른 점이 많아도 평균은 0.5 쪽이다.
    var inputs = [
      StrokeInput(location: CGPoint(x: 0, y: 0), pressure: 0.2),
      StrokeInput(location: CGPoint(x: 100, y: 0), pressure: 0.2),
      StrokeInput(location: CGPoint(x: 100, y: 0), pressure: 0.8),
      StrokeInput(location: CGPoint(x: 200, y: 0), pressure: 0.8),
    ]
    for _ in 0..<50 { inputs.append(StrokeInput(location: CGPoint(x: 200, y: 0), pressure: 1)) }
    #expect(abs(averagePressure(inputs) - 0.5) < 1e-12)
    #expect(
      averagePressure([
        StrokeInput(location: .zero, pressure: 0.3), StrokeInput(location: .zero, pressure: 0.5),
      ]) == 0.4)
    #expect(averagePressure([]) == 1)
  }
}
