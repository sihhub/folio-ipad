import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import FolioCore

/// 퍼블릭 도메인 명화로 구도 읽기를 시험한다(그림과 출처는 `Fixtures/References/README.md`). 기대값은 손으로 정했고,
/// 직선 찾기가 붓 자국에 흔들리는 만큼 허용 오차를 둔다.
@Suite("명화 구도 읽기")
struct PaintingReadingTests {
  func reading(_ name: String) throws -> ReadComposition {
    let url = try #require(
      Bundle.module.url(
        forResource: name, withExtension: "jpg", subdirectory: "Fixtures/References"))
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let gray = try #require(GrayImage(image, maxSide: compositionAnalysisSide))
    return readComposition(gray).detected
  }

  func close(_ p: CGPoint, _ x: Double, _ y: Double, within tolerance: Double) -> Bool {
    abs(p.x - x) <= tolerance && abs(p.y - y) <= tolerance
  }

  @Test func 아테네_학당은_가운데_근처_소실점_하나다() throws {
    let c = try reading("school-of-athens")
    let counted = c.countedVanishingPoints
    #expect(counted.count == 1)
    // 플라톤과 아리스토텔레스 사이.
    #expect(counted.allSatisfy { close($0.position, 0.51, 0.5, within: 0.08) })
    let horizon = try #require(c.horizon)
    #expect(abs(horizon.height - 0.5) < 0.08)
    #expect(abs(horizon.tilt) < 4)
  }

  @Test func 파리의_거리는_지평선_위_소실점_둘과_눈높이_지평선이다() throws {
    let c = try reading("paris-street-rainy-day")
    let horizontals = c.countedVanishingPoints.filter { $0.role == .horizontal }
    #expect(horizontals.count == 2)
    let horizon = try #require(c.horizon)
    // 우산 쓴 사람들의 머리 높이(위에서 40~50%).
    #expect(horizon.height > 0.38 && horizon.height < 0.52)
    #expect(abs(horizon.tilt) < 3)
    // 두 소실점이 지평선 위에 있다: 가운데 건물의 오른쪽 면이 모이는 점(가운데 조금 오른쪽)과 왼쪽 면이 모이는 점(왼쪽 끝).
    for vp in horizontals {
      #expect(abs(horizon.height(at: vp.position.x, aspect: c.aspect) - vp.position.y) < 0.05)
    }
    #expect(horizontals.contains { close($0.position, 0.52, 0.46, within: 0.08) })
    #expect(horizontals.contains { $0.position.x < 0.2 })
  }

  @Test func 페르메이르_실내는_소실점_하나다() throws {
    let c = try reading("art-of-painting")
    let counted = c.countedVanishingPoints
    #expect(counted.count == 1)
    let horizon = try #require(c.horizon)
    // 바닥 대각선이 모이는 점의 높이가 곧 지평선이다 — 앉은 화가의 눈높이쯤.
    #expect(horizon.height > 0.5 && horizon.height < 0.75)
    #expect(
      counted.allSatisfy {
        abs($0.position.y - horizon.height(at: $0.position.x, aspect: c.aspect)) < 0.05
      })
  }

  @Test(arguments: [
    "wanderer-above-the-sea-of-fog", "great-wave", "red-fuji", "among-the-sierra-nevada",
  ])
  func 풍경은_강한_소실점이_없다(_ name: String) throws {
    let c = try reading(name)
    #expect(c.countedVanishingPoints.isEmpty)
    // 찾지 못한 지평선을 가운데 같은 기본값으로 채우지 않는다.
    #expect(c.summary.contains("소실점 못 찾음"))
  }

  @Test func 건물_선은_제_소실점으로_모인다() throws {
    let c = try reading("paris-street-rainy-day")
    let lines = try #require(c.buildingLines)
    #expect(lines.count >= 10)
    #expect(lines.allSatisfy { $0.vanishingPoint.map(c.vanishingPoints.indices.contains) == true })
    // 늘인 선은 소실점에서 끝난다(소실점이 가까우면).
    for ((_, end), line) in zip(c.extendedBuildingLines, lines) {
      let v = c.vanishingPoints[line.vanishingPoint!].position
      #expect(close(end, v.x, v.y, within: 1e-9))
    }
  }
}

@Suite("직선 찾기")
struct LineSegmentDetectorTests {
  /// 흰 바탕에 검은 선을 그린 회색조 그림.
  func image(width: Int, height: Int, lines: [(CGPoint, CGPoint)], noise: Bool = false) -> GrayImage
  {
    var bytes = [UInt8](repeating: 255, count: width * height)
    bytes.withUnsafeMutableBytes { buffer in
      let ctx = CGContext(
        data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGImageAlphaInfo.none.rawValue)!
      ctx.translateBy(x: 0, y: CGFloat(height))
      ctx.scaleBy(x: 1, y: -1)
      ctx.setStrokeColor(gray: 0, alpha: 1)
      ctx.setLineWidth(3)
      for (a, b) in lines {
        ctx.move(to: a)
        ctx.addLine(to: b)
      }
      ctx.strokePath()
    }
    var pixels = bytes.map(Float.init)
    if noise {
      // 붓 자국 같은 점 잡음(늘 같은 값).
      var seed: UInt64 = 7
      for i in pixels.indices {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1
        pixels[i] += Float(Int(seed >> 58) - 32) * 0.6
      }
    }
    return GrayImage(width: width, height: height, pixels: pixels)
  }

  @Test func 그은_직선을_찾는다() {
    // 서로 만나지 않는 선 — 만나는 곳에서는 선이 둘로 끊겨 잡힌다.
    let drawn: [(CGPoint, CGPoint)] = [
      (CGPoint(x: 40, y: 50), CGPoint(x: 360, y: 90)),
      (CGPoint(x: 60, y: 280), CGPoint(x: 250, y: 140)),
      (CGPoint(x: 380, y: 120), CGPoint(x: 386, y: 290)),
    ]
    let found = detectLineSegments(image(width: 400, height: 300, lines: drawn, noise: true))
    for (a, b) in drawn {
      let angle = atan2(b.y - a.y, b.x - a.x)
      let length = hypot(b.x - a.x, b.y - a.y)
      // 굵은 선은 양쪽 가장자리가 따로 잡힌다 — 그 가운데 하나라도 같은 방향·비슷한 길이로 그 자리에 있으면 찾은 것이다.
      let hit = found.contains { s in
        var d = abs(atan2(s.b.y - s.a.y, s.b.x - s.a.x) - angle).truncatingRemainder(
          dividingBy: .pi)
        if d > .pi / 2 { d = .pi - d }
        let mid = CGPoint(x: (s.a.x + s.b.x) / 2, y: (s.a.y + s.b.y) / 2)
        let off = abs((mid.x - a.x) * (b.y - a.y) - (mid.y - a.y) * (b.x - a.x)) / length
        return d < 1.5 * .pi / 180 && off < 4 && s.length > length * 0.8
      }
      #expect(hit)
    }
  }

  @Test func 고른_잡음에서는_긴_선을_찾지_않는다() {
    let blank = image(width: 300, height: 200, lines: [], noise: true)
    #expect(detectLineSegments(blank).allSatisfy { $0.length < 12 })
  }

  @Test func 곡선을_잘게_끊은_조각은_뺀다() {
    // 반지름 100인 원호를 10° 간격 선분으로 끊는다 — 이웃 조각끼리 10° 꺾인다.
    let arc = (0..<9).map { i -> LineSegment in
      let (t0, t1) = (Double(i) * 10 * .pi / 180, Double(i + 1) * 10 * .pi / 180)
      return LineSegment(
        CGPoint(x: 200 + cos(t0) * 100, y: 200 + sin(t0) * 100),
        CGPoint(x: 200 + cos(t1) * 100, y: 200 + sin(t1) * 100))
    }
    // 직각 모서리와 끊긴 직선은 남는다.
    let corner = [
      LineSegment(CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 0)),
      LineSegment(CGPoint(x: 50, y: 0), CGPoint(x: 50, y: 50)),
    ]
    let broken = [
      LineSegment(CGPoint(x: 0, y: 100), CGPoint(x: 40, y: 100)),
      LineSegment(CGPoint(x: 41, y: 100.5), CGPoint(x: 90, y: 101)),
    ]
    let kept = removingCurvePieces(arc + corner + broken)
    #expect(kept.count == corner.count + broken.count)
  }

  @Test func 이항_꼬리_확률() {
    // P(X ≥ 1), n = 1, p = 0.5 → 0.5.
    #expect(abs(logBinomialTail(n: 1, k: 1, p: 0.5) - log10(0.5)) < 1e-12)
    // P(X ≥ 2), n = 3, p = 0.5 → 0.5.
    #expect(abs(logBinomialTail(n: 3, k: 2, p: 0.5) - log10(0.5)) < 1e-12)
    #expect(logBinomialTail(n: 3, k: 0, p: 0.5) == 0)
  }
}

@Suite("원근 격자")
struct PerspectiveGridTests {
  let size = CGSize(width: 3840, height: 2160)

  func distance(_ p: CGPoint, toLine a: CGPoint, _ b: CGPoint) -> Double {
    let (dx, dy) = (b.x - a.x, b.y - a.y)
    return abs((p.x - a.x) * dy - (p.y - a.y) * dx) / hypot(dx, dy)
  }

  @Test func 원근선은_모두_제_소실점을_지난다() {
    for kind in PerspectiveGrid.Kind.allCases {
      var grid = PerspectiveGrid.standard
      grid.setKind(kind)
      grid.horizon = HorizonLine(height: 0.4, tilt: 3)
      let points = grid.vanishingPoints(aspect: size.width / size.height).map {
        CGPoint(x: $0.x * size.width, y: $0.y * size.height)
      }
      let rays = grid.strokes(canvasSize: size).filter { $0.kind == .ray }
      #expect(rays.count >= grid.density * points.count / 2)
      let canvas = CGRect(origin: .zero, size: size).insetBy(dx: -1e-6, dy: -1e-6)
      #expect(rays.allSatisfy { $0.points.allSatisfy(canvas.contains) })
      // 소실점에서 퍼진 선은 그 점을 지난다(세로선·깊이 가로선은 아니다).
      let throughSome = rays.filter { ray in
        points.contains { distance($0, toLine: ray.points[0], ray.points[1]) < 1e-6 }
      }
      #expect(throughSome.count >= grid.density * points.count * 3 / 4)
      // 가로 소실점은 지평선 위에 있다.
      for p in points.prefix(kind == .one ? 1 : 2) {
        let y = grid.horizon.height(at: p.x / size.width, aspect: size.width / size.height)
        #expect(abs(p.y / size.height - y) < 1e-9)
      }
    }
  }

  @Test func 지평선과_근경_중경_원경_띠() throws {
    var grid = PerspectiveGrid.standard
    grid.horizon = HorizonLine(height: 0.3)
    let strokes = grid.strokes(canvasSize: size)
    let horizon = try #require(strokes.first { $0.kind == .horizon })
    #expect(abs(horizon.points[0].y - 0.3 * size.height) < 1e-6)
    let bands = strokes.filter { $0.kind == .band }
    #expect(bands.count == depthBandStops.count)
    let labels = grid.depthBandLabels(canvasSize: size).map(\.label)
    #expect(labels == ["원경", "중경", "근경"])
    // 지평선이 캔버스 아래로 내려가면(올려다본 그림) 띠가 없다.
    grid.horizon = HorizonLine(height: 1.3)
    #expect(grid.strokes(canvasSize: size).allSatisfy { $0.kind != .band })
    grid.showsDepthBands = false
    grid.horizon = HorizonLine(height: 0.3)
    #expect(grid.strokes(canvasSize: size).allSatisfy { $0.kind != .band })
    grid.isVisible = false
    #expect(grid.strokes(canvasSize: size).isEmpty)
  }

  @Test func 밀도와_종류_바꾸기() {
    var grid = PerspectiveGrid(
      kind: .two, horizon: HorizonLine(height: 0.5), left: 0.1, right: 0.9, density: 200)
    #expect(grid.density == PerspectiveGrid.densityRange.upperBound)
    grid.setKind(.one)
    #expect(abs(grid.left - 0.5) < 1e-9)
    grid.setKind(.two)
    #expect(grid.left < 0.5 && grid.right > 0.5)
    grid.setKind(.three)
    #expect(grid.vanishingPoints(aspect: 16.0 / 9).count == 3)
  }

  @Test func 읽은_구도로_격자를_깐다() throws {
    let two = ReadComposition(
      aspect: 16.0 / 9, horizon: HorizonLine(height: 0.45, tilt: 0),
      vanishingPoints: [
        VanishingPoint(position: CGPoint(x: 1.2, y: 0.45)),
        VanishingPoint(position: CGPoint(x: -0.4, y: 0.45)),
        VanishingPoint(position: CGPoint(x: 0.5, y: 300), role: .vertical),
      ])
    let grid = try #require(PerspectiveGrid(reading: two, canvas: .wide))
    #expect(grid.kind == .two)
    #expect(abs(grid.left - -0.4) < 1e-9 && abs(grid.right - 1.2) < 1e-9)
    #expect(abs(grid.horizon.height - 0.45) < 1e-9)
    // 아주 먼 세로 소실점(나란한 세로선)은 3점으로 만들지 않는다.
    var three = two
    three.vanishingPoints[2] = VanishingPoint(position: CGPoint(x: 0.5, y: -2), role: .vertical)
    #expect(PerspectiveGrid(reading: three, canvas: .wide)?.kind == .three)
    let one = ReadComposition(
      aspect: 4.0 / 3, horizon: HorizonLine(height: 0.6),
      vanishingPoints: [VanishingPoint(position: CGPoint(x: 0.5, y: 0.6))])
    #expect(PerspectiveGrid(reading: one, canvas: .standard)?.kind == .one)
    #expect(PerspectiveGrid(reading: ReadComposition(aspect: 1), canvas: .square) == nil)
  }

  @Test func 세계관_스케치는_읽은_소실점으로_격자를_깔고_참고_구도에서는_뺀다() throws {
    let c = ReadComposition(
      aspect: 16.0 / 9, horizon: HorizonLine(height: 0.45),
      vanishingPoints: [VanishingPoint(position: CGPoint(x: 0.3, y: 0.45))])
    var world = WorldDocument.new(name: "골목")
    #expect(world.resolvedPerspective == .standard)
    world.start(from: ReferenceGuide(name: "골목", composition: c))
    let grid = try #require(world.perspective)
    #expect(grid.kind == .one && abs(grid.left - 0.3) < 1e-9)
    #expect(world.reference?.shows.contains(.perspective) == false)
    #expect(world.reference?.shows.contains(.horizon) == false)
    #expect(world.reference?.shows.contains(.buildings) == true)
    // 3D 세계로 구도를 잡은 문서에는 격자를 깔지 않는다.
    world.blockWorld = .new(.empty)
    #expect(world.resolvedPerspective == nil)
  }

  @Test func 격자를_저장했다_읽으면_같다() throws {
    var world = WorldDocument.new(name: "w")
    world.perspective = PerspectiveGrid(
      kind: .three, horizon: HorizonLine(height: 0.3, tilt: -2), left: -0.5, right: 1.4,
      vertical: CGPoint(x: 0.45, y: -1.5), density: 30, showsDepthBands: false)
    let read = try JSONDecoder().decode(WorldDocument.self, from: JSONEncoder().encode(world))
    #expect(read == world)
  }
}
