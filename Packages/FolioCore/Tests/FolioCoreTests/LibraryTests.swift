import Foundation
import Testing

@testable import FolioCore

@Suite("서재와 책")
struct LibraryTests {
  let now = Date(timeIntervalSince1970: 1_800_000_000)

  @Test func 처음_실행이면_있는_캐릭터를_첫_번째_책_하나에_담는다() {
    let library = Library.firstLaunch(characterIDs: ["leader", "주인공"], now: now)
    #expect(library.books.count == 1)
    let first = library.books[0]
    #expect(first.title == "첫 번째 책")
    #expect(first.characterIDs == ["leader", "주인공"])
    #expect(first.worldIDs.isEmpty)
    #expect(first.createdAt == now)
    #expect(Library.firstLaunch(characterIDs: [], now: now).books.isEmpty)
  }

  @Test func 책은_제목이_있어야_만들고_이름을_바꾸고_지운다() {
    var library = Library()
    let untitled = library.addBook(title: "   ", cover: .navy, now: now)
    #expect(untitled == nil)
    let book = library.addBook(title: "  바다 도시 ", cover: .navy, now: now)
    #expect(book?.title == "바다 도시")
    #expect(book?.cover == .navy)
    let id = book!.id
    let emptyRename = library.renameBook(id, to: "")
    let renamed = library.renameBook(id, to: "하늘 도시")
    let recolored = library.setCover(id, to: .cream)
    #expect(!emptyRename && renamed && recolored)
    #expect(library.book(id)?.title == "하늘 도시")
    #expect(library.book(id)?.cover == .cream)
    let removed = library.removeBook(id)
    #expect(removed?.id == id)
    #expect(library.books.isEmpty)
  }

  @Test func 캐릭터_id는_앱_전체에서_한_책에만_들어간다() {
    var library = Library()
    let a = library.addBook(title: "가", cover: .rust, now: now)!.id
    let b = library.addBook(title: "나", cover: .olive, now: now)!.id
    let added = library.addCharacter("leader", to: a)
    let intoOther = library.addCharacter("leader", to: b)
    let again = library.addCharacter("leader", to: a)
    #expect(added && !intoOther && !again)
    #expect(library.book(containingCharacter: "leader")?.id == a)
    library.addCharacter("rival", to: a)
    library.renameCharacter("leader", to: "hero")
    #expect(library.book(a)?.characterIDs == ["hero", "rival"])
    library.removeCharacter("hero")
    #expect(library.book(a)?.characterIDs == ["rival"])
    let world = library.addWorld("w1", to: b)
    let worldAgain = library.addWorld("w1", to: a)
    #expect(world && !worldAgain)
    library.removeWorld("w1")
    #expect(library.book(b)?.worldIDs.isEmpty == true)
  }

  @Test func 목록이_빠진_책도_읽는다() throws {
    let json = #"{"version":1,"books":[{"id":"b1","title":"옛 책","cover":"ink"}]}"#
    let library = try JSONDecoder().decode(Library.self, from: Data(json.utf8))
    #expect(library.books.first?.title == "옛 책")
    #expect(library.books.first?.cover == .ink)
    #expect(library.books.first?.characterIDs == [])
    #expect(library.books.first?.worldIDs == [])
  }
}

/// 처음 실행할 때 책이 생기기 전의 저장 폴더를 그대로 두고 「첫 번째 책」만 더하는지 — 진짜 파일로 확인한다.
@Suite("옛 데이터 옮기기")
struct LibraryMigrationTests {
  let now = Date(timeIntervalSince1970: 1_800_000_000)

  /// 책이 생기기 전 빌드가 남긴 모양: 비율이 들어오기 전 설정화, 카메라 값이 없는 장면, 한글 이름 캐릭터, 문서 없는 폴더.
  private func makeLegacyFolder() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appending(
      path: "folio-migration-\(UUID().uuidString)", directoryHint: .isDirectory)
    let layer = UUID()
    let sceneLayer = UUID()
    func write(_ path: String, _ data: Data) throws {
      let url = root.appending(path: path)
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: url)
    }
    try write(
      "Characters/leader/document.json",
      Data(
        """
        {"id":"leader","heads":5.5,"guideVisible":true,"guideOpacity":1,
         "layers":[{"id":"\(layer.uuidString)","name":"옛 그림","isVisible":true,"opacity":0.8}],
         "activeLayerID":"\(layer.uuidString)"}
        """.utf8))
    try write(
      "Characters/leader/layers/\(layer.uuidString).png", Data((0..<4096).map { UInt8($0 % 251) }))
    try write(
      "Characters/leader/scenes/s1/document.json",
      Data(
        """
        {"id":"s1","name":"옛 장면","characterID":"leader",
         "settings":{"aspect":"wide","motion":"walk","shot":"knee","angle":"low","dutch":-12,
                     "yaw":135,"composition":"thirds","showsFloor":true},
         "layers":[{"id":"\(sceneLayer.uuidString)","name":"레이어 1","isVisible":true,"opacity":1}],
         "activeLayerID":"\(sceneLayer.uuidString)","guideVisible":true,"guideOpacity":1}
        """.utf8))
    try write(
      "Characters/leader/scenes/s1/layers/\(sceneLayer.uuidString).png",
      Data((0..<2048).map { UInt8($0 % 13) }))
    let hero = CharacterDocument.new(id: "주인공")
    try write("Characters/주인공/document.json", try JSONEncoder().encode(hero))
    try FileManager.default.createDirectory(
      at: root.appending(path: "Characters/빈폴더"), withIntermediateDirectories: true)
    try write("brushes.json", Data("[]".utf8))
    return root
  }

  /// 상대 경로 → (내용, 고친 시각). 옮기거나 다시 쓰면 둘 중 하나가 달라진다.
  private func snapshot(_ root: URL) -> [String: (Data, Date)] {
    var files: [String: (Data, Date)] = [:]
    let base = LibraryFolder.fsPath(root)
    let walker = FileManager.default.enumerator(atPath: base)
    while let path = walker?.nextObject() as? String {
      let full = (base as NSString).appendingPathComponent(path)
      var isDir: ObjCBool = false
      guard FileManager.default.fileExists(atPath: full, isDirectory: &isDir), !isDir.boolValue,
        let data = FileManager.default.contents(atPath: full),
        let date = try? FileManager.default.attributesOfItem(atPath: full)[.modificationDate]
          as? Date
      else { continue }
      files[path] = (data, date)
    }
    return files
  }

  @Test func 처음_실행하면_있던_캐릭터가_첫_번째_책에_들어가고_그림_파일은_그대로다() throws {
    let root = try makeLegacyFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let before = snapshot(root)
    let folder = LibraryFolder(root: root)

    let (library, outcome) = try folder.loadLibrary(now: now)

    #expect(outcome == .migrated)
    #expect(library.books.map(\.title) == ["첫 번째 책"])
    #expect(library.books[0].characterIDs == ["leader", "주인공"])
    let after = snapshot(root)
    // 새로 생긴 파일은 서재 하나뿐이고, 있던 파일은 한 바이트·고친 시각까지 그대로다.
    #expect(Set(after.keys).subtracting(before.keys) == [Library.fileName])
    #expect(Set(before.keys).isSubset(of: Set(after.keys)))
    for (path, (data, date)) in before {
      #expect(after[path]?.0 == data, "\(path) 내용이 바뀜")
      #expect(after[path]?.1 == date, "\(path)를 다시 씀")
    }
    // 책이 가리키는 id로 옛 문서를 그대로 연다.
    let sheetJSON = try Data(
      contentsOf: folder.characterDir("leader").appending(path: "document.json"))
    let sheet = try JSONDecoder().decode(CharacterDocument.self, from: sheetJSON)
    #expect(sheet.proportions == .defaults(heads: 5.5))
    #expect(sheet.layers.map(\.name) == ["옛 그림"])
    let sceneURL = try #require(folder.sceneDir(characterID: "leader", id: "s1"))
    let scene = try JSONDecoder().decode(
      SceneDocument.self, from: Data(contentsOf: sceneURL.appending(path: "document.json")))
    #expect(scene.name == "옛 장면" && scene.characterID == "leader")
  }

  @Test func 두_번째_실행부터는_서재를_읽기만_한다() throws {
    let root = try makeLegacyFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = LibraryFolder(root: root)
    let (first, _) = try folder.loadLibrary(now: now)
    let saved = snapshot(root)

    // 그사이 서재 밖에서 생긴 캐릭터(예: 시연)는 책에 끌어들이지 않는다.
    let extra = CharacterDocument.new(id: "시연")
    let extraDir = folder.characterDir("시연")
    try FileManager.default.createDirectory(at: extraDir, withIntermediateDirectories: true)
    try JSONEncoder().encode(extra).write(to: extraDir.appending(path: "document.json"))

    let (second, outcome) = try folder.loadLibrary(now: now.addingTimeInterval(60))
    #expect(outcome == .loaded)
    #expect(second == first)
    #expect(snapshot(root)[Library.fileName]?.1 == saved[Library.fileName]?.1)
  }

  @Test func 읽지_못한_서재는_치워_두고_모든_그림이_보이게_다시_만든다() throws {
    let root = try makeLegacyFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = LibraryFolder(root: root)
    let worldDir = try #require(folder.worldDir("w1"))
    try FileManager.default.createDirectory(at: worldDir, withIntermediateDirectories: true)
    try JSONEncoder().encode(WorldDocument.new(name: "항구", aspect: .wide))
      .write(to: worldDir.appending(path: "document.json"))
    try Data("{ 망가진".utf8).write(to: folder.libraryFile)

    let (library, outcome) = try folder.loadLibrary(now: now)

    guard case .recovered(let aside) = outcome else {
      Issue.record("치워 두지 않음: \(outcome)")
      return
    }
    #expect(try Data(contentsOf: aside) == Data("{ 망가진".utf8))
    #expect(library.books.first?.characterIDs == ["leader", "주인공"])
    #expect(library.books.first?.worldIDs == ["w1"])
  }

  @Test func 저장한_서재를_그대로_다시_읽는다() throws {
    let root = FileManager.default.temporaryDirectory.appending(
      path: "folio-library-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = LibraryFolder(root: root)
    var library = Library()
    let id = library.addBook(title: "바다", cover: .olive, now: now)!.id
    library.addCharacter("leader", to: id)
    library.addWorld("w1", to: id)
    try folder.saveLibrary(library)
    let (read, outcome) = try folder.loadLibrary()
    #expect(outcome == .loaded)
    #expect(read == library)
  }

  @Test func 경로를_벗어나는_이름은_폴더로_쓰지_않는다() {
    let folder = LibraryFolder(root: URL(filePath: "/tmp/folio"))
    #expect(folder.sceneDir(characterID: "../x", id: "s1") == nil)
    #expect(folder.sceneDir(characterID: "leader", id: "..") == nil)
    #expect(folder.worldDir("../../etc") == nil)
    #expect(folder.worldDir("w-1") != nil)
  }
}
