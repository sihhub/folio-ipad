import Foundation

/// 앱 안 저장 폴더의 배치(앱 내부용, 약속 아님). 문서를 쓰는 쪽(앱)과 서재를 옮기는 쪽(여기)이 같은 경로를 보게 한 곳에 둔다.
///
///     <root>/library.json
///     <root>/Characters/<캐릭터 id>/document.json · layers/ · thumbnail.png
///     <root>/Worlds/<세계관 id>/document.json · layers/ · thumbnail.png
///     <root>/Stories/<장면 id>/document.json · layers/ · thumbnail.png
///     <root>/Designs/<물건 설정 id>/document.json · layers/ · thumbnail.png
///     <root>/Studies/<그림 문서 id>/document.json · layers/ · thumbnail.png
///                                 (트레이싱·모작 시절 문서는 original.<확장자>도)
///
/// 책이 생기기 전의 배치(`Characters/…`)를 그대로 두고 `library.json`만 더한다 — 옛 그림 파일을 옮기거나 다시 쓰지 않으려고.
/// 옛 빌드는 장면(장면 스케치)을 `Characters/<캐릭터 id>/scenes/<장면 id>/`에 두었다. 서재를 읽을 때 폴더째
/// `Stories/`로 옮긴다(`moveCharacterScenes`). 앱 안 폴더라 교환 폴더(약속)와는 상관없다.
public struct LibraryFolder: Sendable {
  public let root: URL

  public init(root: URL) {
    self.root = root
  }

  public var libraryFile: URL { root.appending(path: Library.fileName) }
  public var charactersDir: URL { root.appending(path: "Characters", directoryHint: .isDirectory) }
  public var worldsDir: URL { root.appending(path: "Worlds", directoryHint: .isDirectory) }
  public var storiesDir: URL { root.appending(path: "Stories", directoryHint: .isDirectory) }
  public var designsDir: URL { root.appending(path: "Designs", directoryHint: .isDirectory) }
  public var studiesDir: URL { root.appending(path: "Studies", directoryHint: .isDirectory) }

  public func characterDir(_ id: String) -> URL {
    charactersDir.appending(path: id, directoryHint: .isDirectory)
  }

  /// 옛 빌드가 캐릭터 밑에 장면을 두던 곳. 옮기기만 읽는다.
  func legacyScenesDir(_ characterID: String) -> URL {
    characterDir(characterID).appending(path: "scenes", directoryHint: .isDirectory)
  }

  /// 사용자 입력에서 온 이름일 수 있어, 폴더 밖으로 나가는 경로가 되지 않게 먼저 확인한다.
  public func storyDir(_ id: String) -> URL? {
    guard SketchName.isValidID(id) else { return nil }
    return storiesDir.appending(path: id, directoryHint: .isDirectory)
  }

  public func worldDir(_ id: String) -> URL? {
    guard SketchName.isValidID(id) else { return nil }
    return worldsDir.appending(path: id, directoryHint: .isDirectory)
  }

  public func designDir(_ id: String) -> URL? {
    guard SketchName.isValidID(id) else { return nil }
    return designsDir.appending(path: id, directoryHint: .isDirectory)
  }

  public func studyDir(_ id: String) -> URL? {
    guard SketchName.isValidID(id) else { return nil }
    return studiesDir.appending(path: id, directoryHint: .isDirectory)
  }

  /// `URL.path()`는 기본으로 퍼센트 인코딩해서, 그대로 넘기면 FileManager가 한글 이름 폴더를 찾지 못한다.
  public static func fsPath(_ url: URL) -> String { url.path(percentEncoded: false) }

  /// 문서가 있는 캐릭터 id, 이름 순.
  public func characterIDs() -> [String] {
    documentFolders(in: charactersDir).filter(SketchName.isValidCharacterID)
  }

  /// 문서가 있는 세계관 스케치 id, 이름 순.
  public func worldIDs() -> [String] {
    documentFolders(in: worldsDir).filter(SketchName.isValidID)
  }

  /// 문서가 있는 장면 스케치 id, 이름 순.
  public func storyIDs() -> [String] {
    documentFolders(in: storiesDir).filter(SketchName.isValidID)
  }

  /// 문서가 있는 물건 설정 id, 이름 순.
  public func designIDs() -> [String] {
    documentFolders(in: designsDir).filter(SketchName.isValidID)
  }

  /// 문서가 있는 그림 문서 id, 이름 순.
  public func studyIDs() -> [String] {
    documentFolders(in: studiesDir).filter(SketchName.isValidID)
  }

  private func documentFolders(in dir: URL) -> [String] {
    let fm = FileManager.default
    let items = (try? fm.contentsOfDirectory(atPath: Self.fsPath(dir))) ?? []
    return items.filter {
      fm.fileExists(atPath: Self.fsPath(dir.appending(path: "\($0)/document.json")))
    }
    .sorted()
  }

  public enum LoadOutcome: Equatable, Sendable {
    case loaded
    /// 처음 실행: 이미 있던 캐릭터·세계관을 「첫 번째 책」에 담았다.
    case migrated
    /// 읽지 못한 서재를 `movedAside`로 치워 두고, 있는 것을 모두 「첫 번째 책」에 담았다.
    case recovered(movedAside: URL)
  }

  /// 서재를 읽는다. 없으면 이미 있는 캐릭터·세계관·장면를 「첫 번째 책」에 담아 만들고 저장한다.
  /// 그다음 캐릭터에 딸린 옛 장면이 남아 있으면 장면 스케치로 옮긴다(`moveCharacterScenes`).
  /// 그 밖의 문서 폴더는 읽기만 한다 — 책은 id로 가리키기만 하므로 그림·레이어 파일을 건드릴 까닭이 없다.
  public func loadLibrary(now: Date = Date()) throws -> (Library, LoadOutcome) {
    try loadLibrary(now: now) { _, _ in true }
  }

  /// `continueAfter`는 시험용 — `moveCharacterScenes`를 보라.
  func loadLibrary(now: Date, continueAfter: (SceneMoveStep, String) -> Bool) throws -> (
    Library, LoadOutcome
  ) {
    var (library, outcome) = try readLibrary(now: now)
    moveCharacterScenes(&library, continueAfter: continueAfter)
    return (library, outcome)
  }

  private func readLibrary(now: Date) throws -> (Library, LoadOutcome) {
    let fm = FileManager.default
    let file = libraryFile
    if fm.fileExists(atPath: Self.fsPath(file)) {
      if let data = try? Data(contentsOf: file),
        let library = try? JSONDecoder.library.decode(Library.self, from: data)
      {
        return (library, .loaded)
      }
      // 고쳐 읽거나 덮어쓰면 책 구성을 잃으니, 치워 두고 그림은 모두 보이게 한다.
      let aside = root.appending(
        path: "library-unreadable-\(Int(now.timeIntervalSince1970)).json")
      try fm.moveItem(at: file, to: aside)
      let library = Library.firstLaunch(
        characterIDs: characterIDs(), worldIDs: worldIDs(), storyIDs: storyIDs(),
        designIDs: designIDs(), studyIDs: studyIDs(), now: now)
      try saveLibrary(library)
      return (library, .recovered(movedAside: aside))
    }
    let library = Library.firstLaunch(
      characterIDs: characterIDs(), worldIDs: worldIDs(), storyIDs: storyIDs(),
      designIDs: designIDs(), studyIDs: studyIDs(), now: now)
    try saveLibrary(library)
    return (library, .migrated)
  }

  /// 옛 장면 하나를 옮기는 단계. 각 단계 뒤에 앱이 꺼져도 다음 실행이 이어서 옮긴다:
  /// - `prepared`: 장면 문서에 그 캐릭터의 비율(과 겹치면 새 id)을 써 넣었다. 다음 실행은 써 넣은 값을 그대로 쓴다.
  /// - `listed`: 그 캐릭터가 든 책의 장면 목록에 넣고 서재를 저장했다 — 옮긴 것의 기록. 다시 넣지 않는다.
  /// - `moved`: 폴더째 `Stories/<id>/`로 옮겼다(이름만 바뀌어 레이어 PNG는 다시 쓰지 않는다). 옛 자리에 남지 않으므로
  ///   같은 장면을 두 번 옮기지 않는다.
  enum SceneMoveStep: Sendable { case prepared, listed, moved }

  /// 캐릭터에 딸린 옛 장면(`Characters/<캐릭터 id>/scenes/<장면 id>/`)을 한 장면씩 장면 스케치로 옮긴다.
  /// `library`는 늘 디스크에 저장된 서재와 같게 남는다. 옮긴 장면 수를 돌려준다.
  /// 읽지 못한 장면 문서는 그 자리에 그대로 둔다(옛 빌드에서도 보이지 않던 것). 옮기다 실패한 장면은 건너뛰고 다음 실행에 다시 한다.
  /// `continueAfter`는 시험용 — 무언가를 써 넣은 단계 뒤마다 부르고, false를 돌려주면 그 바로 뒤에 앱이 꺼진 것처럼 멈춘다.
  @discardableResult
  func moveCharacterScenes(
    _ library: inout Library, continueAfter: (SceneMoveStep, String) -> Bool = { _, _ in true }
  ) -> Int {
    let fm = FileManager.default
    let characters = ((try? fm.contentsOfDirectory(atPath: Self.fsPath(charactersDir))) ?? [])
      .filter(SketchName.isValidCharacterID).sorted()
    var moved = 0
    for characterID in characters {
      let scenesDir = legacyScenesDir(characterID)
      guard let names = try? fm.contentsOfDirectory(atPath: Self.fsPath(scenesDir)) else {
        continue
      }
      let proportions = characterProportions(characterID)
      for name in names.sorted() where SketchName.isValidID(name) {
        let source = scenesDir.appending(path: name, directoryHint: .isDirectory)
        let result = try? moveScene(
          at: source, folderName: name, characterID: characterID, proportions: proportions,
          library: &library, continueAfter: continueAfter)
        switch result {
        case .moved: moved += 1
        case .stopped: return moved
        case .unreadable, nil: continue
        }
      }
      // 다 옮겼으면 빈 폴더도 치운다. 읽지 못해 남긴 장면이 있으면 그대로 둔다.
      if ((try? fm.contentsOfDirectory(atPath: Self.fsPath(scenesDir))) ?? ["?"]).isEmpty {
        try? fm.removeItem(at: scenesDir)
      }
    }
    return moved
  }

  private enum SceneMoveResult { case moved, unreadable, stopped }

  private func moveScene(
    at source: URL, folderName: String, characterID: String, proportions: JSONValue,
    library: inout Library, continueAfter: (SceneMoveStep, String) -> Bool
  ) throws -> SceneMoveResult {
    let fm = FileManager.default
    let file = source.appending(path: "document.json")
    // 레이어를 읽을 수 있는 장면만 옮긴다. 그 밖의 값은 읽은 그대로 둔다.
    guard let data = try? Data(contentsOf: file),
      (try? LegacyDocument(kind: .scene, id: folderName, data: data)) != nil,
      var scene = try? JSONDecoder().decode([String: JSONValue].self, from: data)
    else { return .unreadable }
    // 1. 비율과 id를 문서에 써 넣는다. 이미 써 넣은 문서(앞 실행이 여기까지 했다)는 그 값을 쓴다 — 그래야 id가 한 번만 정해진다.
    let prepared = scene["proportions"] != nil
    var written: String?
    if case .string(let saved) = scene["id"] { written = saved }
    var id =
      prepared ? written.flatMap { SketchName.isValidID($0) ? $0 : nil } ?? folderName : folderName
    if let target = storyDir(id), fm.fileExists(atPath: Self.fsPath(target)) {
      // 다른 캐릭터의 장면과 id가 겹친다(옛 시연 장면처럼 정해진 id). 옮긴 쪽을 덮지 않게 새 id를 준다.
      id = SketchName.makeID()
    }
    if !prepared { scene["proportions"] = proportions }
    if !prepared || written != id {
      scene["id"] = .string(id)
      let modified = (try? fm.attributesOfItem(atPath: Self.fsPath(file)))?[.modificationDate]
      try JSONEncoder().encode(scene).write(to: file, options: .atomic)
      // 갤러리는 문서를 고친 시각으로 줄을 세운다 — 옮기느라 모든 장면이 방금 고친 것처럼 보이지 않게 되돌린다.
      if let modified {
        try? fm.setAttributes([.modificationDate: modified], ofItemAtPath: Self.fsPath(file))
      }
      guard continueAfter(.prepared, id) else { return .stopped }
    }
    // 2. 책에 넣는다. 캐릭터가 어느 책에도 없으면(옛 빌드에서도 보이지 않던 것) 목록에는 넣지 않고 폴더만 옮긴다 —
    //    서재를 읽지 못해 다시 만들 때 `Stories/`의 것은 모두 「첫 번째 책」에 들어간다.
    if library.book(containingStory: id) == nil,
      let book = library.book(containingCharacter: characterID)
    {
      var next = library
      next.addStory(id, to: book.id)
      try saveLibrary(next)
      library = next
      guard continueAfter(.listed, id) else { return .stopped }
    }
    // 3. 폴더째 옮긴다.
    guard let target = storyDir(id) else { return .unreadable }
    try fm.createDirectory(at: storiesDir, withIntermediateDirectories: true)
    try fm.moveItem(at: source, to: target)
    return continueAfter(.moved, id) ? .moved : .stopped
  }

  /// 그 캐릭터의 비율 값 그대로(장면에 복사해 둔다). 비율이 들어오기 전 설정화는 등신만 있어 등신만 옮겨 적고, 캐릭터 문서를
  /// 읽지 못하면 7등신으로 적는다 — 옛 빌드도 그때 마네킹을 7등신 기본값으로 세웠다.
  private func characterProportions(_ id: String) -> JSONValue {
    let file = characterDir(id).appending(path: "document.json")
    guard let data = try? Data(contentsOf: file),
      let document = try? JSONDecoder().decode([String: JSONValue].self, from: data)
    else { return .object(["heads": .int(7)]) }
    return document["proportions"] ?? .object(["heads": document["heads"] ?? .int(7)])
  }

  public func saveLibrary(_ library: Library) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try JSONEncoder.library.encode(library).write(to: libraryFile, options: .atomic)
  }
}

extension JSONEncoder {
  fileprivate static var library: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return encoder
  }
}

extension JSONDecoder {
  fileprivate static var library: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }
}
