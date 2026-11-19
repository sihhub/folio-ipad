import FolioCore
import Foundation

/// 앱 안 저장소: Documents/Characters/<id>/document.json · layers/<레이어 id>.png,
/// 장면은 Characters/<id>/scenes/<장면 id>/document.json · layers/<레이어 id>.png,
/// 그리고 Documents/brushes.json · BrushTips/ · proportionPresets.json.
/// 저장은 이 actor 하나로만 해서 같은 파일을 동시에 쓰지 않는다.
actor DocumentStore {
  private let root: URL
  private let fm = FileManager.default

  init(root: URL = URL.documentsDirectory) {
    self.root = root
  }

  private var charactersDir: URL { root.appending(path: "Characters", directoryHint: .isDirectory) }
  private var tipsDir: URL { root.appending(path: "BrushTips", directoryHint: .isDirectory) }
  private var brushesFile: URL { root.appending(path: "brushes.json") }
  private var presetsFile: URL { root.appending(path: "proportionPresets.json") }

  /// `URL.path()`는 기본으로 퍼센트 인코딩해서, 그대로 넘기면 FileManager가 한글 이름 폴더를 찾지 못한다.
  private func fsPath(_ url: URL) -> String { url.path(percentEncoded: false) }

  private func dir(_ id: String) -> URL {
    charactersDir.appending(path: id, directoryHint: .isDirectory)
  }

  private func scenesDir(_ characterID: String) -> URL {
    dir(characterID).appending(path: "scenes", directoryHint: .isDirectory)
  }

  /// 둘 다 사용자 입력에서 온 이름이라, 캐릭터 폴더 밖으로 나가는 경로가 되지 않게 먼저 확인한다.
  private func sceneDir(_ characterID: String, _ sceneID: String) -> URL? {
    guard CharacterDocument.isValidID(characterID), SceneDocument.isValidID(sceneID) else {
      return nil
    }
    return scenesDir(characterID).appending(path: sceneID, directoryHint: .isDirectory)
  }

  func characterIDs() -> [String] {
    let items = (try? fm.contentsOfDirectory(atPath: fsPath(charactersDir))) ?? []
    return items.filter { fm.fileExists(atPath: fsPath(dir($0).appending(path: "document.json"))) }
      .sorted()
  }

  // MARK: 설정화

  /// `layers`에는 바뀐 레이어만 넣는다. 문서에 없는 레이어 파일은 지운다.
  func save(_ document: CharacterDocument, layers: [UUID: [UInt8]]) throws {
    try write(
      document, layers: layers, keep: document.layers, width: Format.canvasWidth,
      height: Format.canvasHeight, in: dir(document.id))
  }

  func load(_ id: String) -> (CharacterDocument, [UUID: Data])? {
    read(CharacterDocument.self, in: dir(id))
  }

  // MARK: 장면

  /// 그 캐릭터의 장면들, 이름 순.
  func scenes(characterID: String) -> [SceneDocument] {
    guard CharacterDocument.isValidID(characterID) else { return [] }
    let base = scenesDir(characterID)
    let items = (try? fm.contentsOfDirectory(atPath: fsPath(base))) ?? []
    return items.compactMap { id -> SceneDocument? in
      guard SceneDocument.isValidID(id),
        let json = try? Data(contentsOf: base.appending(path: "\(id)/document.json")),
        let scene = try? JSONDecoder().decode(SceneDocument.self, from: json), scene.id == id
      else { return nil }
      return scene
    }
    .sorted {
      switch $0.name.localizedStandardCompare($1.name) {
      case .orderedAscending: true
      case .orderedDescending: false
      case .orderedSame: $0.id < $1.id
      }
    }
  }

  func saveScene(_ scene: SceneDocument, layers: [UUID: [UInt8]]) throws {
    guard let base = sceneDir(scene.characterID, scene.id) else {
      throw CocoaError(.fileWriteInvalidFileName)
    }
    let size = scene.canvasSize
    try write(
      scene, layers: layers, keep: scene.layers, width: size.width, height: size.height, in: base)
  }

  func loadScene(characterID: String, id: String) -> (SceneDocument, [UUID: Data])? {
    guard let base = sceneDir(characterID, id) else { return nil }
    return read(SceneDocument.self, in: base)
  }

  /// 열려 있지 않은 장면의 이름만 바꾼다(그림 파일은 건드리지 않는다).
  func renameScene(characterID: String, id: String, to name: String) throws {
    guard let base = sceneDir(characterID, id) else { return }
    let file = base.appending(path: "document.json")
    var scene = try JSONDecoder().decode(SceneDocument.self, from: Data(contentsOf: file))
    scene.name = name
    try JSONEncoder().encode(scene).write(to: file, options: .atomic)
  }

  func deleteScene(characterID: String, id: String) throws {
    guard let base = sceneDir(characterID, id) else { return }
    try fm.removeItem(at: base)
  }

  // MARK: 공통

  private func write(
    _ document: some Encodable, layers: [UUID: [UInt8]], keep: [LayerInfo], width: Int, height: Int,
    in base: URL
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
    let json = try JSONEncoder().encode(document)
    try json.write(to: base.appending(path: "document.json"), options: .atomic)
    // 목록에서 빠진 레이어 그림은 새 document.json이 써진 뒤에만 지운다 — 그 전에 실패하면 옛 문서가 그 그림을 아직 가리킨다.
    let names = Set(keep.map { "\($0.id.uuidString).png" })
    for name in (try? fm.contentsOfDirectory(atPath: fsPath(layerDir))) ?? []
    where !names.contains(name) {
      try? fm.removeItem(at: layerDir.appending(path: name))
    }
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
    /// 시연을 늘 같은 빈 문서에서 시작하려고 쓴다.
    func deleteCharacter(_ id: String) throws {
      guard CharacterDocument.isValidID(id) else { return }
      let base = dir(id)
      if fm.fileExists(atPath: fsPath(base)) { try fm.removeItem(at: base) }
    }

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
