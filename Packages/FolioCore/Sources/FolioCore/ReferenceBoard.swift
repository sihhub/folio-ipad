import CoreGraphics
import Foundation

// 명세 6단계 「참고 스케치」 · 「담기」. 형식은 앱 내부용이다.

/// 참고 그림의 종류 — 어느 탭(캐릭터·미술·물건 설정, 스토리의 장면)의 참고 스케치에 놓이는지. 저장된 파일과 맞추려고
/// 탭 이름이 바뀌기 전의 값을 그대로 둔다: `world`는 미술 설정(옛 세계관 스케치), `story`는 장면(옛 장면 스케치)이다.
/// 물건(`object`)은 옛 메카·소품 두 탭을 합친 것이라, 저장된 `mecha` · `prop`도 물건으로 읽는다(`init(stored:)`).
public enum ReferenceKind: String, Codable, CaseIterable, Sendable, Identifiable {
  case character, world, object, story

  /// 옛 메카·소품 참고 그림의 저장 값. 파일은 고치지 않고 읽을 때 물건으로 본다.
  public static let legacyObjectValues: Set<String> = ["mecha", "prop"]

  /// 저장된 값(지금 값과 옛 메카·소품 값). 모르는 값이면 nil.
  public init?(stored value: String) {
    if let kind = ReferenceKind(rawValue: value) {
      self = kind
    } else if Self.legacyObjectValues.contains(value) {
      self = .object
    } else {
      return nil
    }
  }

  /// 모르는 값은 그대로 오류로 둔다 — 종류를 지어내 쓰면(자동 나누기가 덮어써) 다른 빌드가 정한 종류를 잃는다.
  public init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    let value = try container.decode(String.self)
    guard let kind = ReferenceKind(stored: value) else {
      throw DecodingError.dataCorruptedError(
        in: container, debugDescription: "모르는 참고 그림 종류: \(value)")
    }
    self = kind
  }

  public var id: Self { self }

  public var label: String {
    switch self {
    case .character: "캐릭터"
    case .world: "미술"
    case .object: "물건"
    case .story: "장면"
    }
  }

  /// 「가져오기」 안의 하위 폴더 — 거기 넣은 그림은 이 탭으로 들어온다.
  public var importFolderName: String { label }

  /// 탭 이름을 바꾸기 전의 하위 폴더. 이것도 읽어 이 탭으로 넣는다.
  public var legacyImportFolderNames: [String] {
    switch self {
    case .world: ["세계관"]
    case .object: ["메카", "소품"]
    case .story: ["스토리"]
    case .character: []
    }
  }

  /// 「가져오기」 안에서 읽는 하위 폴더(지금 이름과 옛 이름)와 그 폴더의 그림이 들어갈 탭.
  public static var importFolders: [(name: String, kind: ReferenceKind)] {
    allCases.flatMap { kind in
      ([kind.importFolderName] + kind.legacyImportFolderNames).map { ($0, kind) }
    }
  }

  /// 옛 하위 폴더를 처음 열 때 지금 이름으로 바꾸는지(이미 둘 다 있으면 둘 다 읽는다). 옛 「세계관」은 바꾸지 않고 그대로 읽는다(명세 「담기」).
  public var renamesLegacyImportFolder: Bool { self == .story }
}

/// 담은 그림 하나. 그 책 폴더 안에만 둔다:
///
///     <root>/Books/<책 id>/References/<그림 id>/reference.json · original.<확장자> · thumbnail.jpg
///
/// 예전에 그림을 읽어 둔 결과(`reading.json` · `figures.json` · `pose.json` · 카드 그림)는 쓰지 않고 그 폴더에 그대로 둔다.
public struct ReferenceImage: Codable, Equatable, Identifiable, Sendable {
  public static let metadataFileName = "reference.json"
  public static let thumbnailFileName = "thumbnail.jpg"
  /// 파일 앱의 「Folio › 가져오기」 폴더.
  public static let importFolderName = "가져오기"

  /// 폴더 이름. 이름(`name`)을 바꿔도 그대로다.
  public var id: String
  public var name: String
  public var addedAt: Date
  /// 담은 그대로의 파일(`original.jpg` 등).
  public var fileName: String
  /// 방향(EXIF)을 바로 세운 픽셀 크기.
  public var width: Int
  public var height: Int
  /// 담은 파일 바이트의 SHA-256 — 같은 그림을 두 번 담지 않으려고.
  public var contentHash: String
  /// 어느 탭의 참고인지. 「참고」 탭 시절에 담은 그림은 없다(nil) — 처음 읽을 때 자동으로 나눈다.
  public var kind: ReferenceKind?

  public init(
    id: String = SketchName.makeID(), name: String, addedAt: Date, fileName: String, width: Int,
    height: Int, contentHash: String, kind: ReferenceKind? = nil
  ) {
    self.id = id
    self.name = name
    self.addedAt = addedAt
    self.fileName = fileName
    self.width = width
    self.height = height
    self.contentHash = contentHash
    self.kind = kind
  }

  /// 가로 ÷ 세로.
  public var aspect: Double { height > 0 ? Double(width) / Double(height) : 1 }

  /// 「참고 N」에서 지금 있는 가장 큰 N 다음 번호.
  public static func defaultName(existing names: [String]) -> String {
    let numbers = names.compactMap { name -> Int? in
      guard name.hasPrefix("참고 ") else { return nil }
      return Int(name.dropFirst(3))
    }
    return "참고 \((numbers.max() ?? 0) + 1)"
  }

  /// 파일 이름에서 확장자를 뗀 이름. 비면 nil.
  public static func name(fromFileName fileName: String) -> String? {
    let stem = (fileName as NSString).deletingPathExtension
    return SketchName.cleanedName(stem)
  }

  /// 담을 수 있는 그림 파일 확장자. 숨은 파일(`.`으로 시작)은 받지 않는다 — 파일 앱이 쓰다 만 파일이나 시스템 파일이라서.
  public static let imageExtensions: Set<String> = [
    "jpg", "jpeg", "png", "heic", "heif", "gif", "tif", "tiff", "bmp", "webp",
  ]

  public static func isImportCandidate(fileName: String) -> Bool {
    guard !fileName.hasPrefix(".") else { return false }
    return imageExtensions.contains((fileName as NSString).pathExtension.lowercased())
  }

  /// 원본을 저장할 이름. 확장자는 들어온 형식을 따른다(모르면 `bin`이 아니라 읽을 수 있는 jpg로 다시 쓴 쪽을 쓴다 — 앱이 정한다).
  public static func originalFileName(extension ext: String) -> String {
    let clean = ext.lowercased().filter { $0.isLetter || $0.isNumber }
    return "original.\(clean.isEmpty ? "jpg" : clean)"
  }
}

extension LibraryFolder {
  /// 책마다의 폴더(참고 그림). 캐릭터·세계관 문서는 책과 상관없이 따로 둔다(명세 「서재와 책」).
  public var booksDir: URL { root.appending(path: "Books", directoryHint: .isDirectory) }

  /// 파일 앱에 보이는 「가져오기」 폴더.
  public var importDir: URL {
    root.appending(path: ReferenceImage.importFolderName, directoryHint: .isDirectory)
  }

  /// 책 id는 앱이 만든 값이지만 폴더 이름으로 쓰이므로 경로를 벗어나지 않는지 먼저 본다.
  public func bookDir(_ bookID: String) -> URL? {
    guard SketchName.isValidID(bookID) else { return nil }
    return booksDir.appending(path: bookID, directoryHint: .isDirectory)
  }

  public func referencesDir(bookID: String) -> URL? {
    bookDir(bookID)?.appending(path: "References", directoryHint: .isDirectory)
  }

  public func referenceDir(bookID: String, id: String) -> URL? {
    guard SketchName.isValidID(id) else { return nil }
    return referencesDir(bookID: bookID)?.appending(path: id, directoryHint: .isDirectory)
  }

  /// 책을 지울 때 그 책 폴더에서 참고 그림만 지운다. 책 폴더의 다른 것(예전 스토리 파일 `Story/`)은 앱이 읽지도 쓰지도
  /// 않는 사용자의 글이라 남기고, 책 폴더는 비었을 때만 치운다(명세 「장면 탭」).
  public func deleteBookReferences(_ bookID: String) throws {
    let fm = FileManager.default
    guard let book = bookDir(bookID), let references = referencesDir(bookID: bookID) else { return }
    if fm.fileExists(atPath: Self.fsPath(references)) { try fm.removeItem(at: references) }
    if let left = try? fm.contentsOfDirectory(atPath: Self.fsPath(book)), left.isEmpty {
      try? fm.removeItem(at: book)
    }
  }
}

extension LibraryFolder {
  /// 「가져오기」의 한 폴더에서 담을 그림 파일, 경로 이름 순(사람이 보는 순서). `nested`면 하위 폴더 안까지 본다 — 탭 폴더
  /// (「미술」 등) 안에 묶어 넣은 그림도 그 탭으로 들인다(명세 「담기」). 숨은 파일·숨은 폴더는 보지 않는다.
  public static func importCandidates(in dir: URL, nested: Bool) -> [URL] {
    let fm = FileManager.default
    var found: [URL] = []
    if nested {
      let keys: [URLResourceKey] = [.isRegularFileKey]
      guard
        let walker = fm.enumerator(
          at: dir, includingPropertiesForKeys: keys,
          options: [.skipsHiddenFiles, .skipsPackageDescendants])
      else { return [] }
      for case let url as URL in walker
      where (try? url.resourceValues(forKeys: Set(keys)))?.isRegularFile == true
        && ReferenceImage.isImportCandidate(fileName: url.lastPathComponent)
      {
        found.append(url)
      }
    } else {
      for name in (try? fm.contentsOfDirectory(atPath: fsPath(dir))) ?? []
      where ReferenceImage.isImportCandidate(fileName: name) {
        let url = dir.appending(path: name)
        var isDirectory: ObjCBool = false
        if fm.fileExists(atPath: fsPath(url), isDirectory: &isDirectory), !isDirectory.boolValue {
          found.append(url)
        }
      }
    }
    let base = fsPath(dir.standardizedFileURL)
    func relative(_ url: URL) -> String {
      let path = fsPath(url.standardizedFileURL)
      return path.hasPrefix(base) ? String(path.dropFirst(base.count)) : path
    }
    return found.sorted {
      relative($0).localizedStandardCompare(relative($1)) == .orderedAscending
    }
  }
}

extension Library {
  /// 「가져오기」 폴더·「Folio로 열기」로 들어온 그림을 담을 책: 마지막으로 연 책, 없으면 「첫 번째 책」.
  /// 둘 다 없으면 nil — 부른 쪽이 「첫 번째 책」을 만든다.
  public func referenceImportBook(lastOpenedID: String?) -> Book? {
    if let lastOpenedID, let book = book(lastOpenedID) { return book }
    return books.first { $0.title == Self.firstBookTitle }
  }
}
