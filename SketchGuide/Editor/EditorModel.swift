import Observation
import SketchCore
import SwiftUI
import UIKit

enum Tool: String, CaseIterable, Identifiable {
  case brush, eraser
  var id: Self { self }
  var label: String { self == .brush ? "브러시" : "지우개" }
}

@Observable
final class EditorModel {
  let renderer: Renderer
  @ObservationIgnored let store = DocumentStore()

  private(set) var document: CharacterDocument
  private(set) var brushes: [Brush] = Brush.presets
  private(set) var brushID: UUID = Brush.presets[0].id
  var tool: Tool = .brush
  var color: Color = .black
  var fingerDrawing: Bool {
    didSet { UserDefaults.standard.set(fingerDrawing, forKey: "fingerDrawing") }
  }
  private(set) var canUndo = false
  private(set) var canRedo = false
  private(set) var characterIDs: [String] = []
  private(set) var isExporting = false
  var message: String?
  var needsExchangeFolder = false

  @ObservationIgnored weak var canvasView: CanvasMTKView?
  @ObservationIgnored private var dirtyLayers: Set<UUID> = []
  @ObservationIgnored private var documentDirty = false
  @ObservationIgnored private var saveTask: Task<Void, Never>?
  @ObservationIgnored private var brushSaveTask: Task<Void, Never>?

  init(renderer: Renderer) {
    self.renderer = renderer
    fingerDrawing = UserDefaults.standard.bool(forKey: "fingerDrawing")
    document = .new(id: UserDefaults.standard.string(forKey: "characterID") ?? "캐릭터1")
  }

  func load() async {
    brushes = await store.loadBrushes() ?? Brush.presets
    let saved = UserDefaults.standard.string(forKey: "brushID").flatMap(UUID.init(uuidString:))
    brushID = brushes.first { $0.id == saved }?.id ?? brushes[0].id
    await updateTip()
    await open(document.id)
    characterIDs = await store.characterIDs()
  }

  var scene: Renderer.Scene {
    Renderer.Scene(
      layers: document.layers, guideVisible: document.guideVisible,
      guideOpacity: document.guideOpacity)
  }

  var activeLayer: LayerInfo? { document.layers.first { $0.id == document.activeLayerID } }

  private func redraw() { canvasView?.setNeedsDisplay() }

  // MARK: 캐릭터

  private func open(_ id: String) async {
    renderer.removeAllLayers()
    dirtyLayers.removeAll()
    if let loaded = await store.load(id) {
      document = loaded.0
      for layer in document.layers {
        try? renderer.setLayer(layer.id, image: loaded.1[layer.id].flatMap(PNG.decode))
      }
      documentDirty = false
    } else {
      document = .new(id: id)
      for layer in document.layers { try? renderer.setLayer(layer.id, image: nil) }
      documentDirty = true
    }
    UserDefaults.standard.set(id, forKey: "characterID")
    refreshGuide()
    refreshUndo()
    redraw()
  }

  /// 잘못된 이름이면 그 까닭을 돌려준다.
  func newCharacter(_ id: String) async -> String? {
    guard CharacterDocument.isValidID(id) else {
      return "이름은 비워 둘 수 없고, 앞뒤 공백·/ : \\ 를 쓸 수 없습니다"
    }
    guard !characterIDs.contains(id), id != document.id else { return "이미 있는 캐릭터입니다" }
    await saveNow()
    await open(id)
    await saveNow()
    return nil
  }

  func switchCharacter(_ id: String) async {
    guard id != document.id else { return }
    await saveNow()
    await open(id)
  }

  // MARK: 기초선

  func setHeads(_ heads: Double) {
    document.heads = heads
    refreshGuide()
    documentChanged()
  }

  func setGuideVisible(_ visible: Bool) {
    document.guideVisible = visible
    documentChanged()
  }

  private func refreshGuide() {
    try? renderer.setGuide(rgba: GuideImage.render(heads: document.heads))
  }

  // MARK: 획

  func beginStroke() -> Bool {
    guard let layer = activeLayer else { return false }
    guard layer.isVisible else {
      message = "숨긴 레이어에는 그릴 수 없습니다"
      return false
    }
    renderer.beginStroke(
      layerID: layer.id,
      style: StrokeStyle(
        color: rgba(color), opacity: Float(currentBrush.opacity), erase: tool == .eraser))
    return true
  }

  func endStroke(bounds: CGRect) {
    renderer.endStroke(bounds: bounds)
    dirtyLayers.insert(document.activeLayerID)
    refreshUndo()
    scheduleSave()
  }

  func cancelStroke() {
    renderer.cancelStroke()
    redraw()
  }

  func undo() {
    if let id = renderer.undo() { dirtyLayers.insert(id) }
    afterHistoryChange()
  }

  func redo() {
    if let id = renderer.redo() { dirtyLayers.insert(id) }
    afterHistoryChange()
  }

  private func afterHistoryChange() {
    refreshUndo()
    redraw()
    scheduleSave()
  }

  private func refreshUndo() {
    canUndo = renderer.canUndo
    canRedo = renderer.canRedo
  }

  private func rgba(_ color: Color) -> SIMD4<Float> {
    var r: CGFloat = 0
    var g: CGFloat = 0
    var b: CGFloat = 0
    var a: CGFloat = 0
    UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
    let clamp = { (v: CGFloat) in Float(min(max(v, 0), 1)) }
    return SIMD4(clamp(r), clamp(g), clamp(b), 1)
  }

  // MARK: 레이어

  func addLayer() {
    let layer = document.addLayer()
    try? renderer.setLayer(layer.id, image: nil)
    dirtyLayers.insert(layer.id)
    documentChanged()
  }

  func deleteLayer(_ id: UUID) {
    guard document.removeLayer(id) else { return }
    renderer.removeLayer(id)
    dirtyLayers.remove(id)
    refreshUndo()
    documentChanged()
  }

  func moveLayer(_ id: UUID, by offset: Int) {
    document.moveLayer(id, by: offset)
    documentChanged()
  }

  func selectLayer(_ id: UUID) {
    document.activeLayerID = id
    documentChanged()
  }

  func updateLayer(_ id: UUID, _ change: (inout LayerInfo) -> Void) {
    guard let i = document.layers.firstIndex(where: { $0.id == id }) else { return }
    change(&document.layers[i])
    documentChanged()
  }

  private func documentChanged() {
    documentDirty = true
    redraw()
    scheduleSave()
  }

  // MARK: 브러시

  var currentBrush: Brush {
    get { brushes.first { $0.id == brushID } ?? brushes[0] }
    set {
      guard let i = brushes.firstIndex(where: { $0.id == newValue.id }) else { return }
      let tipChanged = brushes[i].tip != newValue.tip || brushes[i].hardness != newValue.hardness
      brushes[i] = newValue
      saveBrushesSoon()
      if tipChanged { Task { await updateTip() } }
    }
  }

  func selectBrush(_ id: UUID) {
    brushID = id
    UserDefaults.standard.set(id.uuidString, forKey: "brushID")
    Task { await updateTip() }
  }

  func addBrush() {
    var copy = currentBrush
    copy.id = UUID()
    copy.name = "\(copy.name) 복사"
    brushes.append(copy)
    saveBrushesSoon()
    selectBrush(copy.id)
  }

  func deleteBrush(_ id: UUID) {
    guard brushes.count > 1 else { return }
    brushes.removeAll { $0.id == id }
    saveBrushesSoon()
    if brushID == id { selectBrush(brushes[0].id) }
  }

  func importTip(from url: URL) async {
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    guard let data = try? Data(contentsOf: url), let image = PNG.decode(data) else {
      message = "이미지를 읽지 못했습니다"
      return
    }
    let size = 256
    let alpha = tipAlpha(fromRGBA: PNG.rgba(of: image, fittingSquare: size))
    guard let name = try? await store.saveTip(alpha: alpha, size: size) else { return }
    var brush = currentBrush
    brush.tip = .image(fileName: name)
    currentBrush = brush
  }

  private func updateTip() async {
    let brush = currentBrush
    switch brush.tip {
    case .round:
      try? renderer.setTip(alpha: roundTipAlpha(size: 128, hardness: brush.hardness), size: 128)
    case .image(let name):
      if let alpha = await store.loadTip(name) {
        try? renderer.setTip(alpha: alpha, size: Int(Double(alpha.count).squareRoot()))
      }
    }
  }

  private func saveBrushesSoon() {
    brushSaveTask?.cancel()
    brushSaveTask = Task {
      try? await Task.sleep(for: .milliseconds(500))
      guard !Task.isCancelled else { return }
      try? await store.saveBrushes(brushes)
    }
  }

  // MARK: 저장

  private func scheduleSave() {
    saveTask?.cancel()
    saveTask = Task {
      try? await Task.sleep(for: .seconds(2))
      guard !Task.isCancelled else { return }
      await saveNow()
    }
  }

  func saveNow() async {
    saveTask?.cancel()
    guard documentDirty || !dirtyLayers.isEmpty else { return }
    let snapshot = document
    var layers: [UUID: [UInt8]] = [:]
    for id in dirtyLayers { layers[id] = renderer.layerBytes(id) }
    dirtyLayers.removeAll()
    documentDirty = false
    do {
      try await store.save(snapshot, layers: layers)
    } catch {
      message = "저장하지 못했습니다: \(error.localizedDescription)"
    }
    characterIDs = await store.characterIDs()
  }

  /// 앱이 뒤로 갈 때 — 저장이 끝날 때까지 iOS가 앱을 멈추지 않게 시간을 받아 둔다.
  func saveInBackground() async {
    let task = UIApplication.shared.beginBackgroundTask(withName: "save")
    await saveNow()
    UIApplication.shared.endBackgroundTask(task)
  }

  // MARK: 추출

  func export() async {
    guard let folder = ExchangeFolder.url else {
      needsExchangeFolder = true
      return
    }
    isExporting = true
    defer { isExporting = false }
    do {
      let names = try await exportPanels(to: folder)
      message =
        "\(folder.lastPathComponent)/\(document.id)에 \(names.joined(separator: " · "))를 저장했습니다"
    } catch {
      message = "저장하지 못했습니다: \(error.localizedDescription)"
    }
  }

  func setExchangeFolder(_ url: URL) async {
    ExchangeFolder.remember(url)
    await export()
  }

  private func exportPanels(to folder: URL) async throws -> [String] {
    await saveNow()
    guard let flat = renderer.flattenedBytes(layers: document.layers) else {
      throw CocoaError(.fileWriteUnknown)
    }
    let id = document.id
    return try await Task.detached(priority: .userInitiated) {
      let panels = Format.panels.compactMap { panel -> (fileName: String, png: Data)? in
        let bytes = cropRGBA(flat, width: Format.canvasWidth, rect: panel.rect)
        guard
          let png = PNG.encode(
            rgba: bytes, width: Int(panel.rect.width), height: Int(panel.rect.height))
        else { return nil }
        return (panel.fileName, png)
      }
      return try ExchangeFolder.write(panels: panels, characterID: id, to: folder)
    }.value
  }

  #if DEBUG
    /// 시뮬레이터에는 펜슬이 없어서, 같은 엔진 경로로 획을 그려 화면과 추출을 확인한다.
    func runDemo(exportTo folder: URL?) async {
      func stroke(brush index: Int, color: Color, erase: Bool = false, _ points: [StrokeInput]) {
        brushID = brushes[index].id
        try? renderer.setTip(
          alpha: roundTipAlpha(size: 128, hardness: currentBrush.hardness), size: 128)
        tool = erase ? .eraser : .brush
        self.color = color
        guard beginStroke() else { return }
        var sampler = StrokeSampler(brush: currentBrush)
        for p in points { renderer.addStamps(sampler.add(p)) }
        renderer.addStamps(sampler.finish(at: points.last))
        endStroke(bounds: sampler.bounds)
      }
      let curve = (0...240).map { i -> StrokeInput in
        let t = Double(i) / 240
        return StrokeInput(
          location: CGPoint(x: 1200 + sin(t * .pi * 3) * 260, y: 300 + t * 1800),
          pressure: 0.15 + 0.85 * sin(t * .pi))
      }
      stroke(brush: 1, color: .black, curve)
      let soft = (0...120).map { i -> StrokeInput in
        let t = Double(i) / 120
        return StrokeInput(
          location: CGPoint(x: 2700 + t * 840, y: 900 + sin(t * .pi * 2) * 200), pressure: 0.8)
      }
      stroke(brush: 3, color: .blue, soft)
      addLayer()
      let marker = (0...80).map { i -> StrokeInput in
        StrokeInput(
          location: CGPoint(x: 4300 + Double(i) * 18, y: 1400 - Double(i) * 6), pressure: 1)
      }
      stroke(brush: 2, color: .red, marker)
      selectLayer(document.layers[0].id)
      let erase = (0...60).map { i -> StrokeInput in
        StrokeInput(location: CGPoint(x: 900 + Double(i) * 10, y: 1150), pressure: 1)
      }
      stroke(brush: 2, color: .black, erase: true, erase)
      tool = .brush
      if let folder {
        message = (try? await exportPanels(to: folder)).map {
          "시연 추출: \($0.joined(separator: ", "))"
        }
      }
    }
  #endif
}
