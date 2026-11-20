import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

@Suite("메카·소품 설정(3면도)")
struct DesignSheetTests {
  // MARK: 모눈 간격

  @Test func 모눈은_칸_폭에_8에서_20칸이다() {
    for size in DesignSize.options {
      let guide = DesignGuide(size: size)
      let cells = Format.panelWidth / (guide.gridSpacing * guide.scale)
      #expect(DesignGuide.gridCells.contains(cells), "크기 \(size) m: \(cells)칸")
      // 1 · 2 · 5 × 10ⁿ
      let exponent = (log10(guide.gridSpacing)).rounded(.down)
      let mantissa = guide.gridSpacing / pow(10, exponent)
      #expect([1.0, 2, 5].contains { abs($0 - mantissa) < 1e-9 }, "간격 \(guide.gridSpacing)")
    }
  }

  @Test func 크기마다의_모눈_글자() {
    let labels = DesignSize.options.map { DesignGuide(size: $0).gridLabel }
    #expect(
      labels == [
        "모눈 2 cm", "모눈 10 cm", "모눈 20 cm", "모눈 50 cm", "모눈 1 m", "모눈 2 m", "모눈 10 m",
      ])
  }

  @Test func 모눈_경계값() {
    // 꼭 8칸 · 꼭 20칸도 든다. 둘 다 되면 큰 간격(선이 적은 쪽)을 고른다.
    #expect(designGridSpacing(panelMeters: 8) == 1)  // 1 m 8칸, 0.5 m 16칸
    #expect(designGridSpacing(panelMeters: 20) == 2)  // 2 m 10칸, 1 m 20칸
    #expect(designGridSpacing(panelMeters: 40) == 5)  // 5 m 8칸, 2 m 20칸
    // 경계 바로 밖은 그 간격을 버린다.
    #expect(designGridSpacing(panelMeters: 7.99) == 0.5)  // 1 m는 7.99칸
    #expect(designGridSpacing(panelMeters: 40.01) == 5)  // 2 m는 20.005칸
    #expect(designGridSpacing(panelMeters: 0.16) == 0.02)  // 0.02 m 8칸, 0.01 m 16칸
    #expect(designGridSpacing(panelMeters: 0.1599) == 0.01)
    // 작은 수의 부동소수점 끝자리에도 경계를 놓치지 않는다.
    #expect(designGridSpacing(panelMeters: 0.1 * 3 / 0.3 * 0.8) == 0.1)
  }

  @Test func 어느_칸_폭에도_간격이_있다() {
    var meters = 0.01
    while meters < 2000 {
      let spacing = designGridSpacing(panelMeters: meters)
      let cells = meters / spacing
      #expect(cells >= 8 * (1 - 1e-9) && cells <= 20 * (1 + 1e-9), "칸 폭 \(meters) m: \(cells)칸")
      meters *= 1.037
    }
  }

  // MARK: 축척

  @Test func 크기가_칸_폭의_80퍼센트를_채운다() {
    for size in DesignSize.options {
      let guide = DesignGuide(size: size)
      #expect(abs(size * guide.scale - 0.8 * Format.panelWidth) < 1e-9)
    }
    #expect(DesignGuide(size: 10).scale == 153.6)
  }

  @Test func 칸은_설정화_칸과_같은_자리다() {
    let guide = DesignGuide(size: 10)
    #expect(guide.panels.map(\.view) == [.front, .side, .top])
    #expect(guide.panels.map(\.rect) == Format.panels.map(\.rect))
    #expect(DesignView.allCases.map(\.fileName) == ["front.png", "side.png", "top.png"])
    #expect(DesignView.allCases.map(\.label) == ["정면", "옆", "위"])
  }

  @Test func 선은_바닥과_가운데에_맞춰_깐다() {
    let guide = DesignGuide(size: 10)
    let step = guide.gridSpacing * guide.scale
    for panel in guide.panels {
      let grid = panel.lines.filter { $0.kind == .grid }
      let xs = Set(grid.filter { $0.from.x == $0.to.x }.map(\.from.x))
      let ys = Set(grid.filter { $0.from.y == $0.to.y }.map(\.from.y))
      #expect(xs.contains(panel.rect.midX))
      for x in xs {
        let k = (x - panel.rect.midX) / step
        #expect(abs(k - k.rounded()) < 1e-6)
        #expect(x > panel.rect.minX && x < panel.rect.maxX)
      }
      let center = panel.lines.filter { $0.kind == .center }
      let floor = panel.lines.filter { $0.kind == .floor }
      if panel.view == .top {
        // 위 칸은 가운데 십자, 바닥선 없음.
        #expect(center.count == 2 && floor.isEmpty)
        #expect(ys.contains(DesignGuide.topCenterY))
      } else {
        #expect(center.count == 1 && center[0].from.x == panel.rect.midX)
        #expect(floor.count == 1 && floor[0].from.y == DesignGuide.floorY)
        #expect(ys.contains(DesignGuide.floorY))
        #expect(ys.allSatisfy { $0 <= DesignGuide.floorY && $0 >= DesignGuide.gridTop })
      }
      #expect(panel.lines.filter { $0.kind == .border }.count == 1)
    }
  }

  // MARK: 크기 비교 사람 · 손

  @Test func 사람이_칸에_들어가지_않으면_손이다() {
    let comparisons = DesignSize.options.map { DesignGuide(size: $0).comparison }
    // 1 m는 사람(1.7 m)이 2611 px로 모눈 높이 2160 px를 넘어 손이다.
    #expect(comparisons == [.hand, .hand, .person, .person, .person, .person, .person])
  }

  @Test func 사람은_키_1점7미터로_바닥선_위에_선다() throws {
    for size in [2.0, 5, 10, 30, 100] {
      let guide = DesignGuide(size: size)
      for view in [DesignView.front, .side] {
        let panel = guide.panel(view)
        let box = try #require(panel.figureBounds)
        #expect(abs(box.height - 1.7 * guide.scale) < 1e-6, "크기 \(size) \(view)")
        #expect(abs(box.maxY - DesignGuide.floorY) < 1e-6)
        #expect(panel.rect.contains(box))
        // 그린 선이 자리 안에 있다.
        let points = panel.figure.flatMap(\.points)
        #expect(!points.isEmpty)
        #expect(points.allSatisfy { box.insetBy(dx: -1e-6, dy: -1e-6).contains($0) })
      }
      #expect(guide.panel(.top).figure.isEmpty && guide.panel(.top).figureBounds == nil)
    }
  }

  @Test func 사람은_물건_자리_옆에_선다() throws {
    let guide = DesignGuide(size: 10)
    for view in [DesignView.front, .side] {
      let panel = guide.panel(view)
      let box = try #require(panel.figureBounds)
      let objectRight = panel.rect.midX + 0.4 * panel.rect.width
      #expect(box.minX > objectRight)
      #expect(box.maxX < panel.rect.maxX)
    }
    // 작은 크기에서는 물건 자리에 걸쳐도 칸 밖으로 나가지 않는다.
    for size in [0.3, 1, 2] {
      for view in [DesignView.front, .side] {
        let panel = DesignGuide(size: size).panel(view)
        let box = try #require(panel.figureBounds)
        #expect(box.maxX <= panel.rect.maxX - 0.025 * panel.rect.width + 1e-6)
        #expect(box.minX > panel.rect.midX)
      }
    }
  }

  @Test func 손은_길이_0점19미터로_바닥선_위에_선다() throws {
    for size in [0.3, 1] {
      let guide = DesignGuide(size: size)
      for view in [DesignView.front, .side] {
        let panel = guide.panel(view)
        let box = try #require(panel.figureBounds)
        #expect(abs(box.height - 0.19 * guide.scale) < 1e-6)
        #expect(abs(box.maxY - DesignGuide.floorY) < 1e-6)
        #expect(panel.figure.allSatisfy { $0.kind == .hand })
        #expect(panel.figure.count >= 5, "손가락이 다 그려진다: \(panel.figure.count)획")
      }
      // 정면은 손바닥이라 옆(엄지 쪽 옆모습)보다 넓다.
      let front = try #require(guide.panel(.front).figureBounds)
      let side = try #require(guide.panel(.side).figureBounds)
      #expect(front.width > side.width)
    }
  }

  @Test func 작은_사람은_윤곽만_남긴다() {
    let small = DesignGuide(size: 100).panel(.front).figure
    #expect(Set(small.map(\.kind)).isSubset(of: [.head, .torso, .limb]))
    let large = DesignGuide(size: 2).panel(.front).figure
    #expect(large.contains { $0.kind == .hand })
    #expect(!large.contains { $0.kind == .hair })
  }

  @Test func 크기를_바꾸면_기초선만_바뀐다() {
    #expect(DesignGuide(size: 10) == DesignGuide(size: 10))
    #expect(DesignGuide(size: 10) != DesignGuide(size: 30))
    // 잘못된 크기는 처음 값으로 깐다.
    #expect(DesignGuide(size: 0).size == 10)
  }

  // MARK: 문서

  @Test func 새_문서의_처음_크기() {
    let mecha = DesignDocument.new(name: "열차", kind: .mecha)
    let prop = DesignDocument.new(name: "물통", kind: .prop)
    #expect(mecha.size == 10 && prop.size == 1)
    #expect(DesignDocument.new(name: "드론", kind: .mecha, size: 2).size == 2)
    #expect(mecha.layers.map(\.name) == ["레이어 1"] && mecha.activeLayerID == mecha.layers[0].id)
    #expect(mecha.guideVisible && mecha.guideOpacity == 1)
    #expect(mecha.canvasSize == (Format.canvasWidth, Format.canvasHeight))
    #expect(DesignDocument.isValidID(mecha.id))
    #expect(DesignKind.allCases.map(\.label) == ["메카 설정", "소품 설정"])
  }

  @Test func 문서를_저장하고_다시_읽는다() throws {
    var document = DesignDocument.new(name: "증기선", kind: .mecha, size: 30)
    document.addLayer()
    document.guideOpacity = 0.4
    let read = try JSONDecoder().decode(
      DesignDocument.self, from: JSONEncoder().encode(document))
    #expect(read == document)
  }

  @Test func 기본_이름은_탭마다_다음_번호다() {
    #expect(DesignDocument.defaultName(kind: .mecha, existing: []) == "메카 1")
    #expect(DesignDocument.defaultName(kind: .prop, existing: ["소품 3", "메카 9", "물통"]) == "소품 4")
  }

  @Test func 길이_글자() {
    #expect(formatLength(1) == "1 m")
    #expect(formatLength(10) == "10 m")
    #expect(formatLength(0.5) == "50 cm")
    #expect(formatLength(0.02) == "2 cm")
    #expect(formatLength(0.005) == "5 mm")
    #expect(
      DesignSize.options.map(DesignSize.label) == [
        "0.3 m", "1 m", "2 m", "5 m", "10 m", "30 m", "100 m",
      ])
  }
}

@Suite("설정 탭의 참고 종류")
struct SettingReferenceKindTests {
  @Test func 탭_순서와_이름() {
    #expect(ReferenceKind.allCases == [.character, .world, .mecha, .prop, .story])
    #expect(ReferenceKind.allCases.map(\.label) == ["캐릭터", "미술", "메카", "소품", "장면"])
    #expect(ReferenceKind.allCases.filter(\.isRead) == [.character, .world, .story])
  }

  @Test func 저장된_세계관_참고는_미술로_읽힌다() throws {
    let json = """
      {"id":"a","name":"골목","addedAt":"2026-01-01T00:00:00Z","fileName":"original.jpg",
      "width":10,"height":10,"contentHash":"x","kind":"world"}
      """
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let image = try decoder.decode(ReferenceImage.self, from: Data(json.utf8))
    #expect(image.kind == .world && image.kind?.label == "미술")
    var mecha = image
    mecha.kind = .mecha
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let back = try decoder.decode(ReferenceImage.self, from: encoder.encode(mecha))
    #expect(back.kind == .mecha)
  }

  @Test func 가져오기_폴더() {
    #expect(ReferenceKind.allCases.map(\.importFolderName) == ["캐릭터", "미술", "메카", "소품", "장면"])
    #expect(ReferenceKind.world.legacyImportFolderNames == ["세계관"])
    #expect(!ReferenceKind.world.renamesLegacyImportFolder)
    #expect(ReferenceKind.story.legacyImportFolderNames == ["스토리"])
    #expect(ReferenceKind.story.renamesLegacyImportFolder)
  }

  @Test func 탭_폴더는_하위_폴더_안의_그림까지_담는다() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appending(
      path: "import-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? fm.removeItem(at: root) }
    let art = root.appending(path: "미술", directoryHint: .isDirectory)
    for path in [
      "미술/b/실외기 · 정면.png", "미술/a/깊이/기둥 · 옆.jpg", "미술/맨 위.png", "미술/a/설명.txt",
      "미술/.숨김/c.png", "미술/a/.d.png", "바깥.png", "다른/e.png",
    ] {
      let url = root.appending(path: path)
      try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data([0]).write(to: url)
    }
    // 순서는 기기 언어의 정렬을 따르므로 무엇이 들어오는지만 본다.
    let nested = LibraryFolder.importCandidates(in: art, nested: true).map(\.lastPathComponent)
    #expect(nested.count == 3)
    #expect(Set(nested) == ["기둥 · 옆.jpg", "실외기 · 정면.png", "맨 위.png"])
    // 맨 위(「가져오기」)는 하위 폴더를 보지 않는다 — 탭 폴더가 그 안에 있다.
    let top = LibraryFolder.importCandidates(in: root, nested: false).map(\.lastPathComponent)
    #expect(top == ["바깥.png"])
    // 이름은 파일 이름에서 확장자만 뗀다(하위 폴더 이름은 붙이지 않는다).
    #expect(ReferenceImage.name(fromFileName: "실외기 · 정면.png") == "실외기 · 정면")
  }

  @Test func 메카_소품은_겹침이_없다() {
    #expect(ReferenceOverlay.shown(in: .mecha).isEmpty)
    #expect(ReferenceOverlay.shown(in: .prop).isEmpty)
  }

  @Test func 자동_나누기는_메카_소품으로_보내지_않는다() {
    let labels: [[String: Double]] = [[:], ["outdoor": 0.9], ["vehicle": 0.9, "train": 0.9]]
    for label in labels {
      let kind = sortedKind(people: [], aspect: 1.5, labels: label)
      #expect([ReferenceKind.world, .story].contains(kind))
    }
  }
}

@Suite("서재의 메카·소품 설정")
struct DesignLibraryTests {
  @Test func 책은_메카_소품_설정을_가리킨다() throws {
    var library = Library()
    let made = library.addBook(title: "책", cover: .olive, now: Date())
    let book = try #require(made)
    let added = library.addDesign("d1", to: book.id)
    let again = library.addDesign("d1", to: book.id)
    #expect(added && !again)
    #expect(library.book(containingDesign: "d1")?.id == book.id)
    library.removeDesign("d1")
    #expect(library.book(containingDesign: "d1") == nil)
  }

  @Test func 메카_소품_목록이_없던_서재도_읽는다() throws {
    let json = """
      {"version":1,"books":[{"id":"b","title":"첫 번째 책","cover":"rust",
      "createdAt":"2026-01-01T00:00:00Z","characterIDs":["주인공"],"worldIDs":[],"storyIDs":[]}]}
      """
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let library = try decoder.decode(Library.self, from: Data(json.utf8))
    #expect(library.books[0].designIDs.isEmpty && library.books[0].characterIDs == ["주인공"])
  }

  @Test func 서재가_없으면_메카_소품도_첫_번째_책에_담는다() throws {
    let root = FileManager.default.temporaryDirectory.appending(
      path: "design-library-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = LibraryFolder(root: root)
    let document = DesignDocument.new(name: "드론", kind: .mecha)
    let dir = try #require(folder.designDir(document.id))
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try JSONEncoder().encode(document).write(to: dir.appending(path: "document.json"))
    let (library, outcome) = try folder.loadLibrary()
    #expect(outcome == .migrated)
    #expect(library.books.map(\.designIDs) == [[document.id]])
    #expect(folder.designDir("../x") == nil)
  }
}
