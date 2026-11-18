import Foundation
import SketchCore

/// 앱 안 저장소: Documents/Characters/<id>/document.json · layers/<레이어 id>.png, Documents/brushes.json · BrushTips/.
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

  private func dir(_ id: String) -> URL {
    charactersDir.appending(path: id, directoryHint: .isDirectory)
  }

  func characterIDs() -> [String] {
    let items = (try? fm.contentsOfDirectory(atPath: charactersDir.path())) ?? []
    return items.filter { fm.fileExists(atPath: dir($0).appending(path: "document.json").path()) }
      .sorted()
  }

  /// `layers`에는 바뀐 레이어만 넣는다. 문서에 없는 레이어 파일은 지운다.
  func save(_ document: CharacterDocument, layers: [UUID: [UInt8]]) throws {
    let base = dir(document.id)
    let layerDir = base.appending(path: "layers", directoryHint: .isDirectory)
    try fm.createDirectory(at: layerDir, withIntermediateDirectories: true)
    for (id, rgba) in layers {
      guard
        let data = PNG.encode(rgba: rgba, width: Format.canvasWidth, height: Format.canvasHeight)
      else { continue }
      try data.write(to: layerDir.appending(path: "\(id.uuidString).png"), options: .atomic)
    }
    let keep = Set(document.layers.map { "\($0.id.uuidString).png" })
    for name in (try? fm.contentsOfDirectory(atPath: layerDir.path())) ?? []
    where !keep.contains(name) {
      try? fm.removeItem(at: layerDir.appending(path: name))
    }
    let json = try JSONEncoder().encode(document)
    try json.write(to: base.appending(path: "document.json"), options: .atomic)
  }

  func load(_ id: String) -> (CharacterDocument, [UUID: Data])? {
    let base = dir(id)
    guard let json = try? Data(contentsOf: base.appending(path: "document.json")),
      let document = try? JSONDecoder().decode(CharacterDocument.self, from: json)
    else { return nil }
    var layers: [UUID: Data] = [:]
    for layer in document.layers {
      let url = base.appending(path: "layers/\(layer.id.uuidString).png")
      if let data = try? Data(contentsOf: url) { layers[layer.id] = data }
    }
    return (document, layers)
  }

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
}
