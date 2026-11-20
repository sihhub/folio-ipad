import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

/// 합성 직선과 점으로 구도 읽기를 시험한다. 그림 크기는 1200 × 600(가로 2:1).
@Suite("구도 읽기")
struct CompositionReadingTests {
  let size = CGSize(width: 1200, height: 600)

  /// 점 `vp`로 모이는 선분들. 그림 안의 점 `through`마다 vp 쪽으로 `length`만큼 긋는다.
  func converging(to vp: CGPoint, through points: [CGPoint], length: Double = 160) -> [LineSegment]
  {
    points.map { p in
      let (dx, dy) = (vp.x - p.x, vp.y - p.y)
      let d = hypot(dx, dy)
      return LineSegment(p, CGPoint(x: p.x + dx / d * length, y: p.y + dy / d * length))
    }
  }

  func verticals(_ xs: [Double], from y0: Double = 120, to y1: Double = 480) -> [LineSegment] {
    xs.map { LineSegment(CGPoint(x: $0, y: y0), CGPoint(x: $0, y: y1)) }
  }

  /// 그림 가운데를 축으로 시계 방향 `degrees`만큼 돌린다(화면 좌표, 아래 +).
  func rotated(_ segments: [LineSegment], by degrees: Double) -> [LineSegment] {
    let r = degrees * .pi / 180
    let c = CGPoint(x: size.width / 2, y: size.height / 2)
    func turn(_ p: CGPoint) -> CGPoint {
      let (dx, dy) = (p.x - c.x, p.y - c.y)
      return CGPoint(x: c.x + dx * cos(r) - dy * sin(r), y: c.y + dx * sin(r) + dy * cos(r))
    }
    return segments.map { LineSegment(turn($0.a), turn($0.b)) }
  }

  func normalized(_ p: CGPoint) -> CGPoint {
    CGPoint(x: p.x / size.width, y: p.y / size.height)
  }

  func close(_ a: CGPoint, _ b: CGPoint, within tolerance: Double) -> Bool {
    hypot((a.x - b.x) * size.width / size.height, a.y - b.y) <= tolerance
  }

  // MARK: 1점 원근

  /// 복도처럼 한 점으로 모이는 선 + 나란한 가로·세로선.
  var onePoint: (segments: [LineSegment], vp: CGPoint) {
    let vp = CGPoint(x: 720, y: 240)
    let around = (0..<14).map { i -> CGPoint in
      let angle = Double(i) / 14 * 2 * .pi + 0.13
      return CGPoint(x: vp.x + cos(angle) * 230, y: vp.y + sin(angle) * 190)
    }
    let radial = converging(to: vp, through: around, length: 110)
    let rows = [90.0, 420, 470, 520].map {
      LineSegment(CGPoint(x: 80, y: $0), CGPoint(x: 400, y: $0))
    }
    return (radial + rows + verticals([60, 300, 1000, 1140]), vp)
  }

  @Test func 한_점으로_모이는_선에서_소실점과_지평선을_찾는다() {
    let (segments, vp) = onePoint
    let fits = findVanishingPoints(segments, size: size)
    let reading = readComposition(CompositionEvidence(size: size, segments: segments))
    let c = reading.detected
    #expect(c.countedVanishingPoints.count == 1)
    let found = c.countedVanishingPoints[0]
    #expect(close(found.position, normalized(vp), within: 0.002))
    #expect(found.role == .horizontal)
    // 나란한 세로선은 아주 먼 세로 소실점으로 따로 잡힌다.
    #expect(fits.contains { $0.role == .vertical && !$0.isCounted })
    let horizon = try! #require(c.horizon)
    #expect(abs(horizon.height - 0.4) < 0.002)
    #expect(abs(horizon.tilt) < 0.2)
    // 소실점으로 모이는 선이 둘레를 다 둘러싸 원근이 센 광각으로 본다.
    #expect(found.spread > 90)
    #expect(c.lens == .wide)
  }

  // MARK: 2점 원근

  /// 건물 모서리처럼 그림 밖 양옆의 두 점으로 모이는 선 + 세로선.
  var twoPoint: (segments: [LineSegment], left: CGPoint, right: CGPoint) {
    let left = CGPoint(x: -400, y: 270)
    let right = CGPoint(x: 1700, y: 270)
    let leftThrough = [
      CGPoint(x: 700, y: 80), CGPoint(x: 820, y: 140), CGPoint(x: 900, y: 420),
      CGPoint(x: 760, y: 520), CGPoint(x: 1000, y: 200), CGPoint(x: 1050, y: 470),
    ]
    let rightThrough = [
      CGPoint(x: 300, y: 90), CGPoint(x: 200, y: 160), CGPoint(x: 260, y: 430),
      CGPoint(x: 420, y: 530), CGPoint(x: 150, y: 330), CGPoint(x: 380, y: 230),
    ]
    let segments =
      converging(to: left, through: leftThrough) + converging(to: right, through: rightThrough)
      + verticals([150, 450, 640, 900, 1100])
    return (segments, left, right)
  }

  @Test func 양옆_두_점으로_모이는_선에서_소실점_둘과_지평선을_찾는다() throws {
    let (segments, left, right) = twoPoint
    let c = readComposition(CompositionEvidence(size: size, segments: segments)).detected
    let counted = c.countedVanishingPoints
    #expect(counted.count == 2)
    #expect(counted.allSatisfy { $0.role == .horizontal })
    #expect(counted.contains { close($0.position, normalized(left), within: 0.005) })
    #expect(counted.contains { close($0.position, normalized(right), within: 0.005) })
    let horizon = try #require(c.horizon)
    #expect(abs(horizon.height - 0.45) < 0.003)
    #expect(abs(horizon.tilt) < 0.2)
    // f² = −(v₁·v₂): 가운데에서 (−1.667, −0.05)·(1.833, −0.05) → f ≈ 1.75 높이 → 세로 화각 ≈ 32° → 표준.
    #expect(c.lens == .standard)
    #expect(c.angle == .eye)
  }

  @Test func 기울인_그림에서_지평선_기울기를_시계_방향_양수로_읽는다() throws {
    for degrees in [5.0, -7.0] {
      let segments = rotated(twoPoint.segments, by: degrees)
      let c = readComposition(CompositionEvidence(size: size, segments: segments)).detected
      #expect(c.countedVanishingPoints.count == 2)
      let horizon = try #require(c.horizon)
      #expect(abs(horizon.tilt - degrees) < 0.3)
      // 돌린 축이 그림 가운데라 가운데 높이는 거의 그대로다(지평선이 가운데에서 0.05 위라 조금 옮겨 간다).
      #expect(abs(horizon.height - 0.45) < 0.02)
      #expect(c.summary.contains("기울기 \(degrees < 0 ? "−" : "")\(Int(abs(degrees)))°"))
    }
  }

  @Test func 가로_소실점이_하나면_지평선은_그_점을_지나고_기울기는_Vision_값을_쓴다() throws {
    let (segments, vp) = onePoint
    let c = readComposition(CompositionEvidence(size: size, segments: segments, visionTilt: 3))
      .detected
    let horizon = try #require(c.horizon)
    #expect(abs(horizon.tilt - 3) < 1e-9)
    let at = horizon.height(at: vp.x / size.width, aspect: 2)
    #expect(abs(at - vp.y / size.height) < 0.002)
  }

  @Test func 세로선만_위로_모이면_지평선은_아래에_있고_로우_앵글이다() throws {
    // 카메라를 올려다보면 기둥이 위의 한 점으로 모인다.
    let top = CGPoint(x: 600, y: -900)
    let xs: [Double] = [100, 260, 420, 780, 940, 1100]
    let bottoms = xs.map { CGPoint(x: $0, y: 560) }
    let segments = converging(to: top, through: bottoms, length: 300)
    let c = readComposition(CompositionEvidence(size: size, segments: segments)).detected
    let vertical = try #require(c.vanishingPoints.first)
    #expect(vertical.role == .vertical)
    let horizon = try #require(c.horizon)
    #expect(horizon.height > 0.6)
    #expect(abs(horizon.tilt) < 0.2)
    #expect(c.angle == .low)
  }

  @Test func 아무렇게나_흩어진_짧은_선에서는_소실점을_찾지_않는다() {
    // 자연 풍경의 짧은 윤곽 조각처럼, 방향이 제각각인 선분 150개(늘 같은 값이 나오게 정한 난수).
    var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
    func next() -> Double {
      seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return Double(seed >> 11) / Double(1 << 53)
    }
    let segments = (0..<150).map { _ -> LineSegment in
      let p = CGPoint(x: 40 + next() * 1120, y: 40 + next() * 520)
      let angle = next() * .pi
      let length = 30 + next() * 50
      return LineSegment(p, CGPoint(x: p.x + cos(angle) * length, y: p.y + sin(angle) * length))
    }
    #expect(findVanishingPoints(segments, size: size).isEmpty)
    // 그 위에 진짜 소실점 하나로 모이는 긴 선을 더하면 그것만 찾는다.
    let vp = CGPoint(x: 300, y: 260)
    let through = (0..<10).map { i -> CGPoint in
      let angle = Double(i) / 10 * 2 * .pi + 0.2
      return CGPoint(x: vp.x + cos(angle) * 240, y: vp.y + sin(angle) * 200)
    }
    let c = readComposition(
      CompositionEvidence(
        size: size, segments: segments + converging(to: vp, through: through, length: 170))
    ).detected
    #expect(c.countedVanishingPoints.count == 1)
    #expect(
      c.countedVanishingPoints.allSatisfy { close($0.position, normalized(vp), within: 0.01) })
  }

  @Test func 지나치게_기운_소실점_지평선은_Vision_기울기를_따른다() throws {
    // 두 가로 소실점을 잇는 선이 30° 기울었지만 Vision은 2°라고 본다 — 잘못 찾은 점으로 보고 강한 점 하나와 Vision 기울기를 쓴다.
    let left = CGPoint(x: -300, y: 100)
    let right = CGPoint(x: 1500, y: 100 + 1800 * tan(30 * Double.pi / 180))
    let a = converging(
      to: left,
      through: [
        CGPoint(x: 700, y: 120), CGPoint(x: 800, y: 300), CGPoint(x: 900, y: 500),
        CGPoint(x: 1000, y: 200), CGPoint(x: 1100, y: 420),
      ])
    let b = converging(
      to: right,
      through: [
        CGPoint(x: 200, y: 100), CGPoint(x: 300, y: 300), CGPoint(x: 150, y: 520),
        CGPoint(x: 400, y: 450),
      ])
    let c = readComposition(CompositionEvidence(size: size, segments: a + b, visionTilt: 2))
      .detected
    let horizon = try #require(c.horizon)
    #expect(abs(horizon.tilt - 2) < 1e-9)
  }

  /// 서랍장을 정면에서 본 1점 투시 실내: 깊이 소실점으로 모이는 바닥·천장선, 기둥, 그리고 화면과 나란한 서랍 선 여럿.
  /// 서랍 선은 손으로 그은 듯 그림 밖 아주 먼 오른쪽 한 점(서랍 높이)으로 아주 조금 모인다.
  var frontalInterior: (segments: [LineSegment], depth: CGPoint) {
    let depth = CGPoint(x: 720, y: 140)
    let around = (0..<16).map { i -> CGPoint in
      let angle = Double(i) / 16 * 2 * .pi + 0.2
      return CGPoint(x: depth.x + cos(angle) * 300, y: depth.y + 80 + sin(angle) * 200)
    }
    let radial = converging(to: depth, through: around, length: 140)
    let far = CGPoint(x: 8600, y: 470)
    let drawers = (0..<20).map { i -> LineSegment in
      let x = 80 + Double(i % 5) * 220
      let y = 380 + Double(i / 5) * 55 + Double(i % 3) * 6
      return converging(to: far, through: [CGPoint(x: x, y: y)], length: 180)[0]
    }
    let posts = verticals((0..<16).map { 40 + Double($0) * 74 }, from: 300, to: 590)
    return (radial + drawers + posts, depth)
  }

  @Test func 정면_수평선이_많으면_지평선은_그_선과_나란하다() throws {
    // 깊이 소실점과 먼 서랍 점을 이으면 2.4°쯤 기울지만, 지평선은 서랍 선과 나란하고 깊이 소실점을 지난다.
    // 그림을 통째로 돌려 찍었으면(더치) 서랍 선도 세로선과 함께 돌아가므로 그만큼 기운다.
    for degrees in [0.0, 4.0] {
      let (flat, depth) = frontalInterior
      let segments = rotated(flat, by: degrees)
      let c = readComposition(CompositionEvidence(size: size, segments: segments)).detected
      #expect(c.countedVanishingPoints.count == 1)
      let horizon = try #require(c.horizon)
      #expect(abs(horizon.tilt - degrees) < 0.5)
      let r = degrees * .pi / 180
      let (dx, dy) = (depth.x - 600, depth.y - 300)
      let turned = CGPoint(x: 600 + dx * cos(r) - dy * sin(r), y: 300 + dx * sin(r) + dy * cos(r))
      let found = try #require(c.countedVanishingPoints.first)
      #expect(close(found.position, normalized(turned), within: 0.01))
      let at = horizon.height(at: turned.x / size.width, aspect: 2)
      #expect(abs(at - turned.y / size.height) < 0.01)
    }
  }

  // MARK: 앵글 · 렌즈 규칙

  @Test func 지평선_높이로_눈높이_로우_하이를_가른다() {
    func angle(_ height: Double) -> CameraAngle {
      ReadComposition(aspect: 1.5, horizon: HorizonLine(height: height)).angle
    }
    #expect(angle(0.5) == .eye)
    #expect(angle(0.55) == .eye)
    #expect(angle(0.85) == .low)
    #expect(angle(1.4) == .low)
    #expect(angle(0.2) == .high)
    #expect(angle(-0.3) == .high)
    // 높이각 = atan((지평선 − 가운데) ÷ 초점 거리), 표준 렌즈.
    let pitch = cameraPitch(horizon: HorizonLine(height: 0.75), lens: .standard)
    #expect(abs(pitch - atan(0.25 / (0.5 / tan(17.5 * .pi / 180))) * 180 / .pi) < 1e-9)
  }

  @Test func 소실점_사이가_가까우면_광각_멀면_망원이다() {
    func lensFor(spacing: Double) -> Lens {
      // 가운데 높이에서 좌우로 `spacing` 높이씩 떨어진 두 점 → f = spacing.
      let aspect = 1.5
      let points = [-spacing, spacing].map { x in
        VanishingPoint(position: CGPoint(x: x / aspect + 0.5, y: 0.5))
      }
      return ReadComposition(aspect: aspect, vanishingPoints: points).lens
    }
    #expect(lensFor(spacing: 0.7) == .wide)  // 세로 화각 2·atan(0.5/0.7) ≈ 71°
    #expect(lensFor(spacing: 1.6) == .standard)  // ≈ 35°
    #expect(lensFor(spacing: 4) == .telephoto)  // ≈ 14°
    // 셀 수 없이 먼 점(나란한 선 묶음)만 둘 넘게 있으면 납작한 망원. 하나뿐이거나 아무것도 없으면 표준.
    let far = VanishingPoint(position: CGPoint(x: 500, y: 0.5))
    let farUp = VanishingPoint(position: CGPoint(x: 0.5, y: -900), role: .vertical)
    #expect(ReadComposition(aspect: 1.5, vanishingPoints: [far, farUp]).lens == .telephoto)
    #expect(ReadComposition(aspect: 1.5, vanishingPoints: [far]).lens == .standard)
    #expect(ReadComposition(aspect: 1.5).lens == .standard)
    #expect(ReadComposition(aspect: 1.5, vanishingPoints: [far]).countedVanishingPoints.isEmpty)
  }

  // MARK: 구도선 고르기

  func best(_ subject: CGPoint?, _ segments: [LineSegment], horizon: HorizonLine? = nil)
    -> CompositionGrid?
  {
    scoreGrids(subject: subject, segments: segments, horizon: horizon, size: size).first?.grid
  }

  @Test func 주인공이_3분할_교차점에_있고_지평선이_3분할_선이면_3분할이다() {
    let pick = best(CGPoint(x: 1.0 / 3, y: 2.0 / 3), [], horizon: HorizonLine(height: 1.0 / 3))
    #expect(pick == .thirds)
  }

  @Test func 주인공과_지평선이_황금비_선에_있으면_황금비다() {
    let g = 1 / 1.618_033_988_75
    let pick = best(CGPoint(x: g, y: 1 - g), [], horizon: HorizonLine(height: g))
    #expect(pick == .golden)
  }

  @Test func 주인공이_한가운데이고_가운데_세로선이_강하면_가운데다() {
    let middle = [LineSegment(CGPoint(x: 600, y: 40), CGPoint(x: 600, y: 560))]
    #expect(best(CGPoint(x: 0.5, y: 0.5), middle, horizon: HorizonLine(height: 0.5)) == .center)
  }

  @Test func 강한_선이_대각선을_따르면_대각선이다() {
    let diagonals = [
      LineSegment(CGPoint(x: 60, y: 30), CGPoint(x: 1140, y: 570)),
      LineSegment(CGPoint(x: 1100, y: 50), CGPoint(x: 100, y: 550)),
      LineSegment(CGPoint(x: 300, y: 160), CGPoint(x: 700, y: 360)),
    ]
    #expect(best(CGPoint(x: 0.2, y: 0.2), diagonals) == .diagonal)
  }

  @Test func 단서가_없으면_3분할이고_점수는_높은_것부터다() {
    let scores = scoreGrids(subject: nil, segments: [], horizon: nil, size: size)
    #expect(scores.first?.grid == .thirds)
    #expect(Set(scores.map(\.grid)) == Set(CompositionGrid.allCases))
    #expect(zip(scores, scores.dropFirst()).allSatisfy { $0.score >= $1.score })
  }

  @Test func 주인공_자리는_가장_가까운_교차점이다() {
    let near = subjectTarget(CGPoint(x: 0.7, y: 0.3), grid: .thirds, aspect: 2)
    #expect(abs(near.x - 2.0 / 3) < 1e-9 && abs(near.y - 1.0 / 3) < 1e-9)
    #expect(
      subjectTarget(CGPoint(x: 0.1, y: 0.9), grid: .center, aspect: 2) == CGPoint(x: 0.5, y: 0.5))
    // 대각선은 가까운 대각선 위로 내린 점.
    let onDiagonal = subjectTarget(CGPoint(x: 0.5, y: 0.2), grid: .diagonal, aspect: 1)
    #expect(abs(onDiagonal.x - onDiagonal.y) < 1e-9 || abs(onDiagonal.x + onDiagonal.y - 1) < 1e-9)
  }

  @Test func 읽은_구도는_돌출_영역과_찾은_선으로_구도선을_고른다() {
    let reading = readComposition(
      CompositionEvidence(
        size: size, segments: twoPoint.segments, subject: CGPoint(x: 2.0 / 3, y: 0.42)))
    #expect(reading.detected == reading.current)
    #expect(!reading.isEdited)
    #expect(reading.detected.subject == CGPoint(x: 2.0 / 3, y: 0.42))
    #expect(reading.detected.grid == reading.gridScores.first?.grid)
    #expect(reading.lineCount == twoPoint.segments.count)
  }

  @Test func 돌출_지도에서_밝은_곳의_가운데를_찾는다() throws {
    var map = [Float](repeating: 0.05, count: 10 * 10)
    // 위에서 셋째 줄, 왼쪽에서 일곱째 칸 둘레가 밝다(행 순서는 위에서 아래).
    for (x, y) in [(6, 2), (7, 2), (6, 3), (7, 3)] { map[y * 10 + x] = 1 }
    let center = try #require(salientCenter(heatmap: map, width: 10, height: 10))
    #expect(abs(center.x - 0.7) < 1e-9 && abs(center.y - 0.3) < 1e-9)
    #expect(salientCenter(heatmap: [Float](repeating: 0, count: 4), width: 2, height: 2) == nil)
  }

  @Test func 요약_한_줄() {
    let c = ReadComposition(
      aspect: 2, grid: .thirds, horizon: HorizonLine(height: 0.9, tilt: 4.2),
      vanishingPoints: [
        VanishingPoint(position: CGPoint(x: 0.1, y: 0.9)),
        VanishingPoint(position: CGPoint(x: 0.8, y: 0.88)),
      ])
    #expect(c.summary == "3분할 · 로우 앵글 · 광각 · 소실점 2개 · 기울기 4°")
    // 찾지 못한 것은 못 찾았다고 적는다.
    // 지평선도 세로 소실점도 없으면 앵글을 짐작하지 않는다 — 기본값 「눈높이」를 읽은 것처럼 쓰지 않게.
    #expect(ReadComposition(aspect: 1).readAngle == nil)
    #expect(ReadComposition(aspect: 1.5, horizon: HorizonLine(height: 0.5)).readAngle == .eye)
    #expect(ReadComposition(aspect: 1).summary == "3분할 · 표준 · 소실점 못 찾음 · 지평선 못 찾음")
  }

  @Test func 고윳값이_가장_작은_고유벡터() {
    // 대각 성분이 3·1·2인 행렬을 돌린 것 — 가장 작은 고윳값 1의 고유벡터는 둘째 축을 돌린 것.
    let m: [[Double]] = [[3, 0, 0], [0, 1, 0], [0, 0, 2]]
    let v = smallestEigenvector(m)
    #expect(abs(abs(v[1]) - 1) < 1e-12)
    let a: [[Double]] = [[2, 1, 0], [1, 2, 0], [0, 0, 5]]
    let w = smallestEigenvector(a)
    #expect(abs(abs(w[0]) - 0.5.squareRoot()) < 1e-9 && abs(w[0] + w[1]) < 1e-9)
  }

  @Test func 저장했다_읽으면_같다() throws {
    var reading = readComposition(CompositionEvidence(size: size, segments: twoPoint.segments))
    reading.current.grid = .golden
    reading.current.subject = CGPoint(x: 0.2, y: 0.7)
    reading.hiddenOverlays = [.perspective]
    let read = try JSONDecoder().decode(
      CompositionReading.self, from: JSONEncoder().encode(reading))
    #expect(read == reading)
    #expect(read.isEdited)
    #expect(!read.shows(.perspective) && read.shows(.horizon))
  }
}
