import FolioCore
import Foundation

/// 스토리 파일 저장(명세 7단계 「불러오기」). 사용자의 파일은 그 자리에 이어 두고(북마크) 읽기만 한다. 읽은 글은 책 폴더에 사본으로 둬서,
/// 이어 둔 파일을 읽지 못해도 마지막으로 읽은 이야기를 보인다.
///
///     <root>/Books/<책 id>/Story/story.md · link.bookmark · link.json
enum StoryStore {
  nonisolated struct Saved: Sendable {
    var text: String?
    var bookmark: Data?
    var fileName: String?
    var readAt: Date?
  }

  nonisolated struct LinkInfo: Codable, Sendable {
    var fileName: String
    var readAt: Date?
  }

  nonisolated enum ReadError: LocalizedError {
    case missing
    case tooLarge
    case unreadable(String)

    var errorDescription: String? {
      switch self {
      case .missing: "파일을 찾지 못했습니다(옮기거나 지웠을 수 있습니다)"
      case .tooLarge: "파일이 너무 큽니다(5MB까지 읽습니다)"
      case .unreadable(let reason): "파일을 읽지 못했습니다: \(reason)"
      }
    }
  }

  /// 이야기 글로는 넉넉하고, 실수로 큰 파일을 고른 것은 막는 크기.
  nonisolated static let maxBytes = 5 * 1024 * 1024

  nonisolated private static func dir(_ bookID: String) -> URL? {
    LibraryFolder(root: URL.documentsDirectory).bookDir(bookID)?
      .appending(path: "Story", directoryHint: .isDirectory)
  }

  nonisolated static func load(bookID: String) -> Saved {
    guard let dir = dir(bookID) else { return Saved() }
    let text = (try? Data(contentsOf: dir.appending(path: "story.md"))).map(decode)
    let bookmark = try? Data(contentsOf: dir.appending(path: "link.bookmark"))
    let info = (try? Data(contentsOf: dir.appending(path: "link.json"))).flatMap {
      try? JSONDecoder.story.decode(LinkInfo.self, from: $0)
    }
    return Saved(text: text, bookmark: bookmark, fileName: info?.fileName, readAt: info?.readAt)
  }

  /// 사본을 먼저 쓰고 이어 둔 정보를 나중에 쓴다 — 중간에 멈춰도 사본 없는 잇기가 남지 않게.
  nonisolated static func save(
    text: String, bookmark: Data, fileName: String, readAt: Date, bookID: String
  )
    throws
  {
    guard let dir = dir(bookID) else { throw CocoaError(.fileWriteInvalidFileName) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: dir.appending(path: "story.md"), options: .atomic)
    try bookmark.write(to: dir.appending(path: "link.bookmark"), options: .atomic)
    try JSONEncoder.story.encode(LinkInfo(fileName: fileName, readAt: readAt))
      .write(to: dir.appending(path: "link.json"), options: .atomic)
  }

  /// 「스토리 파일 빼기」 — 앱 안의 사본과 잇기만 지운다. 사용자의 파일은 건드리지 않는다.
  nonisolated static func remove(bookID: String) throws {
    guard let dir = dir(bookID), FileManager.default.fileExists(atPath: LibraryFolder.fsPath(dir))
    else { return }
    try FileManager.default.removeItem(at: dir)
  }

  /// 파일 앱에서 고른 파일(보안 범위 URL)의 북마크.
  nonisolated static func bookmark(for url: URL) throws -> Data {
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    return try url.bookmarkData()
  }

  /// 이어 둔 파일을 읽는다. iCloud에서 아직 내려받지 않은 파일은 파일 조율이 받아 온 뒤 읽는다. 북마크가 낡았으면 새 것을 돌려준다.
  nonisolated static func read(bookmark: Data) throws -> (
    text: String, fileName: String, bookmark: Data
  ) {
    var stale = false
    guard let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale) else {
      throw ReadError.missing
    }
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    var coordinationError: NSError?
    var result: Result<Data, Error> = .failure(ReadError.missing)
    NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) {
      readURL in
      do {
        let size = (try readURL.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
        guard size <= maxBytes else { throw ReadError.tooLarge }
        result = .success(try Data(contentsOf: readURL))
      } catch let error as ReadError {
        result = .failure(error)
      } catch {
        let missing = (error as NSError).code == NSFileReadNoSuchFileError
        result = .failure(
          missing ? ReadError.missing : ReadError.unreadable(error.localizedDescription))
      }
    }
    if let coordinationError { throw ReadError.unreadable(coordinationError.localizedDescription) }
    let data = try result.get()
    let fresh = stale ? ((try? url.bookmarkData()) ?? bookmark) : bookmark
    return (decode(data), url.lastPathComponent, fresh)
  }

  /// 대부분 UTF-8이지만, 윈도에서 쓴 글(EUC-KR)과 UTF-16도 읽는다.
  nonisolated static func decode(_ data: Data) -> String {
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

  /// 「형식 예시 내보내기」로 건넬 파일.
  nonisolated static func writeExample() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appending(
      path: "StoryExample", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appending(path: StoryOutline.exampleFileName)
    try Data(StoryOutline.exampleText.utf8).write(to: url, options: .atomic)
    return url
  }
}

extension JSONEncoder {
  nonisolated static var story: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return encoder
  }
}

extension JSONDecoder {
  nonisolated static var story: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }
}
