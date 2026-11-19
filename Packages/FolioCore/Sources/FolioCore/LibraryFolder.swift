import Foundation

/// 앱 안 저장 폴더의 배치(앱 내부용, 약속 아님). 문서를 쓰는 쪽(앱)과 서재를 옮기는 쪽(여기)이 같은 경로를 보게 한 곳에 둔다.
///
///     <root>/library.json
///     <root>/Characters/<캐릭터 id>/document.json · layers/ · thumbnail.png · scenes/<장면 id>/…
///     <root>/Worlds/<세계관 id>/document.json · layers/ · thumbnail.png
///
/// 책이 생기기 전의 배치(`Characters/…`)를 그대로 두고 `library.json`만 더한다 — 옛 그림 파일을 옮기거나 다시 쓰지 않으려고.
public struct LibraryFolder: Sendable {
  public let root: URL

  public init(root: URL) {
    self.root = root
  }

  public var libraryFile: URL { root.appending(path: Library.fileName) }
  public var charactersDir: URL { root.appending(path: "Characters", directoryHint: .isDirectory) }
  public var worldsDir: URL { root.appending(path: "Worlds", directoryHint: .isDirectory) }

  public func characterDir(_ id: String) -> URL {
    charactersDir.appending(path: id, directoryHint: .isDirectory)
  }

  public func scenesDir(_ characterID: String) -> URL {
    characterDir(characterID).appending(path: "scenes", directoryHint: .isDirectory)
  }

  /// 둘 다 사용자 입력에서 온 이름이라, 캐릭터 폴더 밖으로 나가는 경로가 되지 않게 먼저 확인한다.
  public func sceneDir(characterID: String, id: String) -> URL? {
    guard CharacterDocument.isValidID(characterID), SceneDocument.isValidID(id) else { return nil }
    return scenesDir(characterID).appending(path: id, directoryHint: .isDirectory)
  }

  public func worldDir(_ id: String) -> URL? {
    guard WorldDocument.isValidID(id) else { return nil }
    return worldsDir.appending(path: id, directoryHint: .isDirectory)
  }

  /// `URL.path()`는 기본으로 퍼센트 인코딩해서, 그대로 넘기면 FileManager가 한글 이름 폴더를 찾지 못한다.
  public static func fsPath(_ url: URL) -> String { url.path(percentEncoded: false) }

  /// 문서가 있는 캐릭터 id, 이름 순.
  public func characterIDs() -> [String] {
    documentFolders(in: charactersDir).filter(CharacterDocument.isValidID)
  }

  /// 문서가 있는 세계관 스케치 id, 이름 순.
  public func worldIDs() -> [String] {
    documentFolders(in: worldsDir).filter(WorldDocument.isValidID)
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

  /// 서재를 읽는다. 없으면 이미 있는 캐릭터·세계관을 「첫 번째 책」에 담아 만들고 저장한다.
  /// 문서 폴더는 읽기만 한다 — 책은 id로 가리키기만 하므로 그림·레이어 파일을 건드릴 까닭이 없다.
  public func loadLibrary(now: Date = Date()) throws -> (Library, LoadOutcome) {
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
        characterIDs: characterIDs(), worldIDs: worldIDs(), now: now)
      try saveLibrary(library)
      return (library, .recovered(movedAside: aside))
    }
    let library = Library.firstLaunch(characterIDs: characterIDs(), worldIDs: worldIDs(), now: now)
    try saveLibrary(library)
    return (library, .migrated)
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
