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
}

@Suite("설정 탭의 참고 종류")
struct SettingReferenceKindTests {
  @Test func 탭_순서와_이름() {
    #expect(ReferenceKind.allCases == [.character, .world, .object, .story])
    #expect(ReferenceKind.allCases.map(\.label) == ["캐릭터", "미술", "물건", "장면"])
  }

  private func referenceJSON(kind: String?) -> Data {
    let field = kind.map { ",\"kind\":\"\($0)\"" } ?? ""
    return Data(
      """
      {"id":"a","name":"골목","addedAt":"2026-01-01T00:00:00Z","fileName":"original.jpg",
      "width":10,"height":10,"contentHash":"x"\(field)}
      """.utf8)
  }

  private var decoder: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }

  @Test func 저장된_세계관_참고는_미술로_읽힌다() throws {
    let image = try decoder.decode(ReferenceImage.self, from: referenceJSON(kind: "world"))
    #expect(image.kind == .world && image.kind?.label == "미술")
    var object = image
    object.kind = .object
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let data = try encoder.encode(object)
    #expect(String(decoding: data, as: UTF8.self).contains("\"kind\":\"object\""))
    #expect(try decoder.decode(ReferenceImage.self, from: data).kind == .object)
  }

  @Test func 옛_메카_소품_참고는_물건으로_읽힌다() throws {
    for old in ["mecha", "prop"] {
      let image = try decoder.decode(ReferenceImage.self, from: referenceJSON(kind: old))
      #expect(image.kind == .object && image.name == "골목" && image.width == 10)
      #expect(ReferenceKind(stored: old) == .object)
    }
    // 「참고」 탭 시절의 그림(종류 없음)은 그대로 nil — 처음 읽을 때 자동으로 나눈다.
    #expect(try decoder.decode(ReferenceImage.self, from: referenceJSON(kind: nil)).kind == nil)
    #expect(ReferenceKind(stored: "character") == .character)
    // 모르는 종류는 지어내지 않는다.
    #expect(ReferenceKind(stored: "rocket") == nil)
    #expect(throws: DecodingError.self) {
      try decoder.decode(ReferenceImage.self, from: referenceJSON(kind: "rocket"))
    }
  }

  @Test func 가져오기_폴더() {
    #expect(ReferenceKind.allCases.map(\.importFolderName) == ["캐릭터", "미술", "물건", "장면"])
    #expect(ReferenceKind.world.legacyImportFolderNames == ["세계관"])
    #expect(!ReferenceKind.world.renamesLegacyImportFolder)
    #expect(ReferenceKind.story.legacyImportFolderNames == ["스토리"])
    #expect(ReferenceKind.story.renamesLegacyImportFolder)
    // 옛 「메카」 · 「소품」 폴더는 이름을 바꾸지 않고 그대로 읽어 물건으로 넣는다.
    #expect(ReferenceKind.object.legacyImportFolderNames == ["메카", "소품"])
    #expect(!ReferenceKind.object.renamesLegacyImportFolder)
  }

  @Test func 가져오기_폴더마다_들어갈_탭() {
    let folders = ReferenceKind.importFolders
    #expect(folders.map(\.name) == ["캐릭터", "미술", "세계관", "물건", "메카", "소품", "장면", "스토리"])
    #expect(
      folders.map(\.kind) == [
        .character, .world, .world, .object, .object, .object, .story, .story,
      ])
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

  @Test func 책을_지워도_예전_스토리_파일은_남는다() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appending(
      path: "books-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? fm.removeItem(at: root) }
    let folder = LibraryFolder(root: root)
    let files = [
      "Books/a/References/r1/reference.json", "Books/a/Story/story.json",
      "Books/a/Story/story-linked.md", "Books/b/References/r2/reference.json",
    ]
    for path in files {
      let url = root.appending(path: path)
      try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data("{}".utf8).write(to: url)
    }
    let story = try Data(contentsOf: root.appending(path: "Books/a/Story/story.json"))
    try folder.deleteBookReferences("a")
    try folder.deleteBookReferences("b")
    func exists(_ path: String) -> Bool {
      fm.fileExists(atPath: LibraryFolder.fsPath(root.appending(path: path)))
    }
    #expect(!exists("Books/a/References"))
    #expect(try Data(contentsOf: root.appending(path: "Books/a/Story/story.json")) == story)
    #expect(exists("Books/a/Story/story-linked.md"))
    // 참고 그림만 있던 책은 폴더째 치운다.
    #expect(!exists("Books/b"))
  }

  @Test func 자동_나누기는_물건으로_보내지_않는다() {
    let labels: [[String: Double]] = [[:], ["outdoor": 0.9], ["vehicle": 0.9, "train": 0.9]]
    for label in labels {
      let kind = sortedKind(people: [], aspect: 1.5, labels: label)
      #expect([ReferenceKind.world, .story].contains(kind))
    }
  }
}

@Suite("가져온 그림 자동으로 나누기")
struct AutoSortTests {
  let aspect = 1.5

  /// 서 있는 사람(관절 15개): 키 `height`(그림 높이에 대한 몫), 가운데 `x`.
  func person(height: Double, x: Double = 0.5) -> [PoseJoint: CGPoint] {
    let top = 0.5 - height / 2
    func p(_ dx: Double, _ y: Double) -> CGPoint {
      CGPoint(x: x + dx / aspect, y: top + y * height)
    }
    return [
      .nose: p(0, 0), .neck: p(0, 0.15), .leftShoulder: p(0.05, 0.18),
      .rightShoulder: p(-0.05, 0.18),
      .leftElbow: p(0.07, 0.35), .rightElbow: p(-0.07, 0.35), .leftWrist: p(0.08, 0.5),
      .rightWrist: p(-0.08, 0.5), .root: p(0, 0.5), .leftHip: p(0.03, 0.5),
      .rightHip: p(-0.03, 0.5),
      .leftKnee: p(0.03, 0.75), .rightKnee: p(-0.03, 0.75), .leftAnkle: p(0.03, 1),
      .rightAnkle: p(-0.03, 1),
    ]
  }

  @Test func 큰_사람이_있으면_캐릭터_작은_사람과_장소면_미술_나머지는_장면() {
    let tall = person(height: 0.6)
    let small = person(height: 0.15, x: 0.2)
    let middle = person(height: 0.3)
    let place = ["outdoor": 0.8, "sky": 0.5]
    #expect(sortedKind(people: [small, tall], aspect: aspect, labels: place) == .character)
    #expect(sortedKind(people: [small], aspect: aspect, labels: place) == .world)
    #expect(sortedKind(people: [], aspect: aspect, labels: ["interior_room": 0.4]) == .world)
    #expect(sortedKind(people: [middle], aspect: aspect, labels: place) == .story)
    #expect(sortedKind(people: [], aspect: aspect, labels: ["art": 0.9, "outdoor": 0.2]) == .story)
    // 관절이 8개보다 적은 큰 사람은 사람으로 치지 않는다.
    let few = tall.filter { [.nose, .neck, .root, .leftKnee, .rightKnee].contains($0.key) }
    #expect(sortedKind(people: [few], aspect: aspect, labels: place) == .world)
  }

  @Test func 큰_사람부터_네_명까지_고른다() {
    let people = (0..<6).map { person(height: 0.1 + Double($0) * 0.1, x: 0.1 + Double($0) * 0.15) }
    let picked = largestFigures(people, aspect: aspect)
    #expect(picked.count == 4)
    #expect(picked.first == people[5] && picked.last == people[2])
  }

  @Test func 코를_못_찾은_뒷모습은_귀로_머리_자리를_잡는다() throws {
    var joints = person(height: 0.6)
    let removed = joints.removeValue(forKey: .nose)
    let nose = try #require(removed)
    let neck = try #require(joints[.neck])
    let ears = FacePoints(
      leftEar: CGPoint(x: nose.x + 0.02, y: nose.y + 0.01),
      rightEar: CGPoint(x: nose.x - 0.02, y: nose.y + 0.01))
    let read = DetectedPerson(joints: joints, face: ears).readJoints(aspect: aspect)
    let head = try #require(read[.nose])
    // 귀 가운데보다 조금 목 쪽(비 −0.07)이고, 가로로는 귀 가운데다.
    let earY = nose.y + 0.01
    #expect(abs(head.x - nose.x) < 1e-9)
    #expect(abs(head.y - (earY + (earY - neck.y) * -0.07)) < 1e-9)
    // 코를 찾았으면 그대로 둔다.
    #expect(
      DetectedPerson(joints: person(height: 0.6), face: ears).readJoints(aspect: aspect)
        == person(height: 0.6))
  }
}
