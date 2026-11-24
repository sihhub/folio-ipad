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
    let story = library.addStory("s1", to: a)
    let storyAgain = library.addStory("s1", to: b)
    #expect(story && !storyAgain)
    #expect(library.book(containingStory: "s1")?.id == a)
    // 캐릭터를 지우거나 이름을 바꿔도 스토리 목록은 그대로다.
    library.removeCharacter("rival")
    #expect(library.book(a)?.storyIDs == ["s1"])
    library.removeStory("s1")
    #expect(library.book(a)?.storyIDs.isEmpty == true)
  }

  @Test func 목록이_빠진_책도_읽는다() throws {
    let json = #"{"version":1,"books":[{"id":"b1","title":"옛 책","cover":"ink"}]}"#
    let library = try JSONDecoder().decode(Library.self, from: Data(json.utf8))
    #expect(library.books.first?.title == "옛 책")
    #expect(library.books.first?.cover == .ink)
    #expect(library.books.first?.characterIDs == [])
    #expect(library.books.first?.worldIDs == [])
    #expect(library.books.first?.storyIDs == [])
  }
}

/// 예전 빌드가 쓴 설정화 문서(비율이 있는 것). 비율 값은 앱이 읽지 않고 그대로 옮기기만 한다.
func characterJSON(_ id: String, proportions: String = #"{"heads":7,"build":"standard"}"#) -> Data {
  let layer = UUID()
  return Data(
    """
    {"id":"\(id)","heads":7,"proportions":\(proportions),"guideVisible":true,"guideOpacity":1,
     "layers":[{"id":"\(layer.uuidString)","name":"레이어 1","isVisible":true,"opacity":1}],
     "activeLayerID":"\(layer.uuidString)"}
    """.utf8)
}

/// 예전 빌드가 쓴 장면·미술 문서(가장 짧은 모양).
func pictureJSON(_ id: String, name: String, extra: String = "") -> Data {
  let layer = UUID()
  return Data(
    """
    {"id":"\(id)","name":"\(name)",\(extra)
     "layers":[{"id":"\(layer.uuidString)","name":"레이어 1","isVisible":true,"opacity":1}],
     "activeLayerID":"\(layer.uuidString)","guideVisible":true,"guideOpacity":1}
    """.utf8)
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
    try write("Characters/주인공/document.json", characterJSON("주인공"))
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
    // 캐릭터에 딸려 있던 장면은 같은 책의 스토리 스케치가 된다.
    #expect(library.books[0].storyIDs == ["s1"])
    let after = snapshot(root)
    // 장면 폴더만 `Stories/`로 옮겨 가고, 레이어 그림은 한 바이트·고친 시각까지 그대로다.
    let movedPrefix = "Characters/leader/scenes/s1/"
    func newPath(_ path: String) -> String {
      path.hasPrefix(movedPrefix) ? "Stories/s1/" + path.dropFirst(movedPrefix.count) : path
    }
    #expect(
      Set(after.keys) == Set(before.keys.map(newPath)).union([Library.fileName]))
    for (path, (data, date)) in before where !path.hasSuffix("scenes/s1/document.json") {
      #expect(after[newPath(path)]?.0 == data, "\(path) 내용이 바뀜")
      #expect(after[newPath(path)]?.1 == date, "\(path)를 다시 씀")
    }
    #expect(
      !FileManager.default.fileExists(
        atPath: LibraryFolder.fsPath(folder.legacyScenesDir("leader"))))
    // 책이 가리키는 id로 옛 문서를 그대로 연다.
    let sheetJSON = try Data(
      contentsOf: folder.characterDir("leader").appending(path: "document.json"))
    let sheet = try LegacyDocument(kind: .sheet, id: "leader", data: sheetJSON)
    #expect(sheet.raw["heads"] == .double(5.5) && sheet.raw["proportions"] == nil)
    #expect(sheet.layers.map(\.name) == ["옛 그림"])
    let storyURL = try #require(folder.storyDir("s1"))
    let scene = try LegacyDocument(
      kind: .scene, id: "s1", data: Data(contentsOf: storyURL.appending(path: "document.json")))
    #expect(scene.name == "옛 장면" && scene.raw["id"] == .string("s1"))
    // 비율이 들어오기 전 설정화라 등신만 옮겨 적는다. 다른 값은 읽은 그대로다.
    #expect(scene.raw["proportions"] == .object(["heads": .double(5.5)]))
    #expect(scene.raw["settings"]?["motion"] == .string("walk"))
    #expect(scene.raw["settings"]?["yaw"] == .int(135))
    #expect(scene.raw["characterID"] == .string("leader"))
  }

  @Test func 두_번째_실행부터는_서재를_읽기만_한다() throws {
    let root = try makeLegacyFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = LibraryFolder(root: root)
    let (first, _) = try folder.loadLibrary(now: now)
    let saved = snapshot(root)

    // 그사이 서재 밖에서 생긴 캐릭터(예: 시연)는 책에 끌어들이지 않는다.
    let extraDir = folder.characterDir("시연")
    try FileManager.default.createDirectory(at: extraDir, withIntermediateDirectories: true)
    try characterJSON("시연").write(to: extraDir.appending(path: "document.json"))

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
    try pictureJSON("w1", name: "항구", extra: #""aspect":"wide","#)
      .write(to: worldDir.appending(path: "document.json"))
    // 이미 옮겨 둔 스토리 스케치도 다시 만든 책에 들어간다.
    let storyDir = try #require(folder.storyDir("t1"))
    try FileManager.default.createDirectory(at: storyDir, withIntermediateDirectories: true)
    try pictureJSON("t1", name: "옮긴 장면", extra: #""settings":{"aspect":"wide"},"#)
      .write(to: storyDir.appending(path: "document.json"))
    try Data("{ 망가진".utf8).write(to: folder.libraryFile)

    let (library, outcome) = try folder.loadLibrary(now: now)

    guard case .recovered(let aside) = outcome else {
      Issue.record("치워 두지 않음: \(outcome)")
      return
    }
    #expect(try Data(contentsOf: aside) == Data("{ 망가진".utf8))
    #expect(library.books.first?.characterIDs == ["leader", "주인공"])
    #expect(library.books.first?.worldIDs == ["w1"])
    #expect(library.books.first?.storyIDs == ["t1", "s1"])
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
    #expect(folder.storyDir("..") == nil)
    #expect(folder.storyDir("../x") == nil)
    #expect(folder.storyDir("s-1") != nil)
    #expect(folder.worldDir("../../etc") == nil)
    #expect(folder.worldDir("w-1") != nil)
  }
}

/// 캐릭터에 딸린 옛 장면을 스토리 스케치로 옮기기(명세 「서재와 책」) — 진짜 파일로, 중간에 꺼지는 경우까지.
@Suite("옛 장면을 스토리 스케치로 옮기기")
struct SceneMoveTests {
  let now = Date(timeIntervalSince1970: 1_800_000_000)
  let past = Date(timeIntervalSince1970: 1_700_000_000)

  /// 옛 장면 하나: 폴더 이름(= 문서 id), 이름, 레이어 그림.
  struct Legacy {
    var character: String
    var folder: String
    var name: String
    var layer = UUID()
    var pixels: Data { Data((0..<512).map { UInt8(($0 + name.utf8.count) % 251) }) }
  }

  /// 책 둘(가: leader, 나: 주인공)과 어느 책에도 없는 캐릭터(고아). 주인공의 s1은 leader의 s1과 id가 겹친다.
  /// leader에는 읽지 못하는 장면(bad)도 있다.
  let scenes = [
    Legacy(character: "leader", folder: "s1", name: "장면 1"),
    Legacy(character: "leader", folder: "s2", name: "장면 2"),
    Legacy(character: "고아", folder: "o1", name: "고아 장면"),
    Legacy(character: "주인공", folder: "h1", name: "결투"),
    Legacy(character: "주인공", folder: "s1", name: "옥상"),
  ]

  let leaderProportionsJSON = #"{"heads":5,"build":"muscular","exaggeration":0.3,"crotch":2.35}"#
  var leaderProportions: JSONValue {
    .object([
      "heads": .int(5), "build": .string("muscular"), "exaggeration": .double(0.3),
      "crotch": .double(2.35),
    ])
  }
  let defaultProportions = JSONValue.object(["heads": .int(7), "build": .string("standard")])

  private func write(_ root: URL, _ path: String, _ data: Data, date: Date? = nil) throws {
    let url = root.appending(path: path)
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url)
    if let date {
      try FileManager.default.setAttributes(
        [.modificationDate: date], ofItemAtPath: LibraryFolder.fsPath(url))
    }
  }

  private func makeFolder() throws -> (URL, bookA: String, bookB: String) {
    let root = FileManager.default.temporaryDirectory.appending(
      path: "folio-scenes-\(UUID().uuidString)", directoryHint: .isDirectory)
    try write(
      root, "Characters/leader/document.json",
      characterJSON("leader", proportions: leaderProportionsJSON))
    for id in ["주인공", "고아"] {
      try write(root, "Characters/\(id)/document.json", characterJSON(id))
    }
    for scene in scenes {
      let base = "Characters/\(scene.character)/scenes/\(scene.folder)"
      try write(
        root, "\(base)/document.json",
        Data(
          """
          {"id":"\(scene.folder)","name":"\(scene.name)","characterID":"\(scene.character)",
           "settings":{"aspect":"wide","motion":"run","shot":"full","angle":"eye","dutch":0,
                       "yaw":30,"composition":"thirds","showsFloor":true},
           "mode":"drawing",
           "layers":[{"id":"\(scene.layer.uuidString)","name":"레이어 1","isVisible":true,"opacity":1}],
           "activeLayerID":"\(scene.layer.uuidString)","guideVisible":true,"guideOpacity":1}
          """.utf8), date: past)
      try write(root, "\(base)/layers/\(scene.layer.uuidString).png", scene.pixels, date: past)
    }
    try write(root, "Characters/leader/scenes/bad/document.json", Data("{ 망가진".utf8))
    var library = Library()
    let a = library.addBook(title: "가", cover: .rust, now: now)!.id
    let b = library.addBook(title: "나", cover: .navy, now: now)!.id
    library.addCharacter("leader", to: a)
    library.addCharacter("주인공", to: b)
    try LibraryFolder(root: root).saveLibrary(library)
    return (root, a, b)
  }

  /// 다 옮긴 뒤의 모습: 책마다 스토리 이름, 스토리마다 (이름, 비율, 레이어 그림), 옛 자리에 남은 것.
  struct Outcome: Equatable {
    var books: [String: [String]]
    var stories: [String: JSONValue]
    var unlisted: [String]
    var leftovers: [String]
  }

  private func outcome(_ root: URL) throws -> Outcome {
    let folder = LibraryFolder(root: root)
    let library = try JSONDecoder.iso8601.decode(
      Library.self, from: Data(contentsOf: folder.libraryFile))
    var nameOf: [String: String] = [:]
    var stories: [String: JSONValue] = [:]
    for id in folder.storyIDs() {
      let dir = try #require(folder.storyDir(id))
      let story = try LegacyDocument(
        kind: .scene, id: id, data: Data(contentsOf: dir.appending(path: "document.json")))
      #expect(story.raw["id"] == .string(id), "폴더 이름과 문서 id가 다름")
      nameOf[id] = story.name
      stories[story.name] = story.raw["proportions"] ?? .null
      // 레이어 그림은 옮기기만 했다 — 내용과 고친 시각이 그대로다.
      let original = try #require(scenes.first { $0.name == story.name })
      let png = dir.appending(path: "layers/\(original.layer.uuidString).png")
      #expect(try Data(contentsOf: png) == original.pixels)
      let date =
        try FileManager.default.attributesOfItem(atPath: LibraryFolder.fsPath(png))[
          .modificationDate] as? Date
      #expect(date == past)
      let docDate =
        try FileManager.default.attributesOfItem(
          atPath: LibraryFolder.fsPath(dir.appending(path: "document.json")))[.modificationDate]
        as? Date
      #expect(docDate == past, "갤러리 순서가 바뀜")
    }
    let listed = library.books.flatMap(\.storyIDs)
    #expect(Set(listed).count == listed.count, "같은 스토리가 목록에 두 번")
    var books: [String: [String]] = [:]
    for book in library.books { books[book.title] = book.storyIDs.map { nameOf[$0] ?? "없음:\($0)" } }
    let leftovers = ["leader", "주인공", "고아"].flatMap { character in
      ((try? FileManager.default.contentsOfDirectory(
        atPath: LibraryFolder.fsPath(folder.legacyScenesDir(character)))) ?? []).map {
          "\(character)/\($0)"
        }
    }
    return Outcome(
      books: books, stories: stories,
      unlisted: folder.storyIDs().filter { !listed.contains($0) }.compactMap { nameOf[$0] }
        .sorted(),
      leftovers: leftovers.sorted())
  }

  private var expected: Outcome {
    Outcome(
      books: ["가": ["장면 1", "장면 2"], "나": ["결투", "옥상"]],
      stories: [
        "장면 1": leaderProportions, "장면 2": leaderProportions, "결투": defaultProportions,
        "옥상": defaultProportions, "고아 장면": defaultProportions,
      ],
      unlisted: ["고아 장면"], leftovers: ["leader/bad"])
  }

  @Test func 장면을_그_캐릭터의_책으로_옮기고_그때의_비율을_복사한다() throws {
    let (root, _, _) = try makeFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = LibraryFolder(root: root)

    let (library, outcome) = try folder.loadLibrary(now: now)

    #expect(outcome == .loaded)
    #expect(try self.outcome(root) == expected)
    // 겹친 id는 새로 받았다 — 먼저 옮긴 leader의 s1을 덮지 않는다.
    #expect(library.books[0].storyIDs == ["s1", "s2"])
    #expect(library.books[1].storyIDs.count == 2 && library.books[1].storyIDs[0] == "h1")
    #expect(library.books[1].storyIDs[1] != "s1")
    // 다 옮긴 캐릭터의 옛 장면 폴더는 치우고, 읽지 못한 장면이 남은 폴더는 그대로 둔다.
    let fm = FileManager.default
    #expect(!fm.fileExists(atPath: LibraryFolder.fsPath(folder.legacyScenesDir("주인공"))))
    #expect(fm.fileExists(atPath: LibraryFolder.fsPath(folder.legacyScenesDir("leader"))))
    // 캐릭터 문서는 건드리지 않는다.
    let leader = try LegacyDocument(
      kind: .sheet, id: "leader",
      data: Data(contentsOf: folder.characterDir("leader").appending(path: "document.json")))
    #expect(leader.raw["proportions"] == leaderProportions)
  }

  @Test func 다시_실행해도_같은_장면을_두_번_옮기지_않는다() throws {
    let (root, _, _) = try makeFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = LibraryFolder(root: root)
    let (first, _) = try folder.loadLibrary(now: now)
    let saved =
      try FileManager.default.attributesOfItem(
        atPath: LibraryFolder.fsPath(folder.libraryFile))[.modificationDate] as? Date
    let stories = folder.storyIDs()

    var again = first
    let moved = folder.moveCharacterScenes(&again)
    let (second, _) = try folder.loadLibrary(now: now)

    #expect(moved == 0)
    #expect(again == first && second == first)
    #expect(folder.storyIDs() == stories)
    let resaved =
      try FileManager.default.attributesOfItem(
        atPath: LibraryFolder.fsPath(folder.libraryFile))[.modificationDate] as? Date
    #expect(resaved == saved, "서재를 다시 씀")
  }

  @Test func 옮긴_뒤에는_캐릭터를_고쳐도_스토리_비율은_그대로다() throws {
    let (root, _, _) = try makeFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = LibraryFolder(root: root)
    _ = try folder.loadLibrary(now: now)
    try characterJSON("leader", proportions: #"{"heads":9,"build":"slim"}"#).write(
      to: folder.characterDir("leader").appending(path: "document.json"))

    _ = try folder.loadLibrary(now: now)

    #expect(try outcome(root).stories["장면 1"] == leaderProportions)
  }

  /// 장면마다, 단계마다 그 바로 뒤에 앱이 꺼졌다 다시 켜져도 꺼지지 않았을 때와 같은 곳에 닿는다.
  @Test(arguments: [LibraryFolder.SceneMoveStep.prepared, .listed, .moved])
  func 한_단계_뒤에_꺼졌다_켜져도_망가지지_않는다(step: LibraryFolder.SceneMoveStep) throws {
    for index in scenes.indices {
      let (root, _, _) = try makeFolder()
      defer { try? FileManager.default.removeItem(at: root) }
      let folder = LibraryFolder(root: root)
      var seen = 0
      _ = try folder.loadLibrary(now: now) { s, _ in
        guard s == step else { return true }
        defer { seen += 1 }
        return seen != index
      }
      _ = try folder.loadLibrary(now: now)
      #expect(try outcome(root) == expected, "\(index)번째 장면의 \(step) 뒤")
    }
  }

  /// 실행할 때마다 딱 한 단계만 하고 꺼져도 끝내 다 옮긴다.
  @Test func 단계마다_꺼져도_끝내_다_옮긴다() throws {
    let (root, _, _) = try makeFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = LibraryFolder(root: root)
    var launches = 0
    var stopped = true
    // 책에 든 장면 넷 × 세 단계 + 책이 없는 장면 하나 × 두 단계(목록에 넣지 않는다) = 열네 번 꺼지고,
    // 열다섯 번째 실행에서는 할 것이 없다.
    while stopped, launches < 40 {
      launches += 1
      stopped = false
      _ = try folder.loadLibrary(now: now) { _, _ in
        stopped = true
        return false
      }
    }
    #expect(launches == 15)
    #expect(try outcome(root) == expected)
  }
}

extension JSONDecoder {
  fileprivate static var iso8601: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }
}
