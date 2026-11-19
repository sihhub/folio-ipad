import CryptoKit
import FolioCore
import Foundation

/// 참고 보드 저장소(명세 6단계 「참고 보드」). 담은 그림은 그 책 폴더(`LibraryFolder.referencesDir`) 안에만 둔다.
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
    var added = 0
    var duplicates = 0
    var failed: [String] = []

    var isEmpty: Bool { added == 0 && duplicates == 0 && failed.isEmpty }
  }

  private func fsPath(_ url: URL) -> String { LibraryFolder.fsPath(url) }

  private func exists(_ url: URL) -> Bool { fm.fileExists(atPath: fsPath(url)) }

  // MARK: 보드

  /// 그 책의 참고 그림, 최근 담은 것이 먼저.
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
  /// 보드에 뜨지 않게(목록은 `reference.json`이 있는 폴더만 본다).
  func add(_ data: Data, suggestedName: String?, bookID: String, now: Date = Date()) -> AddOutcome {
    guard let info = ReferenceImageIO.info(data), let dir = folder.referencesDir(bookID: bookID)
    else { return .unreadable }
    let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    let existing = references(bookID: bookID)
    guard !existing.contains(where: { $0.contentHash == hash }) else { return .duplicate }
    let id = Book.makeID()
    let base = dir.appending(path: id, directoryHint: .isDirectory)
    let name =
      suggestedName.flatMap(SceneDocument.cleanedName)
      ?? ReferenceImage.defaultName(existing: existing.map(\.name))
    let image = ReferenceImage(
      id: id, name: name, addedAt: now,
      fileName: ReferenceImage.originalFileName(extension: info.fileExtension), width: info.width,
      height: info.height, contentHash: hash)
    do {
      try fm.createDirectory(at: base, withIntermediateDirectories: true)
      try data.write(to: base.appending(path: image.fileName), options: .atomic)
      if let thumbnail = ReferenceImageIO.thumbnail(data) {
        try thumbnail.write(
          to: base.appending(path: ReferenceImage.thumbnailFileName), options: .atomic)
      }
      try writeMetadata(image, in: base)
      return .added(image)
    } catch {
      try? fm.removeItem(at: base)
      return .unreadable
    }
  }

  func rename(bookID: String, id: String, to name: String) throws {
    guard let base = folder.referenceDir(bookID: bookID, id: id),
      var image = readMetadata(in: base)
    else { throw CocoaError(.fileNoSuchFile) }
    image.name = name
    try writeMetadata(image, in: base)
  }

  func delete(bookID: String, id: String) throws {
    guard let base = folder.referenceDir(bookID: bookID, id: id), exists(base) else { return }
    try fm.removeItem(at: base)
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

  func thumbnailURL(bookID: String, id: String) -> URL? {
    guard let base = folder.referenceDir(bookID: bookID, id: id) else { return nil }
    let url = base.appending(path: ReferenceImage.thumbnailFileName)
    return exists(url) ? url : nil
  }

  // MARK: 구도 읽기

  /// 저장된 읽기. 읽는 규칙이 바뀌기 전에 읽은 것은 없는 것으로 본다(다시 읽는다).
  func reading(bookID: String, id: String) -> CompositionReading? {
    guard let base = folder.referenceDir(bookID: bookID, id: id),
      let data = try? Data(contentsOf: base.appending(path: ReferenceImage.readingFileName)),
      let reading = try? JSONDecoder.reference.decode(CompositionReading.self, from: data),
      reading.version >= CompositionReading.currentVersion
    else { return nil }
    return reading
  }

  func saveReading(_ reading: CompositionReading, bookID: String, id: String) throws {
    guard let base = folder.referenceDir(bookID: bookID, id: id), exists(base) else {
      throw CocoaError(.fileNoSuchFile)
    }
    try JSONEncoder.reference.encode(reading).write(
      to: base.appending(path: ReferenceImage.readingFileName), options: .atomic)
  }

  // MARK: 캐릭터 그림 읽기

  /// 저장된 인물 읽기. 읽는 규칙이 바뀌기 전에 읽은 것은 없는 것으로 본다(다시 읽는다).
  func pose(bookID: String, id: String) -> PoseReading? {
    guard let base = folder.referenceDir(bookID: bookID, id: id),
      let data = try? Data(contentsOf: base.appending(path: ReferenceImage.poseFileName)),
      let pose = try? JSONDecoder.reference.decode(PoseReading.self, from: data),
      pose.version >= PoseReading.currentVersion
    else { return nil }
    return pose
  }

  func savePose(_ pose: PoseReading, bookID: String, id: String) throws {
    guard let base = folder.referenceDir(bookID: bookID, id: id), exists(base) else {
      throw CocoaError(.fileNoSuchFile)
    }
    try JSONEncoder.reference.encode(pose).write(
      to: base.appending(path: ReferenceImage.poseFileName), options: .atomic)
  }

  // MARK: 가져오기 폴더 · Folio로 열기

  /// 파일 앱에 「Folio › 가져오기」가 늘 보이게 만들어 둔다.
  func prepareImportFolder() {
    try? fm.createDirectory(at: folder.importDir, withIntermediateDirectories: true)
  }

  /// 「가져오기」 폴더에 담을 그림이 있는지 — 없으면 책을 새로 만들 까닭이 없다.
  func hasImportCandidates() -> Bool {
    let names = (try? fm.contentsOfDirectory(atPath: fsPath(folder.importDir))) ?? []
    return names.contains(where: ReferenceImage.isImportCandidate)
  }

  /// 「가져오기」 폴더 맨 위의 그림을 그 책에 담고 원본은 지운다. 이미 담긴 그림도 원본을 지운다 — 같은 파일을 두 번 넣지
  /// 않으려고. 읽지 못한 그림은 그대로 두고 이름을 알린다. 그림이 아닌 파일·하위 폴더는 건드리지 않는다.
  func importFolder(into bookID: String) -> ImportSummary {
    prepareImportFolder()
    let dir = folder.importDir
    let names = ((try? fm.contentsOfDirectory(atPath: fsPath(dir))) ?? [])
      .filter(ReferenceImage.isImportCandidate)
      .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    var summary = ImportSummary()
    for name in names {
      let url = dir.appending(path: name)
      var isDirectory: ObjCBool = false
      guard fm.fileExists(atPath: fsPath(url), isDirectory: &isDirectory), !isDirectory.boolValue,
        let data = try? Data(contentsOf: url)
      else { continue }
      switch add(data, suggestedName: ReferenceImage.name(fromFileName: name), bookID: bookID) {
      case .added:
        summary.added += 1
        try? fm.removeItem(at: url)
      case .duplicate:
        summary.duplicates += 1
        try? fm.removeItem(at: url)
      case .unreadable:
        summary.failed.append(name)
      }
    }
    return summary
  }

  /// 다른 앱의 「Folio로 열기」·파일 앱에서 고른 파일. 제자리에서 열기를 허락했으므로 남의 파일일 수 있어 지우지 않는다 —
  /// 시스템이 앱 안(Documents/Inbox, tmp)에 복사해 넘겨준 것만 담은 뒤 지운다.
  func importFile(at url: URL, into bookID: String) -> AddOutcome {
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    guard let data = try? Data(contentsOf: url) else { return .unreadable }
    let outcome = add(
      data, suggestedName: ReferenceImage.name(fromFileName: url.lastPathComponent),
      bookID: bookID)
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
