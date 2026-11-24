import FolioCore
import Foundation
import ImageIO

/// 갤러리에서 여는 그림 하나를 가리킨다. id는 종류마다 앱 전체에서 하나라 책 없이도 가리킬 수 있다.
/// 새 그림은 모두 `study`(그림 문서, 명세 11단계)이고, 나머지는 예전 문서다(명세 「예전 문서」).
nonisolated enum SketchRef: Hashable, Sendable {
  /// 예전 설정화(`Characters/<캐릭터 이름>/`).
  case character(String)
  /// 예전 장면(`Stories/<id>/`).
  case scene(String)
  /// 예전 미술 설정(`Worlds/<id>/`).
  case world(String)
  /// 예전 물건 설정(`Designs/<id>/`).
  case design(String)
  /// 그림 문서(`Studies/<id>/`).
  case study(String)

  init(legacy kind: LegacyKind, id: String) {
    switch kind {
    case .sheet: self = .character(id)
    case .world: self = .world(id)
    case .design: self = .design(id)
    case .scene: self = .scene(id)
    }
  }

  /// 예전 문서면 그 종류와 폴더 이름.
  var legacy: (kind: LegacyKind, id: String)? {
    switch self {
    case .character(let id): (.sheet, id)
    case .world(let id): (.world, id)
    case .design(let id): (.design, id)
    case .scene(let id): (.scene, id)
    case .study: nil
    }
  }
}

/// 갤러리 카드 하나. 썸네일 파일만 가리키고, 레이어 그림은 읽지 않는다.
nonisolated struct SketchCard: Identifiable, Hashable, Sendable {
  var ref: SketchRef
  var name: String
  var modified: Date
  var thumbnail: URL?
  /// 가로 ÷ 세로. 썸네일을 읽기 전에 갤러리 자리를 잡으려고 미리 안다.
  var aspect: Double
  /// 원본이 있는 그림(모작) — 카드에 작은 「모작」 표시가 붙는다.
  var isStudy = false

  var id: SketchRef { ref }
}

/// 책 하나에 담긴 그림들, 탭별로 최근 고친 것이 먼저. 그림 문서는 문서에 적힌 탭에 예전 문서와 함께 놓인다.
nonisolated struct BookContents: Sendable, Equatable {
  var characters: [SketchCard] = []
  var worlds: [SketchCard] = []
  var scenes: [SketchCard] = []
  var objects: [SketchCard] = []

  /// 그 탭의 「내 스케치」 카드(장면은 스토리의 장면).
  func cards(_ kind: ReferenceKind) -> [SketchCard] {
    switch kind {
    case .character: characters
    case .world: worlds
    case .object: objects
    case .story: scenes
    }
  }

  fileprivate mutating func append(_ card: SketchCard, to kind: ReferenceKind) {
    switch kind {
    case .character: characters.append(card)
    case .world: worlds.append(card)
    case .object: objects.append(card)
    case .story: scenes.append(card)
    }
  }
}

/// 그림 레이어 하나(명세 9단계 「그림 레이어와 세 가지 보기」)의 원본·펜슬 자리. 둘 다 원본 사각형 크기다.
/// 원본은 한 번 구우면 바뀌지 않아, 처음 넣을 때(와 지운 레이어를 되살릴 때)만 준다.
nonisolated struct PictureFiles: Sendable {
  var rect: PictureOriginal
  /// 미리 곱한 RGBA.
  var original: [UInt8]?
  /// 한 채널.
  var pencil: [UInt8]?

  /// 레이어 그림(`<id>.png`) 옆의 파일 이름.
  static func originalName(_ id: UUID) -> String { "\(id.uuidString).original.png" }
  static func pencilName(_ id: UUID) -> String { "\(id.uuidString).pencil.png" }
}

/// 앱 안 저장소(배치는 `LibraryFolder`). 그리고 Documents/brushes.json · BrushTips/.
/// 저장은 이 actor 하나로만 해서 같은 파일을 동시에 쓰지 않는다.
actor DocumentStore {
  let folder: LibraryFolder
  private var root: URL { folder.root }
  private let fm = FileManager.default

  init(root: URL = URL.documentsDirectory) {
    folder = LibraryFolder(root: root)
  }

  private var tipsDir: URL { root.appending(path: "BrushTips", directoryHint: .isDirectory) }
  private var brushesFile: URL { root.appending(path: "brushes.json") }

  private func fsPath(_ url: URL) -> String { LibraryFolder.fsPath(url) }

  private func exists(_ url: URL) -> Bool { fm.fileExists(atPath: fsPath(url)) }

  // MARK: 서재

  func loadLibrary() throws -> (Library, LibraryFolder.LoadOutcome) {
    try folder.loadLibrary()
  }

  func saveLibrary(_ library: Library) throws {
    try folder.saveLibrary(library)
  }

  func characterExists(_ id: String) -> Bool {
    SketchName.isValidCharacterID(id)
      && exists(folder.characterDir(id).appending(path: "document.json"))
  }

  // MARK: 예전 문서 (명세 「예전 문서」)

  private func legacyDir(_ kind: LegacyKind, _ id: String) -> URL? {
    guard kind.isValidID(id) else { return nil }
    switch kind {
    case .sheet: return folder.characterDir(id)
    case .world: return folder.worldDir(id)
    case .design: return folder.designDir(id)
    case .scene: return folder.storyDir(id)
    }
  }

  func loadLegacy(_ ref: SketchRef) -> (LegacyDocument, [UUID: Data])? {
    guard let (kind, id) = ref.legacy, let base = legacyDir(kind, id),
      let json = try? Data(contentsOf: base.appending(path: "document.json")),
      let document = try? LegacyDocument(kind: kind, id: id, data: json)
    else { return nil }
    return (document, layerFiles(document.layers, in: base))
  }

  /// 예전 값은 읽은 그대로 다시 쓴다(`LegacyDocument.encoded`). `layers`에는 바뀐 레이어만 넣는다.
  func saveLegacy(
    _ document: LegacyDocument, layers: [UUID: [UInt8]], pictures: [UUID: PictureFiles] = [:],
    thumbnail: Thumbnailer.Input? = nil
  ) throws {
    guard let base = legacyDir(document.kind, document.id) else {
      throw CocoaError(.fileWriteInvalidFileName)
    }
    let (width, height) = document.canvasSize
    try write(
      document.encoded(), layers: layers, pictures: pictures, keep: document.layers,
      width: width, height: height, thumbnail: thumbnail, in: base)
  }

  /// 예전 설정화의 이름(= 캐릭터 이름 = 폴더 이름)을 바꾼다. 폴더를 통째로 옮기므로 그림 파일은 다시 쓰지 않는다.
  func renameCharacter(_ old: String, to new: String) throws {
    guard SketchName.isValidCharacterID(old), SketchName.isValidCharacterID(new), old != new else {
      throw CocoaError(.fileWriteInvalidFileName)
    }
    let from = folder.characterDir(old)
    let to = folder.characterDir(new)
    guard !exists(to) else { throw CocoaError(.fileWriteFileExists) }
    try fm.moveItem(at: from, to: to)
    // 문서 안의 id는 읽을 때 폴더 이름으로 맞추므로, 여기서 고치지 못해도 그림은 그대로 열린다.
    if let json = try? Data(contentsOf: to.appending(path: "document.json")),
      let document = try? LegacyDocument(kind: .sheet, id: new, data: json)
    {
      try? document.encoded().write(to: to.appending(path: "document.json"), options: .atomic)
    }
  }

  /// 열려 있지 않은 예전 장면·미술·물건의 이름만 바꾼다(그림 파일은 건드리지 않는다).
  func renameLegacy(_ ref: SketchRef, to name: String) throws {
    guard let (kind, id) = ref.legacy, kind != .sheet, let base = legacyDir(kind, id) else {
      return
    }
    let file = base.appending(path: "document.json")
    var document = try LegacyDocument(kind: kind, id: id, data: Data(contentsOf: file))
    document.name = name
    try document.encoded().write(to: file, options: .atomic)
  }

  func deleteLegacy(_ ref: SketchRef) throws {
    guard let (kind, id) = ref.legacy, let base = legacyDir(kind, id), exists(base) else { return }
    try fm.removeItem(at: base)
  }

  // MARK: 그림 문서 (명세 11단계)

  func saveStudy(
    _ study: StudyDocument, layers: [UUID: [UInt8]], pictures: [UUID: PictureFiles] = [:],
    thumbnail: Thumbnailer.Input? = nil
  ) throws {
    guard let base = folder.studyDir(study.id) else { throw CocoaError(.fileWriteInvalidFileName) }
    try write(
      JSONEncoder().encode(study), layers: layers, pictures: pictures, keep: study.layers,
      width: study.width, height: study.height, thumbnail: thumbnail, in: base)
  }

  func loadStudy(_ id: String) -> (StudyDocument, [UUID: Data])? {
    guard let base = folder.studyDir(id),
      let json = try? Data(contentsOf: base.appending(path: "document.json")),
      var document = try? JSONDecoder().decode(StudyDocument.self, from: json)
    else { return nil }
    // 폴더 이름이 곧 id다 — 저장이 다른 폴더로 가지 않게.
    document.id = id
    return (document, layerFiles(document.layers, in: base))
  }

  /// 원본은 담은 파일 바이트 그대로 둔다. 문서보다 먼저 써서, 문서가 가리키는 원본이 늘 먼저 있게.
  func writeStudyOriginal(_ data: Data, named fileName: String, for id: String) throws {
    guard let url = studyOriginalURL(fileName, for: id) else {
      throw CocoaError(.fileWriteInvalidFileName)
    }
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url, options: .atomic)
  }

  /// 문서에 적힌 원본 파일. 빈 그림이거나 파일이 없거나 이름이 폴더 밖을 가리키면 nil.
  func studyOriginal(_ study: StudyDocument) -> URL? {
    guard let name = study.originalFileName, let url = studyOriginalURL(name, for: study.id),
      exists(url)
    else { return nil }
    return url
  }

  private func studyOriginalURL(_ fileName: String, for id: String) -> URL? {
    guard StudyDocument.isValidOriginalFileName(fileName), let base = folder.studyDir(id) else {
      return nil
    }
    return base.appending(path: fileName)
  }

  func renameStudy(_ id: String, to name: String) throws {
    guard let base = folder.studyDir(id) else { return }
    let file = base.appending(path: "document.json")
    var study = try JSONDecoder().decode(StudyDocument.self, from: Data(contentsOf: file))
    study.name = name
    try JSONEncoder().encode(study).write(to: file, options: .atomic)
  }

  func deleteStudy(_ id: String) throws {
    guard let base = folder.studyDir(id), exists(base) else { return }
    try fm.removeItem(at: base)
  }

  // MARK: 그림 레이어 (명세 9단계)

  /// 그림 레이어들의 원본·펜슬 자리 PNG(읽기만 한다). 원본 파일이 없는 레이어는 빠진다 — 연 쪽이 보통 레이어로 다룬다.
  func loadPictures(_ ref: SketchRef, layers: [LayerInfo]) -> [UUID: (
    original: Data, pencil: Data?
  )] {
    guard let base = baseDir(ref) else { return [:] }
    let layerDir = base.appending(path: "layers", directoryHint: .isDirectory)
    var out: [UUID: (original: Data, pencil: Data?)] = [:]
    for layer in layers where layer.isPicture {
      guard
        let original = try? Data(
          contentsOf: layerDir.appending(path: PictureFiles.originalName(layer.id)))
      else { continue }
      let pencil = try? Data(
        contentsOf: layerDir.appending(path: PictureFiles.pencilName(layer.id)))
      out[layer.id] = (original, pencil)
    }
    return out
  }

  private func baseDir(_ ref: SketchRef) -> URL? {
    if case .study(let id) = ref { return folder.studyDir(id) }
    guard let (kind, id) = ref.legacy else { return nil }
    return legacyDir(kind, id)
  }

  // MARK: 예전 장면·미술의 밑깔림

  /// 문서가 정한 이름이라도 폴더 밖을 가리키지 않게 한 겹짜리 이름만 받는다. 밑깔림은 예전 장면·미술에만 있다.
  private func underlayURL(_ fileName: String, for ref: SketchRef) -> URL? {
    guard !fileName.isEmpty, !fileName.hasPrefix("."), !fileName.contains("/"),
      let (kind, id) = ref.legacy, kind == .scene || kind == .world,
      let base = legacyDir(kind, id)
    else { return nil }
    return base.appending(path: fileName)
  }

  func loadUnderlay(_ fileName: String, for ref: SketchRef) -> Data? {
    underlayURL(fileName, for: ref).flatMap { try? Data(contentsOf: $0) }
  }

  // MARK: 갤러리

  /// 책 안의 그림을 탭별로. 문서가 없는 id(만들다 실패한 것)는 건너뛴다. 레이어 그림은 읽지 않는다.
  func contents(of book: Book) -> BookContents {
    var contents = BookContents()
    let legacy: [(LegacyKind, [String])] = [
      (.sheet, book.characterIDs), (.world, book.worldIDs), (.design, book.designIDs),
      (.scene, book.storyIDs),
    ]
    for (kind, ids) in legacy {
      for id in ids {
        guard let base = legacyDir(kind, id),
          let json = try? Data(contentsOf: base.appending(path: "document.json")),
          let document = try? LegacyDocument(kind: kind, id: id, data: json)
        else { continue }
        let (w, h) = document.canvasSize
        contents.append(
          card(
            SketchRef(legacy: kind, id: id), name: document.name, base: base,
            aspect: Double(w) / Double(h)), to: kind.tab)
      }
    }
    for id in book.studyIDs {
      guard let base = folder.studyDir(id),
        let json = try? Data(contentsOf: base.appending(path: "document.json")),
        let study = try? JSONDecoder().decode(StudyDocument.self, from: json)
      else { continue }
      var entry = card(
        .study(id), name: study.name, base: base,
        aspect: Double(study.width) / Double(max(study.height, 1)))
      entry.isStudy = study.hasOriginal
      contents.append(entry, to: study.kind)
    }
    let recentFirst = { (a: SketchCard, b: SketchCard) in a.modified > b.modified }
    contents.characters.sort(by: recentFirst)
    contents.worlds.sort(by: recentFirst)
    contents.scenes.sort(by: recentFirst)
    contents.objects.sort(by: recentFirst)
    return contents
  }

  /// 썸네일이 생기기 전에 저장한 문서의 썸네일을 저장된 레이어 그림으로 한 번 만든다. 그림 파일은 읽기만 한다.
  func makeMissingThumbnail(_ ref: SketchRef) -> URL? {
    let base: URL
    let layers: [LayerInfo]
    let canvas: (width: Int, height: Int)
    var original: URL?
    if case .study(let id) = ref {
      guard let studyBase = folder.studyDir(id), let study = loadStudy(id)?.0 else { return nil }
      (base, layers, canvas) = (studyBase, study.layers, study.canvasSize)
      original = studyOriginal(study)
    } else {
      guard let document = loadLegacy(ref)?.0, let legacyBase = baseDir(ref) else { return nil }
      (base, layers, canvas) = (legacyBase, document.layers, document.canvasSize)
    }
    let drawing = Thumbnailer.drawing(layers: layers, in: base, canvas: canvas)
    let input = Thumbnailer.Input(drawing: drawing, canvas: canvas, original: original)
    guard let png = Thumbnailer.png(input) else { return nil }
    let url = base.appending(path: Thumbnail.fileName)
    do {
      try png.write(to: url, options: .atomic)
      return url
    } catch {
      return nil
    }
  }

  /// 썸네일이 있으면 그 크기(파일 머리만 읽는다)로, 없으면 문서 모양으로 자리를 잡는다.
  private func card(_ ref: SketchRef, name: String, base: URL, aspect fallback: Double)
    -> SketchCard
  {
    let url = base.appending(path: Thumbnail.fileName)
    let thumbnail = exists(url) ? url : nil
    var aspect = fallback
    if let thumbnail, let source = CGImageSourceCreateWithURL(thumbnail as CFURL, nil),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let w = properties[kCGImagePropertyPixelWidth] as? Double,
      let h = properties[kCGImagePropertyPixelHeight] as? Double, w > 0, h > 0
    {
      aspect = w / h
    }
    return SketchCard(
      ref: ref, name: name, modified: modified(base), thumbnail: thumbnail, aspect: aspect)
  }

  /// 마지막으로 저장한 때. 저장할 때마다 document.json을 새로 쓴다.
  private func modified(_ base: URL) -> Date {
    let attributes = try? fm.attributesOfItem(atPath: fsPath(base.appending(path: "document.json")))
    return attributes?[.modificationDate] as? Date ?? .distantPast
  }

  // MARK: 공통

  private func write(
    _ document: Data, layers: [UUID: [UInt8]], pictures: [UUID: PictureFiles],
    keep: [LayerInfo], width: Int, height: Int, thumbnail: Thumbnailer.Input?, in base: URL
  ) throws {
    let layerDir = base.appending(path: "layers", directoryHint: .isDirectory)
    try fm.createDirectory(at: layerDir, withIntermediateDirectories: true)
    for (id, rgba) in layers {
      // 다른 크기 문서의 픽셀이 섞여 들어오면 그림이 깨진 채 저장되므로 쓰지 않는다.
      guard rgba.count == width * height * 4,
        let data = PNG.encode(rgba: rgba, width: width, height: height)
      else { continue }
      try data.write(to: layerDir.appending(path: "\(id.uuidString).png"), options: .atomic)
    }
    // 그림 레이어의 원본·펜슬 자리도 문서보다 먼저 쓴다 — 문서가 가리키는 파일이 늘 먼저 있게.
    for (id, files) in pictures {
      let (w, h) = (files.rect.width, files.rect.height)
      guard files.rect.fits(canvasWidth: width, canvasHeight: height) else { continue }
      if let rgba = files.original, rgba.count == w * h * 4,
        let data = PNG.encode(rgba: rgba, width: w, height: h)
      {
        try data.write(
          to: layerDir.appending(path: PictureFiles.originalName(id)), options: .atomic)
      }
      if let gray = files.pencil, gray.count == w * h,
        let data = PNG.encodeGray(gray, width: w, height: h)
      {
        try data.write(to: layerDir.appending(path: PictureFiles.pencilName(id)), options: .atomic)
      }
    }
    try document.write(to: base.appending(path: "document.json"), options: .atomic)
    // 목록에서 빠진 레이어 그림은 새 document.json이 써진 뒤에만 지운다 — 그 전에 실패하면 옛 문서가 그 그림을 아직 가리킨다.
    var names = Set(keep.map { "\($0.id.uuidString).png" })
    for layer in keep where layer.isPicture {
      names.insert(PictureFiles.originalName(layer.id))
      names.insert(PictureFiles.pencilName(layer.id))
    }
    for name in (try? fm.contentsOfDirectory(atPath: fsPath(layerDir))) ?? []
    where !names.contains(name) {
      try? fm.removeItem(at: layerDir.appending(path: name))
    }
    // 썸네일은 갤러리 미리보기일 뿐이라, 만들지 못해도 저장은 실패로 치지 않는다.
    if let thumbnail, let png = Thumbnailer.png(thumbnail) {
      try? png.write(to: base.appending(path: Thumbnail.fileName), options: .atomic)
    }
  }

  private func layerFiles(_ layers: [LayerInfo], in base: URL) -> [UUID: Data] {
    var files: [UUID: Data] = [:]
    for layer in layers {
      let url = base.appending(path: "layers/\(layer.id.uuidString).png")
      if let data = try? Data(contentsOf: url) { files[layer.id] = data }
    }
    return files
  }

  // MARK: 브러시

  func loadBrushes() -> [Brush]? {
    guard let data = try? Data(contentsOf: brushesFile) else { return nil }
    return try? JSONDecoder().decode([Brush].self, from: data)
  }

  func saveBrushes(_ brushes: [Brush]) throws {
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    try JSONEncoder().encode(brushes).write(to: brushesFile, options: .atomic)
  }

  func saveTip(alpha: [UInt8], size: Int) throws -> String {
    try fm.createDirectory(at: tipsDir, withIntermediateDirectories: true)
    let name = "\(UUID().uuidString).raw"
    try Data(alpha).write(to: tipsDir.appending(path: name), options: .atomic)
    return name
  }

  func loadTip(_ name: String) -> [UInt8]? {
    (try? Data(contentsOf: tipsDir.appending(path: name))).map { [UInt8]($0) }
  }

  #if DEBUG
    /// 저장된 레이어 PNG 그대로(저장이 되돌리기를 따라갔는지 파일로 확인하려고).
    func savedLayerPNG(study id: String, layerID: UUID) -> Data? {
      guard let base = folder.studyDir(id) else { return nil }
      return try? Data(contentsOf: base.appending(path: "layers/\(layerID.uuidString).png"))
    }

    func savedStudy(_ id: String) -> StudyDocument? { loadStudy(id)?.0 }

    /// 저장된 문서 파일 그대로(예전 값이 남았는지 보려고).
    func savedDocumentJSON(_ ref: SketchRef) -> Data? {
      baseDir(ref).flatMap { try? Data(contentsOf: $0.appending(path: "document.json")) }
    }
  #endif
}
