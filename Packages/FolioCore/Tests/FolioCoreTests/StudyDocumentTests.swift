import Foundation
import Testing

@testable import FolioCore

@Suite("그림 문서")
struct StudyDocumentTests {
  @Test func 캔버스는_원본_비율이고_긴_변이_2400이다() {
    #expect(StudyDocument.canvasSize(aspect: 4.0 / 3) == (2400, 1800))
    #expect(StudyDocument.canvasSize(aspect: 2.0 / 3) == (1600, 2400))
    #expect(StudyDocument.canvasSize(aspect: 1) == (2400, 2400))
    // 짧은 변은 반올림하고 1 px 아래로 줄지 않는다.
    #expect(StudyDocument.canvasSize(aspect: 1920.0 / 1081) == (2400, 1351))
    #expect(StudyDocument.canvasSize(aspect: 10_000) == (2400, 1))
    // 비율을 모르면 정사각형.
    #expect(StudyDocument.canvasSize(aspect: 0) == (2400, 2400))
    #expect(StudyDocument.canvasSize(aspect: .nan) == (2400, 2400))
  }

  @Test func 새_문서는_레이어_1_하나로_트레이싱에서_시작한다() {
    let study = StudyDocument.new(
      name: "주인공 전신", kind: .character, aspect: 0.75, originalFileName: "original.jpg")
    #expect(study.canvasSize == (1800, 2400))
    #expect(study.layers.map(\.name) == ["레이어 1"])
    #expect(study.activeLayerID == study.layers[0].id)
    #expect(study.mode == .trace)
    #expect(study.originalVisible && study.originalOpacity == 0.4)
    #expect(study.kind == .character)
    #expect(StudyDocument.isValidID(study.id))
    let copy = StudyDocument.new(
      name: "주인공", kind: .character, aspect: 1, originalFileName: "original.png", mode: .copy)
    #expect(copy.mode == .copy)
    #expect(StudyMode.allCases.map(\.label) == ["트레이싱", "모작"])
  }

  @Test func 이_그림_고치기는_캔버스를_채운_그림_레이어_하나로_시작한다() {
    let study = StudyDocument.picture(
      name: "주인공 전신 2", pictureName: "주인공 전신", kind: .character, aspect: 0.75)
    #expect(study.canvasSize == (1800, 2400))
    #expect(study.name == "주인공 전신 2" && study.kind == .character)
    #expect(study.layers.map(\.name) == ["그림 · 주인공 전신"])
    #expect(study.activeLayerID == study.layers[0].id)
    // 그림이 캔버스를 꼭 채우고, 원본은 그림 레이어가 기억한다 — 레이어 밖 원본은 없다.
    #expect(study.layers[0].original == PictureOriginal(x: 0, y: 0, width: 1800, height: 2400))
    #expect(!study.hasOriginal && study.originalFileName == nil)
    #expect(study.pictureView == nil)
    #expect(PictureView.resolved(study.pictureView, layers: study.layers) == .edited)
    #expect(StudyDocument.isValidID(study.id))
  }

  @Test func 이_그림_고치기의_원본은_비지_않은_곳만_담고_벗어나면_캔버스_전체다() {
    let trimmed = PictureOriginal(x: 10, y: 0, width: 2380, height: 1350)
    let study = StudyDocument.picture(
      name: "바다", pictureName: "바다", kind: .story, aspect: 16.0 / 9, original: trimmed)
    #expect(study.canvasSize == (2400, 1350))
    #expect(study.layers[0].original == trimmed)
    let outside = PictureOriginal(x: 100, y: 0, width: 2400, height: 1350)
    let fixed = StudyDocument.picture(
      name: "바다", pictureName: "바다", kind: .story, aspect: 16.0 / 9, original: outside)
    #expect(fixed.layers[0].original == PictureOriginal(x: 0, y: 0, width: 2400, height: 1350))
  }

  @Test func 저장하고_다시_읽으면_그대로다() throws {
    var study = StudyDocument.new(
      name: "모작", kind: .character, aspect: 1.5, originalFileName: "original.heic", mode: .copy)
    study.addLayer()
    study.originalVisible = false
    study.originalOpacity = 0.65
    study.mirrorX = 812.5
    study.pictureView = .pencil
    let data = try JSONEncoder().encode(study)
    #expect(try JSONDecoder().decode(StudyDocument.self, from: data) == study)
  }

  @Test func 나중에_들어온_값이_빠진_문서도_읽는다() throws {
    let layer = UUID()
    let json = """
      {"id":"s1","name":"옛 모작","width":2400,"height":1600,"originalFileName":"original.jpg",
      "layers":[{"id":"\(layer.uuidString)","name":"레이어 1","isVisible":true,"opacity":1}],
      "activeLayerID":"\(layer.uuidString)","kind":"미래의 탭","mode":"미래의 상태"}
      """
    let study = try JSONDecoder().decode(StudyDocument.self, from: Data(json.utf8))
    #expect(study.kind == .character && study.mode == .trace)
    #expect(study.originalVisible && study.originalOpacity == StudyDocument.defaultOriginalOpacity)
    #expect(study.mirrorX == nil && study.hasOriginal)
    #expect(study.canvasSize == (2400, 1600))
  }

  /// 앞 빌드가 쓴 모작 문서(그림 레이어를 넣은 것)에 처음 값이 아닌 원본 켜기·불투명도와 처음 그림 문서 시절의 기초선 값을 얹었다.
  private let copyStudy = #"""
    {"layers":[{"opacity":1,"id":"E2D9991C-A19C-4B0A-B567-08E5F1E90976","isVisible":true,"name":"레이어 1"},{"opacity":1,"original":{"y":32,"x":146,"height":1829,"width":2188},"id":"8647E7C9-A358-40A6-A1BF-913C2EE71E5B","isVisible":true,"name":"그림 · school-of-athens"}],"mode":"copy","activeLayerID":"8647E7C9-A358-40A6-A1BF-913C2EE71E5B","originalOpacity":0.65,"height":1861,"name":"school-of-athens","kind":"story","id":"bbef97a0-2f61-4fe5-a528-aa8100803ea9","originalFileName":"original.jpeg","originalVisible":false,"width":2400,"guideVisible":true,"guideOpacity":0.55,"guide":{"heads":7,"lines":[1,2.5]}}
    """#

  @Test func 트레이싱_모작_시절_문서는_모든_키를_그대로_다시_쓴다() throws {
    var study = try JSONDecoder().decode(StudyDocument.self, from: Data(copyStudy.utf8))
    #expect(study.hasOriginal && study.mode == .copy)
    #expect(!study.originalVisible && study.originalOpacity == 0.65)
    #expect(study.otherKeys.keys.sorted() == ["guide", "guideOpacity", "guideVisible"])
    // 편집 화면이 고치는 값만 바뀌고, 나머지 키와 값은 그대로다.
    study.pictureView = .originalAndPencil
    study.mirrorX = 900
    let written = try JSONEncoder().encode(study)
    let before = try #require(
      try JSONSerialization.jsonObject(with: Data(copyStudy.utf8)) as? NSDictionary)
    let after = try #require(try JSONSerialization.jsonObject(with: written) as? NSDictionary)
    let expected = NSMutableDictionary(dictionary: before)
    expected["pictureView"] = "originalAndPencil"
    expected["mirrorX"] = 900
    #expect(after == expected)
    #expect(try JSONDecoder().decode(StudyDocument.self, from: written) == study)
  }

  @Test func 빈_그림은_고른_비율의_캔버스이고_원본이_없다() throws {
    #expect(PictureAspect.allCases.map(\.label) == ["16:9", "4:3", "1:1", "9:16", "2.39:1"])
    #expect(PictureAspect.wide.canvasSize == (2400, 1350))
    #expect(PictureAspect.standard.canvasSize == (2400, 1800))
    #expect(PictureAspect.square.canvasSize == (2400, 2400))
    #expect(PictureAspect.tall.canvasSize == (1350, 2400))
    #expect(PictureAspect.cinema.canvasSize == (2400, 1004))
    #expect(
      ReferenceKind.allCases.map(PictureAspect.preferred) == [.tall, .wide, .square, .wide])
    let blank = StudyDocument.blank(name: "물건 1", kind: .object, aspect: .square)
    #expect(blank.canvasSize == (2400, 2400) && !blank.hasOriginal)
    #expect(blank.layers.map(\.name) == ["레이어 1"])
    // 원본이 없으면 상태 전환도 밑그림도 없다.
    var traced = blank
    traced.mode = .copy
    #expect(!traced.isCopying && !traced.showsOriginalUnderCanvas)
    let data = try JSONEncoder().encode(blank)
    #expect(!String(decoding: data, as: UTF8.self).contains("originalFileName"))
    #expect(try JSONDecoder().decode(StudyDocument.self, from: data) == blank)
  }

  @Test func 원본이_있으면_트레이싱에서만_캔버스_밑에_깔린다() {
    var study = StudyDocument.new(
      name: "소녀", kind: .world, aspect: 1, originalFileName: "original.jpg")
    #expect(study.showsOriginalUnderCanvas && !study.isCopying)
    study.originalVisible = false
    #expect(!study.showsOriginalUnderCanvas)
    study.mode = .copy
    study.originalVisible = true
    #expect(!study.showsOriginalUnderCanvas && study.isCopying)
  }

  @Test func 빈_그림_이름은_탭마다_다음_번호다() {
    #expect(StudyDocument.defaultName(kind: .character, existing: []) == "캐릭터 1")
    #expect(
      StudyDocument.defaultName(kind: .character, existing: ["캐릭터 2", "주인공", "캐릭터 9"])
        == "캐릭터 10")
    #expect(StudyDocument.defaultName(kind: .world, existing: ["세계관 3", "미술 1"]) == "미술 4")
    #expect(StudyDocument.defaultName(kind: .object, existing: ["물건 1"]) == "물건 2")
    #expect(StudyDocument.defaultName(kind: .story, existing: ["장면 5", "장면 x"]) == "장면 6")
  }

  @Test func 같은_이름이면_비어_있는_가장_작은_번호를_붙인다() {
    #expect(StudyDocument.uniqueName("소녀", existing: []) == "소녀")
    #expect(StudyDocument.uniqueName("소녀", existing: ["주인공"]) == "소녀")
    #expect(StudyDocument.uniqueName("소녀", existing: ["소녀"]) == "소녀 2")
    #expect(StudyDocument.uniqueName("소녀", existing: ["소녀", "소녀 2", "소녀 4"]) == "소녀 3")
    #expect(StudyDocument.uniqueName("소녀 2", existing: ["소녀 2"]) == "소녀 2 2")
  }

  @Test func 원본_파일_이름은_한_겹짜리만_받는다() {
    #expect(StudyDocument.isValidOriginalFileName("original.jpg"))
    #expect(!StudyDocument.isValidOriginalFileName(""))
    #expect(!StudyDocument.isValidOriginalFileName("../original.jpg"))
    #expect(!StudyDocument.isValidOriginalFileName(".hidden"))
    #expect(!StudyDocument.isValidOriginalFileName("a\\b.jpg"))
  }
}

@Suite("서재의 그림 문서")
struct StudyLibraryTests {
  @Test func 책은_모작_문서를_가리킨다() throws {
    var library = Library()
    let first = library.addBook(title: "가", cover: .rust, now: Date())
    let second = library.addBook(title: "나", cover: .ink, now: Date())
    let a = try #require(first).id
    let b = try #require(second).id
    let added = library.addStudy("s1", to: a)
    let intoOther = library.addStudy("s1", to: b)
    #expect(added && !intoOther)
    #expect(library.book(containingStudy: "s1")?.id == a)
    library.removeStudy("s1")
    #expect(library.book(containingStudy: "s1") == nil)
    #expect(library.book(a)?.studyIDs.isEmpty == true)
  }

  @Test func 모작_목록이_없던_서재도_읽고_다시_쓰면_목록이_생긴다() throws {
    let json = """
      {"version":1,"books":[{"id":"b","title":"첫 번째 책","cover":"rust",
      "createdAt":"2026-01-01T00:00:00Z","characterIDs":["주인공"],"worldIDs":["w"],"storyIDs":["s"],
      "designIDs":["d"]}]}
      """
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    var library = try decoder.decode(Library.self, from: Data(json.utf8))
    let book = library.books[0]
    #expect(book.studyIDs.isEmpty)
    #expect(book.characterIDs == ["주인공"] && book.worldIDs == ["w"] && book.designIDs == ["d"])
    library.addStudy("s1", to: "b")
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let again = try decoder.decode(Library.self, from: encoder.encode(library))
    #expect(again == library && again.books[0].studyIDs == ["s1"])
  }

  @Test func 서재가_없으면_모작_문서도_첫_번째_책에_담는다() throws {
    let root = FileManager.default.temporaryDirectory.appending(
      path: "study-library-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = LibraryFolder(root: root)
    let study = StudyDocument.new(
      name: "모작", kind: .character, aspect: 1, originalFileName: "original.jpg")
    let dir = try #require(folder.studyDir(study.id))
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try JSONEncoder().encode(study).write(to: dir.appending(path: "document.json"))
    #expect(folder.studyIDs() == [study.id])
    let (library, outcome) = try folder.loadLibrary()
    #expect(outcome == .migrated)
    #expect(library.books.map(\.studyIDs) == [[study.id]])
    #expect(folder.studyDir("../x") == nil)
    #expect(Library.firstLaunch(characterIDs: [], studyIDs: ["s"], now: Date()).books.count == 1)
  }
}
