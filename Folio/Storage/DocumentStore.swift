import FolioCore
import Foundation
import ImageIO

/// 갤러리에서 여는 스케치 하나를 가리킨다. id는 종류마다 앱 전체에서 하나라 책 없이도 가리킬 수 있다.
nonisolated enum SketchRef: Hashable, Sendable {
  case character(String)
  /// 장면 스케치(장면). 캐릭터와 떨어져 `Stories/<id>/`에 있다.
  case scene(String)
  case world(String)
  /// 물건 설정(옛 메카·소품 설정, `Designs/<id>/`).
  case design(String)
  /// 모작 문서(명세 11단계, `Studies/<id>/`).
  case study(String)
}

/// 갤러리 카드 하나. 썸네일 파일만 가리키고, 레이어 그림은 읽지 않는다.
nonisolated struct SketchCard: Identifiable, Hashable, Sendable {
  var ref: SketchRef
  var name: String
  /// 이름 아래 작은 글씨. 스케치 종류끼리는 묶지 않으므로 장면 카드에 캐릭터 이름을 적지 않는다.
  var detail: String? = nil
  var modified: Date
  var thumbnail: URL?
  /// 가로 ÷ 세로. 썸네일을 읽기 전에 갤러리 자리를 잡으려고 미리 안다.
  var aspect: Double
  /// 물건 설정의 분류와 놓이는 곳(그 책에 있는 미술 설정만). 다른 스케치는 nil · 빈 목록.
  var category: ObjectCategory? = nil
  var placeIDs: [String] = []

  var id: SketchRef { ref }

  /// 모작 카드 — 카드에 작은 「모작」 표시가 붙는다.
  var isStudy: Bool {
    if case .study = ref { return true }
    return false
  }
}

/// 책 하나에 담긴 스케치들, 탭별로 최근 고친 것이 먼저. 모작 문서는 문서에 적힌 탭에 함께 놓인다.
nonisolated struct BookContents: Sendable, Equatable {
  var characters: [SketchCard] = []
  var worlds: [SketchCard] = []
  var scenes: [SketchCard] = []
  /// 물건 설정. 분류별 묶음은 화면이 짓는다(`objectGroups`).
  var objects: [SketchCard] = []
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

/// 앱 안 저장소(배치는 `LibraryFolder`). 그리고 Documents/brushes.json · BrushTips/ · proportionPresets.json.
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
  private var presetsFile: URL { root.appending(path: "proportionPresets.json") }

  private func fsPath(_ url: URL) -> String { LibraryFolder.fsPath(url) }

  private func dir(_ id: String) -> URL { folder.characterDir(id) }

  private func exists(_ url: URL) -> Bool { fm.fileExists(atPath: fsPath(url)) }

  // MARK: 서재

  func loadLibrary() throws -> (Library, LibraryFolder.LoadOutcome) {
    try folder.loadLibrary()
  }

  func saveLibrary(_ library: Library) throws {
    try folder.saveLibrary(library)
  }

  func characterIDs() -> [String] { folder.characterIDs() }

  func characterExists(_ id: String) -> Bool {
    CharacterDocument.isValidID(id) && exists(dir(id).appending(path: "document.json"))
  }

  // MARK: 설정화

  /// `layers`에는 바뀐 레이어만 넣는다. 문서에 없는 레이어 파일은 지운다.
  func save(
    _ document: CharacterDocument, layers: [UUID: [UInt8]], pictures: [UUID: PictureFiles] = [:],
    thumbnail: Thumbnailer.Input? = nil
  ) throws {
    guard CharacterDocument.isValidID(document.id) else {
      throw CocoaError(.fileWriteInvalidFileName)
    }
    try write(
      document, layers: layers, pictures: pictures, keep: document.layers,
      width: Format.canvasWidth, height: Format.canvasHeight, thumbnail: thumbnail,
      in: dir(document.id))
  }

  func load(_ id: String) -> (CharacterDocument, [UUID: Data])? {
    guard CharacterDocument.isValidID(id),
      var loaded = read(CharacterDocument.self, in: dir(id))
    else { return nil }
    // 폴더 이름이 곧 id다 — 이름을 바꾸다 문서 안의 id를 고치지 못했어도 저장이 옛 폴더로 가지 않게.
    loaded.0.id = id
    return loaded
  }

  /// 캐릭터 이름(= id, 교환 폴더 안의 캐릭터 폴더 이름)을 바꾼다. 폴더를 통째로 옮기므로 그림 파일은 다시 쓰지 않는다.
  func renameCharacter(_ old: String, to new: String) throws {
    guard CharacterDocument.isValidID(old), CharacterDocument.isValidID(new), old != new else {
      throw CocoaError(.fileWriteInvalidFileName)
    }
    guard !exists(dir(new)) else { throw CocoaError(.fileWriteFileExists) }
    try fm.moveItem(at: dir(old), to: dir(new))
    // 문서 안의 id는 읽을 때 폴더 이름으로 맞추므로, 여기서 고치지 못해도 그림은 그대로 열린다.
    if var document = read(CharacterDocument.self, in: dir(new))?.0 {
      document.id = new
      try? writeJSON(document, to: dir(new))
    }
  }

  func deleteCharacter(_ id: String) throws {
    guard CharacterDocument.isValidID(id) else { return }
    let base = dir(id)
    if exists(base) { try fm.removeItem(at: base) }
  }

  // MARK: 장면 (장면 스케치)

  func saveScene(
    _ scene: SceneDocument, layers: [UUID: [UInt8]], pictures: [UUID: PictureFiles] = [:],
    thumbnail: Thumbnailer.Input? = nil
  ) throws {
    guard let base = folder.storyDir(scene.id) else { throw CocoaError(.fileWriteInvalidFileName) }
    let size = scene.canvasSize
    try write(
      scene, layers: layers, pictures: pictures, keep: scene.layers, width: size.width,
      height: size.height, thumbnail: thumbnail, in: base)
  }

  func loadScene(_ id: String) -> (SceneDocument, [UUID: Data])? {
    guard let base = folder.storyDir(id), var loaded = read(SceneDocument.self, in: base) else {
      return nil
    }
    // 폴더 이름이 곧 id다 — 저장이 다른 폴더로 가지 않게.
    loaded.0.id = id
    return loaded
  }

  /// 열려 있지 않은 장면의 이름만 바꾼다(그림 파일은 건드리지 않는다).
  func renameScene(_ id: String, to name: String) throws {
    guard let base = folder.storyDir(id) else { return }
    let file = base.appending(path: "document.json")
    var scene = try JSONDecoder().decode(SceneDocument.self, from: Data(contentsOf: file))
    scene.name = name
    try writeJSON(scene, to: base)
  }

  func deleteScene(_ id: String) throws {
    guard let base = folder.storyDir(id), exists(base) else { return }
    try fm.removeItem(at: base)
  }

  // MARK: 미술 설정 (옛 세계관 스케치)

  func saveWorld(
    _ world: WorldDocument, layers: [UUID: [UInt8]], pictures: [UUID: PictureFiles] = [:],
    thumbnail: Thumbnailer.Input? = nil
  ) throws {
    guard let base = folder.worldDir(world.id) else { throw CocoaError(.fileWriteInvalidFileName) }
    let size = world.canvasSize
    try write(
      world, layers: layers, pictures: pictures, keep: world.layers, width: size.width,
      height: size.height, thumbnail: thumbnail, in: base)
  }

  func loadWorld(_ id: String) -> (WorldDocument, [UUID: Data])? {
    guard let base = folder.worldDir(id) else { return nil }
    return read(WorldDocument.self, in: base)
  }

  func renameWorld(_ id: String, to name: String) throws {
    guard let base = folder.worldDir(id) else { return }
    let file = base.appending(path: "document.json")
    var world = try JSONDecoder().decode(WorldDocument.self, from: Data(contentsOf: file))
    world.name = name
    try writeJSON(world, to: base)
  }

  func deleteWorld(_ id: String) throws {
    guard let base = folder.worldDir(id), exists(base) else { return }
    try fm.removeItem(at: base)
  }

  // MARK: 물건 설정 (명세 8단계)

  func saveDesign(
    _ design: DesignDocument, layers: [UUID: [UInt8]], pictures: [UUID: PictureFiles] = [:],
    thumbnail: Thumbnailer.Input? = nil
  ) throws {
    guard let base = folder.designDir(design.id) else {
      throw CocoaError(.fileWriteInvalidFileName)
    }
    try write(
      design, layers: layers, pictures: pictures, keep: design.layers,
      width: Format.canvasWidth, height: Format.canvasHeight, thumbnail: thumbnail, in: base)
  }

  func loadDesign(_ id: String) -> (DesignDocument, [UUID: Data])? {
    guard let base = folder.designDir(id), var loaded = read(DesignDocument.self, in: base) else {
      return nil
    }
    // 폴더 이름이 곧 id다 — 저장이 다른 폴더로 가지 않게.
    loaded.0.id = id
    return loaded
  }

  func renameDesign(_ id: String, to name: String) throws {
    guard let base = folder.designDir(id) else { return }
    let file = base.appending(path: "document.json")
    var design = try JSONDecoder().decode(DesignDocument.self, from: Data(contentsOf: file))
    design.name = name
    try writeJSON(design, to: base)
  }

  func deleteDesign(_ id: String) throws {
    guard let base = folder.designDir(id), exists(base) else { return }
    try fm.removeItem(at: base)
  }

  // MARK: 모작 문서 (명세 11단계)

  func saveStudy(
    _ study: StudyDocument, layers: [UUID: [UInt8]], pictures: [UUID: PictureFiles] = [:],
    thumbnail: Thumbnailer.Input? = nil
  ) throws {
    guard let base = folder.studyDir(study.id) else { throw CocoaError(.fileWriteInvalidFileName) }
    try write(
      study, layers: layers, pictures: pictures, keep: study.layers, width: study.width,
      height: study.height, thumbnail: thumbnail, in: base)
  }

  func loadStudy(_ id: String) -> (StudyDocument, [UUID: Data])? {
    guard let base = folder.studyDir(id), var loaded = read(StudyDocument.self, in: base) else {
      return nil
    }
    // 폴더 이름이 곧 id다 — 저장이 다른 폴더로 가지 않게.
    loaded.0.id = id
    return loaded
  }

  /// 원본은 담은 파일 바이트 그대로 둔다. 문서보다 먼저 써서, 문서가 가리키는 원본이 늘 먼저 있게.
  func writeStudyOriginal(_ data: Data, named fileName: String, for id: String) throws {
    guard let url = studyOriginalURL(fileName, for: id) else {
      throw CocoaError(.fileWriteInvalidFileName)
    }
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url, options: .atomic)
  }

  /// 문서에 적힌 원본 파일. 없거나 이름이 폴더 밖을 가리키면 nil.
  func studyOriginal(_ study: StudyDocument) -> URL? {
    guard let url = studyOriginalURL(study.originalFileName, for: study.id), exists(url) else {
      return nil
    }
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
    try writeJSON(study, to: base)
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
    switch ref {
    case .character(let id): CharacterDocument.isValidID(id) ? dir(id) : nil
    case .scene(let id): folder.storyDir(id)
    case .world(let id): folder.worldDir(id)
    case .design(let id): folder.designDir(id)
    case .study(let id): folder.studyDir(id)
    }
  }

  // MARK: 밑깔림 (명세 6단계)

  /// 장면·미술 설정 문서 폴더. 설정화·물건 설정에는 밑깔림이 없다(모작 문서의 원본은 밑깔림이 아니다).
  private func documentDir(_ ref: SketchRef) -> URL? {
    switch ref {
    case .character, .design, .study: nil
    case .scene(let id): folder.storyDir(id)
    case .world(let id): folder.worldDir(id)
    }
  }

  /// 문서가 정한 이름이라도 폴더 밖을 가리키지 않게 한 겹짜리 이름만 받는다.
  private func underlayURL(_ fileName: String, for ref: SketchRef) -> URL? {
    guard !fileName.isEmpty, !fileName.hasPrefix("."), !fileName.contains("/"),
      let base = documentDir(ref)
    else { return nil }
    return base.appending(path: fileName)
  }

  /// 문서를 저장하기 전에 쓴다 — 문서가 가리키는 그림 파일이 늘 먼저 있게.
  func writeUnderlay(_ data: Data, named fileName: String, for ref: SketchRef) throws {
    guard let url = underlayURL(fileName, for: ref) else {
      throw CocoaError(.fileWriteInvalidFileName)
    }
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url, options: .atomic)
  }

  func loadUnderlay(_ fileName: String, for ref: SketchRef) -> Data? {
    underlayURL(fileName, for: ref).flatMap { try? Data(contentsOf: $0) }
  }

  // MARK: 갤러리

  /// 책 안의 스케치를 탭별로. 문서가 없는 id(만들다 실패한 것)는 건너뛴다. 레이어 그림은 읽지 않는다.
  func contents(of book: Book) -> BookContents {
    var contents = BookContents()
    for id in book.characterIDs where characterExists(id) {
      let front = Thumbnail.sheetRect(painted: [])
      contents.characters.append(
        card(.character(id), name: id, base: dir(id), aspect: front.width / front.height))
    }
    for id in book.worldIDs {
      guard let base = folder.worldDir(id),
        let json = try? Data(contentsOf: base.appending(path: "document.json")),
        let world = try? JSONDecoder().decode(WorldDocument.self, from: json)
      else { continue }
      let (w, h) = world.canvasSize
      contents.worlds.append(
        card(.world(id), name: world.name, base: base, aspect: Double(w) / Double(h)))
    }
    for id in book.storyIDs {
      guard let base = folder.storyDir(id),
        let json = try? Data(contentsOf: base.appending(path: "document.json")),
        let scene = try? JSONDecoder().decode(SceneDocument.self, from: json)
      else { continue }
      let (w, h) = scene.canvasSize
      contents.scenes.append(
        card(.scene(id), name: scene.name, base: base, aspect: Double(w) / Double(h)))
    }
    for id in book.designIDs {
      guard let base = folder.designDir(id),
        let json = try? Data(contentsOf: base.appending(path: "document.json")),
        let design = try? JSONDecoder().decode(DesignDocument.self, from: json)
      else { continue }
      // 설정화처럼 그린 칸만 썸네일에 담으므로, 썸네일이 없을 때는 정면 칸 모양으로 자리를 잡는다.
      let front = Thumbnail.sheetRect(painted: [])
      var entry = card(
        .design(id), name: design.name, base: base, aspect: front.width / front.height)
      entry.detail = DesignSize.label(design.size)
      entry.category = design.category
      entry.placeIDs = design.placeIDs(in: book.worldIDs)
      contents.objects.append(entry)
    }
    for id in book.studyIDs {
      guard let base = folder.studyDir(id),
        let json = try? Data(contentsOf: base.appending(path: "document.json")),
        let study = try? JSONDecoder().decode(StudyDocument.self, from: json)
      else { continue }
      let entry = card(
        .study(id), name: study.name, base: base,
        aspect: Double(study.width) / Double(max(study.height, 1)))
      switch study.kind {
      case .character: contents.characters.append(entry)
      case .world: contents.worlds.append(entry)
      case .object: contents.objects.append(entry)
      case .story: contents.scenes.append(entry)
      }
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
    let guide: Thumbnailer.Guide
    switch ref {
    case .character(let id):
      guard let document = load(id)?.0 else { return nil }
      (base, layers, guide) = (dir(id), document.layers, .sheet(document.proportions))
    case .scene(let id):
      guard let sceneBase = folder.storyDir(id), let scene = loadScene(id)?.0 else { return nil }
      let sceneGuide: Thumbnailer.Guide =
        scene.isTracing
        ? .tracingScene(scene.settings) : .scene(scene.settings, scene.proportions)
      (base, layers, guide) = (sceneBase, scene.layers, sceneGuide)
    case .world(let id):
      guard let worldBase = folder.worldDir(id), let world = loadWorld(id)?.0 else { return nil }
      (base, layers, guide) = (worldBase, world.layers, .world(world))
    case .design(let id):
      guard let designBase = folder.designDir(id), let design = loadDesign(id)?.0 else {
        return nil
      }
      (base, layers, guide) = (designBase, design.layers, .design(design))
    case .study(let id):
      guard let studyBase = folder.studyDir(id), let study = loadStudy(id)?.0 else { return nil }
      (base, layers, guide) = (
        studyBase, study.layers, .study(study, original: studyOriginal(study))
      )
    }
    let drawing = Thumbnailer.drawing(layers: layers, in: base, guide: guide)
    guard let png = Thumbnailer.png(Thumbnailer.Input(drawing: drawing, guide: guide)) else {
      return nil
    }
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
    _ document: some Encodable, layers: [UUID: [UInt8]], pictures: [UUID: PictureFiles],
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
    try writeJSON(document, to: base)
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

  private func writeJSON(_ document: some Encodable, to base: URL) throws {
    let json = try JSONEncoder().encode(document)
    try json.write(to: base.appending(path: "document.json"), options: .atomic)
  }

  private func read<D: LayeredDocument & Decodable>(_ type: D.Type, in base: URL) -> (
    D, [UUID: Data]
  )? {
    guard let json = try? Data(contentsOf: base.appending(path: "document.json")),
      let document = try? JSONDecoder().decode(D.self, from: json)
    else { return nil }
    var layers: [UUID: Data] = [:]
    for layer in document.layers {
      let url = base.appending(path: "layers/\(layer.id.uuidString).png")
      if let data = try? Data(contentsOf: url) { layers[layer.id] = data }
    }
    return (document, layers)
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

  // MARK: 비율 프리셋 (앱 안 저장, 약속 아님)

  func loadPresets() -> PresetLibrary? {
    guard let data = try? Data(contentsOf: presetsFile) else { return nil }
    return try? JSONDecoder().decode(PresetLibrary.self, from: data)
  }

  func savePresets(_ library: PresetLibrary) throws {
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    try JSONEncoder().encode(library).write(to: presetsFile, options: .atomic)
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
    func savedLayerPNG(characterID: String, layerID: UUID) -> Data? {
      try? Data(contentsOf: dir(characterID).appending(path: "layers/\(layerID.uuidString).png"))
    }

    func savedDocument(_ id: String) -> CharacterDocument? {
      guard let json = try? Data(contentsOf: dir(id).appending(path: "document.json")) else {
        return nil
      }
      return try? JSONDecoder().decode(CharacterDocument.self, from: json)
    }
  #endif
}
