import FolioCore
import Foundation

/// 스토리 파일 읽고 쓰기(명세 7단계). 배치와 옮기기는 `StoryFolder`(FolioCore)가 맡고, 여기는 보안 범위 URL을 읽는 일만 한다.
enum StoryStore {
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

  nonisolated static func folder(_ bookID: String) -> StoryFolder? {
    StoryFolder(root: URL.documentsDirectory, bookID: bookID)
  }

  /// 책의 스토리를 연다. 이어 두기 시절의 파일은 여기서 한 번 가져온다.
  nonisolated static func open(bookID: String) -> StoryFolder.Opened {
    guard let folder = folder(bookID) else { return .empty }
    return folder.open { bookmark in try? readLinked(bookmark) }
  }

  nonisolated static func save(_ story: Story, bookID: String) throws {
    guard let folder = folder(bookID) else { throw CocoaError(.fileWriteInvalidFileName) }
    try folder.save(story)
  }

  /// 「글 파일 가져오기」에서 고른 파일(보안 범위 URL). iCloud에서 아직 내려받지 않은 파일은 파일 조율이 받아 온 뒤 읽는다.
  nonisolated static func read(_ url: URL) throws -> String {
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    return StoryText.decode(try coordinatedRead(url))
  }

  /// 이어 두기 시절의 북마크로 그 파일을 읽는다(옮기기 때 한 번만).
  nonisolated private static func readLinked(_ bookmark: Data) throws -> Data {
    var stale = false
    guard let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale) else {
      throw ReadError.missing
    }
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    return try coordinatedRead(url)
  }

  nonisolated private static func coordinatedRead(_ url: URL) throws -> Data {
    var coordinationError: NSError?
    var result: Result<Data, Error> = .failure(ReadError.missing)
    NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) {
      readURL in
      do {
        let size = (try readURL.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
        guard size <= StoryText.maxBytes else { throw ReadError.tooLarge }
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
    return try result.get()
  }

  /// 공유 시트로 건넬 글 파일.
  nonisolated static func writeShared(_ text: String, named name: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appending(
      path: "StoryExport", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    // 파일 이름에 쓸 수 없는 글자만 바꾼다.
    let safe = name.map { "/:\\".contains($0) ? "-" : $0 }
    let url = dir.appending(path: String(safe).isEmpty ? "스토리.md" : "\(String(safe)).md")
    try Data(text.utf8).write(to: url, options: .atomic)
    return url
  }

  /// 「형식 예시 내보내기」로 건넬 파일.
  nonisolated static func writeExample() throws -> URL {
    try writeShared(
      StoryOutline.exampleText,
      named: (StoryOutline.exampleFileName as NSString).deletingPathExtension)
  }
}
