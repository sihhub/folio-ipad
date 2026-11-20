import Foundation

/// 책 하나의 스토리 파일(앱 내부용, 약속 아님).
///
///     <root>/Books/<책 id>/Story/story.json
///
/// 이어 두기 시절(앞 빌드)에는 사용자의 스토리 파일을 북마크로 이어 두고 읽은 글을 사본으로 두었다:
///
///     <root>/Books/<책 id>/Story/story.md · link.bookmark · link.json
///
/// 처음 열 때 한 번 그 파일을 가져와 `story.json`을 만들고, 그 뒤로는 `story.json`만 읽는다(명세 7단계 「가져오기·내보내기」).
public struct StoryFolder: Sendable {
  public let dir: URL

  public init?(root: URL, bookID: String) {
    guard let book = LibraryFolder(root: root).bookDir(bookID) else { return nil }
    dir = book.appending(path: "Story", directoryHint: .isDirectory)
  }

  public var storyFile: URL { dir.appending(path: "story.json") }
  var linkedCopy: URL { dir.appending(path: "story.md") }
  var linkBookmark: URL { dir.appending(path: "link.bookmark") }
  var linkInfo: URL { dir.appending(path: "link.json") }
  /// 가져온 뒤 남겨 두는 사본(다시 읽지 않는다).
  var importedCopy: URL { dir.appending(path: "story-linked.md") }

  public enum Opened: Equatable, Sendable {
    /// 아직 스토리가 없다.
    case empty
    case loaded(Story)
    /// 이어 둔 파일(또는 그 사본)을 처음 한 번 가져왔다. `fromCopy`면 이어 둔 파일을 읽지 못해 사본으로 가져온 것.
    case migrated(Story, problems: [StoryProblem], fromCopy: Bool)
    /// `story.json`을 읽지 못해 `movedAside`로 치워 두었다 — 덮어쓰면 스토리를 잃는다.
    case unreadable(movedAside: URL)
  }

  /// 스토리를 연다. `readLinked`는 이어 둔 파일을 북마크로 읽는다(앱이 보안 범위 URL로 읽는다). 읽지 못하면 nil.
  public func open(now: Date = Date(), readLinked: (Data) -> Data?) -> Opened {
    let fm = FileManager.default
    if fm.fileExists(atPath: LibraryFolder.fsPath(storyFile)) {
      if let data = try? Data(contentsOf: storyFile),
        let story = try? JSONDecoder().decode(Story.self, from: data)
      {
        return .loaded(story.normalized())
      }
      let aside = dir.appending(path: "story-unreadable-\(Int(now.timeIntervalSince1970)).json")
      do {
        try fm.moveItem(at: storyFile, to: aside)
        return .unreadable(movedAside: aside)
      } catch {
        return .unreadable(movedAside: storyFile)
      }
    }
    let bookmark = try? Data(contentsOf: linkBookmark)
    let copy = try? Data(contentsOf: linkedCopy)
    guard bookmark != nil || copy != nil else { return .empty }
    let linked = bookmark.flatMap(readLinked)
    guard let data = linked ?? copy else { return .empty }
    let outline = StoryOutline.parse(StoryText.decode(data))
    let story = Story.imported(from: outline)
    do {
      try save(story)
    } catch {
      // 저장하지 못했어도 이번에는 보인다. 다음에 열 때 다시 가져온다.
      return .migrated(story, problems: outline.problems, fromCopy: linked == nil)
    }
    // `story.json`을 쓴 뒤에만 치운다 — 그 사이에 멈춰도 다음에 열 때 `story.json`을 읽고, 이어 둔 파일은 다시 읽지 않는다.
    try? fm.removeItem(at: linkBookmark)
    try? fm.removeItem(at: linkInfo)
    if fm.fileExists(atPath: LibraryFolder.fsPath(linkedCopy)) {
      try? fm.removeItem(at: importedCopy)
      try? fm.moveItem(at: linkedCopy, to: importedCopy)
    }
    return .migrated(story, problems: outline.problems, fromCopy: linked == nil)
  }

  public func save(_ story: Story) throws {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(story).write(to: storyFile, options: .atomic)
  }
}

/// 스토리 파일 글 읽기.
public enum StoryText {
  /// 이야기 글로는 넉넉하고, 실수로 큰 파일을 고른 것은 막는 크기.
  public static let maxBytes = 5 * 1024 * 1024

  /// 대부분 UTF-8이지만, 윈도에서 쓴 글(EUC-KR)과 UTF-16도 읽는다.
  public static func decode(_ data: Data) -> String {
    if let text = String(data: data, encoding: .utf8) { return text }
    if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]),
      let text = String(data: data, encoding: .utf16)
    {
      return text
    }
    let korean = String.Encoding(
      rawValue: CFStringConvertEncodingToNSStringEncoding(
        CFStringEncoding(CFStringEncodings.EUC_KR.rawValue)))
    if let text = String(data: data, encoding: korean) { return text }
    return String(decoding: data, as: UTF8.self)
  }
}
