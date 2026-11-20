import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

@Suite("참고 보드")
struct ReferenceBoardTests {
  // MARK: 보드

  @Test func 그림_이름과_담을_파일() {
    #expect(ReferenceImage.defaultName(existing: []) == "참고 1")
    #expect(ReferenceImage.defaultName(existing: ["참고 2", "골목", "참고 9"]) == "참고 10")
    #expect(ReferenceImage.name(fromFileName: "산 위 절.heic") == "산 위 절")
    #expect(ReferenceImage.name(fromFileName: "  .png") == nil)
    #expect(ReferenceImage.isImportCandidate(fileName: "a.JPG"))
    #expect(ReferenceImage.isImportCandidate(fileName: "콘셉트.webp"))
    #expect(!ReferenceImage.isImportCandidate(fileName: ".DS_Store"))
    #expect(!ReferenceImage.isImportCandidate(fileName: ".숨은.png"))
    #expect(!ReferenceImage.isImportCandidate(fileName: "메모.txt"))
    #expect(ReferenceImage.originalFileName(extension: "HEIC") == "original.heic")
    #expect(ReferenceImage.originalFileName(extension: "") == "original.jpg")
  }

  @Test func 담은_그림은_그_책_폴더_안에_있다() throws {
    let folder = LibraryFolder(root: URL(fileURLWithPath: "/tmp/folio"))
    let book = Book(title: "책", cover: .olive, createdAt: Date())
    let dir = try #require(folder.referenceDir(bookID: book.id, id: "r1"))
    #expect(dir.path(percentEncoded: false) == "/tmp/folio/Books/\(book.id)/References/r1/")
    #expect(folder.referenceDir(bookID: "..", id: "r1") == nil)
    #expect(folder.referenceDir(bookID: book.id, id: "../x") == nil)
    #expect(folder.importDir.path(percentEncoded: false) == "/tmp/folio/가져오기/")
  }

  @Test func 가져온_그림은_마지막으로_연_책_없으면_첫_번째_책에_담는다() {
    let now = Date()
    var library = Library.firstLaunch(characterIDs: ["a"], now: now)
    let first = library.books[0]
    let other = library.addBook(title: "두 번째", cover: .navy, now: now)!
    #expect(library.referenceImportBook(lastOpenedID: other.id)?.id == other.id)
    #expect(library.referenceImportBook(lastOpenedID: nil)?.id == first.id)
    #expect(library.referenceImportBook(lastOpenedID: "지운 책")?.id == first.id)
    library.removeBook(first.id)
    #expect(library.referenceImportBook(lastOpenedID: nil) == nil)
    #expect(Library().referenceImportBook(lastOpenedID: nil) == nil)
  }

  @Test func 그림_비율에_가장_가까운_화면_비율() {
    #expect(FrameAspect.nearest(to: 1920.0 / 1080) == .wide)
    #expect(FrameAspect.nearest(to: 1.5) == .standard)
    #expect(FrameAspect.nearest(to: 1.05) == .square)
    #expect(FrameAspect.nearest(to: 0.6) == .tall)
    #expect(FrameAspect.nearest(to: 2.5) == .cinema)
    #expect(FrameAspect.nearest(to: 0) == .wide)
  }

  // MARK: 캔버스에 놓기

  @Test func 참고_그림은_비율을_지켜_캔버스를_덮는다() {
    // 2:1 그림을 16:9 캔버스에: 높이를 맞추고 좌우가 넘친다.
    let wide = ReferenceFrame(aspect: 2, canvas: CGSize(width: 3840, height: 2160))
    #expect(wide.rect == CGRect(x: -240, y: 0, width: 4320, height: 2160))
    // 세로 그림을 16:9 캔버스에: 폭을 맞추고 위아래가 넘친다.
    let tall = ReferenceFrame(aspect: 0.5, canvas: CGSize(width: 3840, height: 2160))
    #expect(tall.rect.width == 3840 && tall.rect.height == 7680)
    #expect(tall.rect.midY == 1080)
    #expect(wide.point(CGPoint(x: 0.5, y: 0.5)) == CGPoint(x: 1920, y: 1080))
    #expect(ReferenceUnderlay.pixelSize(canvas: (3840, 2160)) == (2560, 1440))
    #expect(ReferenceUnderlay.pixelSize(canvas: (2160, 3840)) == (1440, 2560))
  }

  var reading: ReadComposition {
    ReadComposition(
      aspect: 16.0 / 9, grid: .thirds, horizon: HorizonLine(height: 0.7, tilt: 4),
      vanishingPoints: [
        VanishingPoint(position: CGPoint(x: 0.3, y: 0.65)),
        VanishingPoint(position: CGPoint(x: 1.6, y: 0.75)),
        // 셀 수 없이 먼 점(나란한 세로선)은 원근선을 긋지 않는다.
        VanishingPoint(position: CGPoint(x: 0.5, y: -900), role: .vertical),
      ],
      subject: CGPoint(x: 2.0 / 3, y: 1.0 / 3))
  }

  func distance(from p: CGPoint, toLine a: CGPoint, _ b: CGPoint) -> Double {
    let (dx, dy) = (b.x - a.x, b.y - a.y)
    return abs((p.x - a.x) * dy - (p.y - a.y) * dx) / hypot(dx, dy)
  }

  @Test func 참고_구도는_지평선_원근선_주인공_자리를_긋는다() throws {
    let size = CGSize(width: 3840, height: 2160)
    let guide = ReferenceGuide(name: "골목", composition: reading)
    let strokes = referenceGuideStrokes(guide, canvasSize: size)
    let frame = ReferenceFrame(aspect: reading.aspect, canvas: size)

    let horizon = try #require(strokes.first { $0.kind == .horizon })
    let through = frame.point(CGPoint(x: 0.5, y: 0.7))
    #expect(distance(from: through, toLine: horizon.points[0], horizon.points[1]) < 1e-6)
    let angle =
      atan2(horizon.points[1].y - horizon.points[0].y, horizon.points[1].x - horizon.points[0].x)
      * 180 / .pi
    #expect(abs(angle - 4) < 1e-9)
    #expect(horizon.ink.dashed)

    // 원근선은 모두 제 소실점을 지난다. 그림 안의 소실점에는 십자 표시를 한다.
    let rays = strokes.filter { $0.kind == .perspective }
    let inside = frame.point(CGPoint(x: 0.3, y: 0.65))
    let outside = frame.point(CGPoint(x: 1.6, y: 0.75))
    #expect(rays.count >= perspectiveRayCount * 2)
    #expect(
      rays.allSatisfy {
        min(
          distance(from: inside, toLine: $0.points[0], $0.points[1]),
          distance(from: outside, toLine: $0.points[0], $0.points[1])) < 1e-6
      })
    let canvas = CGRect(origin: .zero, size: size).insetBy(dx: -1e-6, dy: -1e-6)
    #expect(rays.allSatisfy { $0.points.allSatisfy(canvas.contains) })
    #expect(strokes.filter { $0.kind == .vanishingPoint }.count == 2)

    let ring = try #require(strokes.first { $0.kind == .subject && $0.closed })
    let center = frame.point(CGPoint(x: 2.0 / 3, y: 1.0 / 3))
    let mean = ring.points.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
    #expect(abs(mean.x / Double(ring.points.count) - center.x) < 1e-6)
    #expect(abs(mean.y / Double(ring.points.count) - center.y) < 1e-6)
  }

  @Test func 끈_겹침과_숨긴_참고_구도는_긋지_않는다() {
    let size = CGSize(width: 3840, height: 2160)
    var guide = ReferenceGuide(name: "골목", composition: reading, shows: [.horizon])
    let strokes = referenceGuideStrokes(guide, canvasSize: size)
    #expect(strokes.map(\.kind) == [.horizon])
    guide.isVisible = false
    #expect(referenceGuideStrokes(guide, canvasSize: size).isEmpty)
  }

  // MARK: 이 구도로 시작하기

  @Test func 스토리_스케치의_처음_카메라는_읽은_구도에_맞는다() throws {
    let proportions = ProportionSet.defaults(heads: 7)
    var composition = reading
    composition.subject = CGPoint(x: 0.4, y: 0.45)
    for aspect in [FrameAspect.wide, .tall] {
      let state = SceneCameraState.matching(
        composition, aspect: aspect, proportions: proportions)
      let (w, h) = aspect.canvasSize
      let size = CGSize(width: w, height: h)
      let frame = ReferenceFrame(aspect: composition.aspect, canvas: size)
      #expect(state.lens == composition.lens)
      #expect(state.roll == 4)
      let subject = frame.point(composition.subject!)
      #expect(abs(state.frame.x * size.width - subject.x) < 1e-6)
      #expect(abs(state.frame.y * size.height - subject.y) < 1e-6)
      // 카메라의 지평선이 읽은 지평선과 겹친다(같은 기울기, 같은 점을 지난다).
      let camera = SceneCamera(state, size: size)
      let (a, b) = camera.horizon
      let through = frame.point(CGPoint(x: 0.5, y: 0.7))
      #expect(distance(from: through, toLine: a, b) < 0.5)
      // 마네킹 머리 끝과 발바닥이 프레임 안에 든다.
      let body = Skeleton(proportions: proportions).pose(.stand)
      let rect = CGRect(origin: .zero, size: size)
      for p in [body.headTop] + body.soles(.left) + body.soles(.right) {
        let q = try #require(camera.project(p))
        #expect(rect.contains(q))
      }
    }
  }

  @Test func 스토리_스케치는_구도선_앵글_참고_구도를_이어받는다() {
    var settings = SceneSettings(aspect: .wide)
    let guide = ReferenceGuide(name: "골목", composition: reading)
    settings.start(from: guide, proportions: .defaults(heads: 6))
    #expect(settings.composition == .thirds)
    #expect(settings.reference == guide)
    #expect(settings.angle == reading.angle)
    #expect(settings.roll == 4)
    #expect(settings.camera != nil)
    #expect(!settings.cameraIsQuick(proportions: .defaults(heads: 6)))

    var world = WorldDocument.new(name: "골목")
    var golden = guide
    golden.composition.grid = .golden
    world.start(from: golden)
    #expect(world.composition == .golden)
    // 읽은 소실점으로 원근 격자를 깔고, 격자가 긋는 지평선·원근선은 참고 구도에서 뺀다.
    #expect(world.perspective?.kind == .two)
    var trimmed = golden
    trimmed.shows.subtract([.horizon, .perspective])
    #expect(world.reference == trimmed)
  }

  // MARK: 저장 호환

  @Test func 참고_구도와_밑깔림이_없던_세계관_문서가_그대로_열린다() throws {
    let json = """
      {"id":"w1","name":"항구","aspect":"cinema","composition":"golden",
       "layers":[{"id":"5C1E3D2A-0000-4000-8000-000000000001","name":"레이어 1","isVisible":true,"opacity":0.8}],
       "activeLayerID":"5C1E3D2A-0000-4000-8000-000000000001","guideVisible":false,"guideOpacity":0.4}
      """
    let world = try JSONDecoder().decode(WorldDocument.self, from: Data(json.utf8))
    #expect(world.name == "항구" && world.aspect == .cinema && world.composition == .golden)
    #expect(world.layers.count == 1 && world.layers[0].opacity == 0.8)
    #expect(!world.guideVisible && world.guideOpacity == 0.4)
    #expect(world.reference == nil && world.underlay == nil)
  }

  @Test func 참고_구도와_밑깔림이_없던_장면이_그대로_열린다() throws {
    let json = """
      {"id":"s1","name":"장면 1","characterID":"leader",
       "settings":{"aspect":"wide","motion":"walk","shot":"knee","angle":"low","yaw":45,"dutch":0,
                   "composition":"diagonal","showsFloor":false},
       "layers":[{"id":"5C1E3D2A-0000-4000-8000-000000000002","name":"레이어 1","isVisible":true,"opacity":1}],
       "activeLayerID":"5C1E3D2A-0000-4000-8000-000000000002","guideVisible":true,"guideOpacity":1}
      """
    let scene = try JSONDecoder().decode(SceneDocument.self, from: Data(json.utf8))
    #expect(scene.settings.motion == .walk && scene.settings.composition == .diagonal)
    #expect(scene.settings.reference == nil)
    #expect(scene.underlay == nil)
    #expect(scene.mode == .drawing)
  }

  @Test func 참고_구도와_밑깔림을_저장했다_읽으면_같다() throws {
    var world = WorldDocument.new(name: "골목", aspect: .tall)
    world.start(from: ReferenceGuide(name: "골목", composition: reading, shows: [.subject]))
    world.underlay = ReferenceUnderlay(fileName: "underlay.jpg", opacity: 0.2, isVisible: false)
    let readWorld = try JSONDecoder().decode(
      WorldDocument.self, from: JSONEncoder().encode(world))
    #expect(readWorld == world)

    var scene = SceneDocument.new(name: "장면")
    scene.settings.start(
      from: ReferenceGuide(name: "골목", composition: reading), proportions: .defaults(heads: 7))
    scene.underlay = ReferenceUnderlay(fileName: "underlay.png")
    let readScene = try JSONDecoder().decode(
      SceneDocument.self, from: JSONEncoder().encode(scene))
    #expect(readScene == scene)
  }

  // MARK: 참고 스케치의 원근선

  /// 소실점 하나와 그 점으로 모이는 건물 선 `lines`개(길이가 다르게).
  func reading(_ points: [VanishingPoint], lines: Int = 12) -> CompositionReading {
    var c = ReadComposition(aspect: 1.5, horizon: HorizonLine(height: 0.4))
    c.vanishingPoints = points
    c.buildingLines = points.indices.flatMap { i in
      (0..<lines).map { k -> BuildingLine in
        let v = points[i].position
        let a = CGPoint(x: 0.1 + Double(k) * 0.06, y: 0.9)
        let t = 0.2 + Double(k) * 0.03
        return BuildingLine(
          a: a, b: CGPoint(x: a.x + (v.x - a.x) * t, y: a.y + (v.y - a.y) * t), vanishingPoint: i)
      }
    }
    return CompositionReading(detected: c)
  }

  @Test func 근거가_있는_소실점마다_성긴_부채와_긴_건물_선_8개를_긋는다() throws {
    let inside = VanishingPoint(position: CGPoint(x: 0.6, y: 0.4), spread: 150)
    let outside = VanishingPoint(position: CGPoint(x: 1.8, y: 0.4), spread: 50)
    let r = reading([inside, outside])
    #expect(r.fanPoints == [0, 1])
    let size = CGSize(width: 1500, height: 1000)
    let p = referencePerspective(r, canvasSize: size)
    // 그림 안 소실점은 둘레에 12개, 밖이면 그림을 가로질러 11개.
    #expect(p.rays.count == 12 + referenceFanDensity)
    let canvas = CGRect(origin: .zero, size: size).insetBy(dx: -1e-6, dy: -1e-6)
    #expect(p.rays.allSatisfy { $0.allSatisfy(canvas.contains) })
    #expect(p.points.count == 2)
    // 소실점마다 길이 순으로 8개.
    #expect(p.buildings.count == 2 * referenceBuildingLines)
    let lengths = r.current.strongestBuildingLines(0).map {
      hypot(($0.b.x - $0.a.x) * 1.5, $0.b.y - $0.a.y)
    }
    #expect(lengths == lengths.sorted(by: >))
  }

  @Test func 근거가_약한_소실점은_부채를_긋지_않고_고치면_긋는다() throws {
    // 모인 각이 좁은 점.
    var narrow = reading([VanishingPoint(position: CGPoint(x: 2.2, y: 0.4), spread: 20)])
    #expect(narrow.fanPoints.isEmpty)
    #expect(
      referencePerspective(narrow, canvasSize: CGSize(width: 1500, height: 1000)).rays.isEmpty)
    #expect(narrow.perspectiveSummary.hasPrefix("원근이 약함"))
    narrow.current.vanishingPoints[0].position = CGPoint(x: 2.0, y: 0.45)
    #expect(narrow.fanPoints == [0])
    // 소실점이 넷이면 셋 넘게 모인 결(숲·풀)로 보고 긋지 않는다. 손으로 더한 점은 긋는다.
    var many = reading(
      (0..<4).map {
        VanishingPoint(position: CGPoint(x: 0.2 + Double($0) * 0.2, y: 0.4), spread: 150)
      })
    #expect(many.fanPoints.isEmpty)
    many.current.vanishingPoints.append(VanishingPoint(position: CGPoint(x: 0.5, y: 0.5)))
    #expect(many.fanPoints == [4])
    #expect(
      reading([VanishingPoint(position: CGPoint(x: 0.5, y: 0.4), spread: 150)]).perspectiveSummary
        .hasPrefix("1점 투시"))
  }
}
