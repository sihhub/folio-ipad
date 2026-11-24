import CryptoKit
import FolioCore
import Foundation

/// 참고 그림 저장소(명세 6단계 「참고 스케치」 · 「담기」). 담은 그림은 그 책 폴더(`LibraryFolder.referencesDir`) 안에만 둔다.
/// 문서 저장소(`DocumentStore`)와 겹치는 파일이 없어 따로 둔 actor 하나로만 쓴다.
actor ReferenceStore {
  let folder: LibraryFolder
  private let fm = FileManager.default

  init(root: URL = URL.documentsDirectory) {
    folder = LibraryFolder(root: root)
  }

  nonisolated enum AddOutcome: Sendable {
    case added(ReferenceImage)
    /// 같은 그림(같은 바이트)이 이미 그 책에 있다.
    case duplicate
    /// 그림으로 읽지 못했다.
    case unreadable
  }

  nonisolated struct ImportSummary: Sendable {
    var added: [String] = []
    var duplicates = 0
    var failed: [String] = []

    var isEmpty: Bool { added.isEmpty && duplicates == 0 && failed.isEmpty }

    mutating func merge(_ other: ImportSummary) {
      added += other.added
      duplicates += other.duplicates
      failed += other.failed
    }
  }

  /// 「가져오기」에서 담을 그림 하나와 들어갈 탭(맨 위는 nil — 자동으로 나눈다).
  nonisolated struct ImportItem: Sendable {
    let url: URL
    let kind: ReferenceKind?
  }

  /// 같은 그림인지·「참고 N」 번호를 가리는 데 쓰는, 이미 담긴 그림의 요약.
  private struct Known {
    var hashes: Set<String>
    var names: [String]

    init(_ images: [ReferenceImage]) {
      hashes = Set(images.map(\.contentHash))
      names = images.map(\.name)
    }
  }

  private func fsPath(_ url: URL) -> String { LibraryFolder.fsPath(url) }

  private func exists(_ url: URL) -> Bool { fm.fileExists(atPath: fsPath(url)) }

  // MARK: 그림

  /// 그 책의 참고 그림(모든 종류), 최근 담은 것이 먼저.
  func references(bookID: String) -> [ReferenceImage] {
    guard let dir = folder.referencesDir(bookID: bookID) else { return [] }
    let items = (try? fm.contentsOfDirectory(atPath: fsPath(dir))) ?? []
    return items.compactMap { id -> ReferenceImage? in
      guard let base = folder.referenceDir(bookID: bookID, id: id) else { return nil }
      return readMetadata(in: base).flatMap { $0.id == id ? $0 : nil }
    }
    .sorted { $0.addedAt != $1.addedAt ? $0.addedAt > $1.addedAt : $0.id < $1.id }
  }

  private func readMetadata(in base: URL) -> ReferenceImage? {
    guard let data = try? Data(contentsOf: base.appending(path: ReferenceImage.metadataFileName))
    else { return nil }
    return try? JSONDecoder.reference.decode(ReferenceImage.self, from: data)
  }

  private func writeMetadata(_ image: ReferenceImage, in base: URL) throws {
    try JSONEncoder.reference.encode(image).write(
      to: base.appending(path: ReferenceImage.metadataFileName), options: .atomic)
  }

  /// 바이트 그대로 담는다. 원본·썸네일을 먼저 쓰고 `reference.json`을 맨 나중에 쓴다 — 중간에 멈춰도 반쯤 담긴 그림이
  /// 갤러리에 뜨지 않게(목록은 `reference.json`이 있는 폴더만 본다). `kind`가 없으면 처음 읽을 때 자동으로 나눈다.
  func add(
    _ data: Data, suggestedName: String?, bookID: String, kind: ReferenceKind?, now: Date = Date()
  ) -> AddOutcome {
    guard let info = ReferenceImageIO.info(data), folder.referencesDir(bookID: bookID) != nil
    else { return .unreadable }
    var known = Known(references(bookID: bookID))
    return add(
      data, info: info, suggestedName: suggestedName, bookID: bookID, kind: kind, now: now,
      known: &known)
  }

  /// 여러 장을 담을 때는 `known`을 한 번만 읽어 이어 쓴다 — 그림마다 책의 `reference.json`을 모두 다시 읽으면
  /// 담긴 그림이 수천 장일 때 한 장에 1초 가까이 걸린다.
  private func add(
    _ data: Data, info: ReferenceImageIO.Info? = nil, suggestedName: String?, bookID: String,
    kind: ReferenceKind?, now: Date, known: inout Known
  ) -> AddOutcome {
    guard let info = info ?? ReferenceImageIO.info(data),
      let dir = folder.referencesDir(bookID: bookID)
    else { return .unreadable }
    let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    guard !known.hashes.contains(hash) else { return .duplicate }
    let id = SketchName.makeID()
    let base = dir.appending(path: id, directoryHint: .isDirectory)
    let name =
      suggestedName.flatMap(SketchName.cleanedName)
      ?? ReferenceImage.defaultName(existing: known.names)
    let image = ReferenceImage(
      id: id, name: name, addedAt: now,
      fileName: ReferenceImage.originalFileName(extension: info.fileExtension), width: info.width,
      height: info.height, contentHash: hash, kind: kind)
    do {
      try fm.createDirectory(at: base, withIntermediateDirectories: true)
      try data.write(to: base.appending(path: image.fileName), options: .atomic)
      if let thumbnail = ReferenceImageIO.thumbnail(data) {
        try thumbnail.write(
          to: base.appending(path: ReferenceImage.thumbnailFileName), options: .atomic)
      }
      try writeMetadata(image, in: base)
      known.hashes.insert(hash)
      known.names.append(name)
      return .added(image)
    } catch {
      try? fm.removeItem(at: base)
      return .unreadable
    }
  }

  func rename(bookID: String, id: String, to name: String) throws {
    try change(bookID: bookID, id: id) { $0.name = name }
  }

  /// 「옮기기」와 자동으로 나누기.
  func setKind(_ kind: ReferenceKind, bookID: String, id: String) throws {
    try change(bookID: bookID, id: id) { $0.kind = kind }
  }

  private func change(bookID: String, id: String, _ edit: (inout ReferenceImage) -> Void) throws {
    guard let base = folder.referenceDir(bookID: bookID, id: id),
      var image = readMetadata(in: base)
    else { throw CocoaError(.fileNoSuchFile) }
    edit(&image)
    try writeMetadata(image, in: base)
  }

  func delete(bookID: String, id: String) throws {
    guard let base = folder.referenceDir(bookID: bookID, id: id), exists(base) else { return }
    try fm.removeItem(at: base)
  }

  /// 「이 탭의 참고 그림 모두 지우기」 — 그 탭의 그림 폴더를 통째로 지운다(그림 파일과, 예전에 읽어 둔 결과까지).
  /// 다른 탭의 그림은 그대로다. 지운 수를 돌려준다. 하나라도 지우지 못하면 그때까지 지운 것은 지운 채로 오류를 낸다.
  func deleteAll(bookID: String, kind: ReferenceKind) throws -> Int {
    var count = 0
    for image in references(bookID: bookID) where image.kind == kind {
      try delete(bookID: bookID, id: image.id)
      count += 1
    }
    return count
  }

  /// 책을 지울 때 그 책의 참고 그림도 지운다.
  func deleteBook(_ bookID: String) throws {
    guard let base = folder.bookDir(bookID), exists(base) else { return }
    try fm.removeItem(at: base)
  }

  func originalURL(bookID: String, id: String) -> URL? {
    guard let base = folder.referenceDir(bookID: bookID, id: id), let image = readMetadata(in: base)
    else { return nil }
    let url = base.appending(path: image.fileName)
    return exists(url) ? url : nil
  }

  // MARK: 가져오기 폴더 · Folio로 열기

  /// 파일 앱에 「Folio › 가져오기」와 그 안의 「캐릭터」·「미술」·「물건」·「장면」이 늘 보이게 만들어 둔다.
  func prepareImportFolder() {
    for kind in ReferenceKind.allCases {
      let dir = folder.importDir.appending(path: kind.importFolderName, directoryHint: .isDirectory)
      // 탭 이름이 바뀌기 전 폴더(「스토리」)는 지금 이름으로 옮긴다 — 안에 넣어 둔 그림째. 이미 둘 다 있으면 둘 다 읽는다.
      // 옛 「세계관」 · 「메카」 · 「소품」은 옮기지 않고 그 자리에서 읽는다(`importSources`).
      for legacy in kind.legacyImportFolderNames
      where kind.renamesLegacyImportFolder && !exists(dir) {
        let old = folder.importDir.appending(path: legacy, directoryHint: .isDirectory)
        if exists(old) { try? fm.moveItem(at: old, to: dir) }
      }
      try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }
  }

  /// 「가져오기」(맨 위와 종류 폴더)에 담을 그림이 있는지 — 없으면 책을 새로 만들 까닭이 없다.
  func hasImportCandidates() -> Bool {
    importSources().contains { !candidates(in: $0.dir, kind: $0.kind).isEmpty }
  }

  /// 맨 위는 자동으로 나누고(nil), 종류 폴더는 그 탭으로.
  private func importSources() -> [(dir: URL, kind: ReferenceKind?)] {
    [(folder.importDir, nil)]
      + ReferenceKind.importFolders.map {
        (folder.importDir.appending(path: $0.name, directoryHint: .isDirectory), $0.kind)
      }
  }

  /// 맨 위는 그 자리의 그림만 본다(종류 폴더가 그 안에 있다). 종류 폴더는 하위 폴더 안까지 본다.
  private func candidates(in dir: URL, kind: ReferenceKind?) -> [URL] {
    LibraryFolder.importCandidates(in: dir, nested: kind != nil)
  }

  /// 「가져오기」 폴더에서 담을 그림, 담을 순서대로(맨 위 다음 종류 폴더). 담기는 `importFiles`로 몇 장씩 나눠 한다.
  func importItems() -> [ImportItem] {
    prepareImportFolder()
    return importSources().flatMap { source in
      candidates(in: source.dir, kind: source.kind).map { ImportItem(url: $0, kind: source.kind) }
    }
  }

  /// 「가져오기」의 그림 몇 장을 그 책에 담고 원본은 지운다. 이미 담긴 그림도 원본을 지운다 — 같은 파일을 두 번 넣지 않으려고.
  /// 읽지 못한 그림은 그대로 두고 이름을 알린다. 그림이 아닌 파일과 폴더(비어도)는 건드리지 않는다 — 사용자가 만든 정리라서.
  /// 참고 그림 이름은 파일 이름(확장자 뺌)이다. 하위 폴더 이름은 붙이지 않는다.
  /// 이미 담긴 그림은 부를 때마다 새로 읽는다 — 사이사이 지운 그림을 같은 그림으로 여겨 원본을 지우지 않게.
  func importFiles(_ items: [ImportItem], into bookID: String) -> ImportSummary {
    var summary = ImportSummary()
    var known = Known(references(bookID: bookID))
    for item in items {
      let name = item.url.lastPathComponent
      guard let data = try? Data(contentsOf: item.url) else { continue }
      let outcome = add(
        data, suggestedName: ReferenceImage.name(fromFileName: name), bookID: bookID,
        kind: item.kind, now: Date(), known: &known)
      switch outcome {
      case .added(let image):
        summary.added.append(image.id)
        try? fm.removeItem(at: item.url)
      case .duplicate:
        summary.duplicates += 1
        try? fm.removeItem(at: item.url)
      case .unreadable:
        summary.failed.append(name)
      }
    }
    return summary
  }

  /// 다른 앱의 「Folio로 열기」·파일 앱에서 고른 파일. 제자리에서 열기를 허락했으므로 남의 파일일 수 있어 지우지 않는다 —
  /// 시스템이 앱 안(Documents/Inbox, tmp)에 복사해 넘겨준 것만 담은 뒤 지운다.
  func importFile(at url: URL, into bookID: String, kind: ReferenceKind?) -> AddOutcome {
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    guard let data = try? Data(contentsOf: url) else { return .unreadable }
    let outcome = add(
      data, suggestedName: ReferenceImage.name(fromFileName: url.lastPathComponent),
      bookID: bookID, kind: kind)
    // 시스템이 복사해 넘겨준 곳: 예전 방식의 Documents/Inbox와 tmp 아래의 「…-Inbox」.
    let copies = [
      folder.root.appending(path: "Inbox", directoryHint: .isDirectory), fm.temporaryDirectory,
    ]
    let path = fsPath(url.standardizedFileURL)
    if copies.contains(where: { path.hasPrefix(fsPath($0.standardizedFileURL)) }) {
      if case .unreadable = outcome {} else { try? fm.removeItem(at: url) }
    }
    return outcome
  }
}

extension JSONEncoder {
  nonisolated fileprivate static var reference: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys]
    return encoder
  }
}

extension JSONDecoder {
  nonisolated fileprivate static var reference: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }
}
