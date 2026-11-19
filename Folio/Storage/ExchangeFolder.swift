import FolioCore
import Foundation

/// 교환 폴더(명세 「주고받는 폴더」). 파일 앱에서 한 번 고른 폴더를 북마크로 기억해 두고 바로 쓴다.
enum ExchangeFolder {
  private static let key = "exchangeFolderBookmark"

  static var url: URL? {
    guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
    var stale = false
    guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale) else {
      return nil
    }
    if stale { remember(url) }
    return url
  }

  static func remember(_ url: URL) {
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    if let data = try? url.bookmarkData() {
      UserDefaults.standard.set(data, forKey: key)
    }
  }

  /// `<교환 폴더>/<id>/front.png … proportions.json`을 쓴다. 돌려주는 값은 쓴 파일 이름.
  nonisolated static func write(
    files: [(fileName: String, data: Data)], characterID: String, to folder: URL
  ) throws -> [String] {
    let access = folder.startAccessingSecurityScopedResource()
    defer { if access { folder.stopAccessingSecurityScopedResource() } }
    let dir = folder.appending(path: characterID, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for file in files {
      try file.data.write(to: dir.appending(path: file.fileName), options: .atomic)
    }
    return files.map(\.fileName)
  }
}
