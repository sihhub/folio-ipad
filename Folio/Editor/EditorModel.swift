import FolioCore
import Observation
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

  /// 지금 캐릭터의 설정화. 장면을 열어 둔 동안에도 캐릭터 메뉴와 마네킹 비율(등신)에 쓴다.
  private(set) var character: CharacterDocument
  /// 열린 장면. nil이면 설정화가 열려 있다.
  private(set) var scene: SceneDocument?
  /// 지금 캐릭터의 장면들(목록용).
  private(set) var scenes: [SceneDocument] = []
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
  private(set) var isSwitching = false
  var message: String?
  var needsExchangeFolder = false
  /// 공유 시트로 내보낼 파일. 값이 생기면 화면이 공유 시트를 띄우고, 닫히면 nil로 돌린다.
  var shareURL: URL?

  @ObservationIgnored weak var canvasView: CanvasMTKView?
  @ObservationIgnored private var dirtyLayers: Set<UUID> = []
  @ObservationIgnored private var documentDirty = false
  @ObservationIgnored private var saveTask: Task<Void, Never>?
  @ObservationIgnored private var brushSaveTask: Task<Void, Never>?
  @ObservationIgnored private var guideWorker: Task<Void, Never>?
  @ObservationIgnored private var pendingGuide: SceneSettings?
  /// 문서를 열 때마다 올린다 — 이전 문서를 위해 그리던 가이드가 늦게 끝나면 버리기 위해.
  @ObservationIgnored private var pageGeneration = 0

  init(renderer: Renderer) {
    self.renderer = renderer
    fingerDrawing = UserDefaults.standard.bool(forKey: "fingerDrawing")
    character = .new(id: UserDefaults.standard.string(forKey: "characterID") ?? "캐릭터1")
  }

  func load() async {
    brushes = await store.loadBrushes() ?? Brush.presets
    let saved = UserDefaults.standard.string(forKey: "brushID").flatMap(UUID.init(uuidString:))
    brushID = brushes.first { $0.id == saved }?.id ?? brushes[0].id
    await updateTip()
    await showSheet(of: character.id)
    characterIDs = await store.characterIDs()
  }

  /// 캔버스에 열린 문서 — 장면이 열려 있으면 장면, 아니면 설정화.
  var page: any LayeredDocument {
    get {
      if let scene { return scene }
      return character
    }
    set {
      if let s = newValue as? SceneDocument {
        scene = s
      } else if let c = newValue as? CharacterDocument {
        character = c
      }
    }
  }

  var isScene: Bool { scene != nil }

  var content: Renderer.Content {
    Renderer.Content(
      layers: page.layers, guideVisible: page.guideVisible, guideOpacity: page.guideOpacity)
  }

  var activeLayer: LayerInfo? { page.layers.first { $0.id == page.activeLayerID } }

  private func redraw() { canvasView?.setNeedsDisplay() }

  // MARK: 문서 열기

  /// 이전 문서의 텍스처와 되돌리기 기록을 먼저 놓고 새 크기로 바꾼다.
  private func resetCanvas(width: Int, height: Int) -> Bool {
    dirtyLayers.removeAll()
    pageGeneration += 1
    do {
      try renderer.reset(width: width, height: height)
      return true
    } catch {
      message = "캔버스를 만들지 못했습니다: \(error.localizedDescription)"
      return false
    }
  }

  private func didOpenPage() {
    refreshGuide()
    refreshUndo()
    canvasView?.fit()
    redraw()
  }

  private func showSheet(of id: String) async {
    let loaded = await store.load(id)
    let found = await store.scenes(characterID: id)
    guard resetCanvas(width: Format.canvasWidth, height: Format.canvasHeight) else { return }
    character = loaded?.0 ?? .new(id: id)
    scene = nil
    scenes = found
    for layer in character.layers {
      try? renderer.setLayer(layer.id, image: loaded?.1[layer.id].flatMap(PNG.decode))
    }
    documentDirty = loaded == nil
    UserDefaults.standard.set(id, forKey: "characterID")
    didOpenPage()
  }

  @discardableResult
  private func showScene(_ id: String) async -> Bool {
    guard let loaded = await store.loadScene(characterID: character.id, id: id) else {
      message = "장면을 열지 못했습니다"
      return false
    }
    let size = loaded.0.canvasSize
    guard resetCanvas(width: size.width, height: size.height) else {
      // 설정화 텍스처는 이미 놓았으므로 설정화를 다시 연다.
      await showSheet(of: character.id)
      return false
    }
    scene = loaded.0
    for layer in loaded.0.layers {
      try? renderer.setLayer(layer.id, image: loaded.1[layer.id].flatMap(PNG.decode))
    }
    documentDirty = false
    didOpenPage()
    return true
  }

  /// 문서를 바꾸는 동안에는 그리기를 막는다 — 저장한 뒤에 찍힌 획이 텍스처와 함께 사라지지 않게.
  private func switchPage(_ open: () async -> Void) async {
    isSwitching = true
    defer { isSwitching = false }
    await saveNow()
    await open()
  }

  // MARK: 캐릭터

  /// 잘못된 이름이면 그 까닭을 돌려준다.
  func newCharacter(_ id: String) async -> String? {
    guard CharacterDocument.isValidID(id) else {
      return "이름은 비워 둘 수 없고, 앞뒤 공백·/ : \\ 를 쓸 수 없습니다"
    }
    guard !characterIDs.contains(id), id != character.id else { return "이미 있는 캐릭터입니다" }
    await switchPage { await showSheet(of: id) }
    await saveNow()
    return nil
  }

  /// 다른 캐릭터는 그 캐릭터의 설정화로 연다.
  func switchCharacter(_ id: String) async {
    guard id != character.id else { return }
    await switchPage { await showSheet(of: id) }
  }

  // MARK: 장면

  func openSheet() async {
    guard scene != nil else { return }
    await switchPage { await showSheet(of: character.id) }
  }

  func openScene(_ id: String) async {
    guard id != scene?.id else { return }
    await switchPage { await showScene(id) }
  }

  /// 잘못된 이름이면 그 까닭을 돌려준다.
  func createScene(name: String, aspect: FrameAspect) async -> String? {
    guard let name = SceneDocument.cleanedName(name) else { return "장면 이름을 적어 주세요" }
    let new = SceneDocument.new(name: name, characterID: character.id, aspect: aspect)
    var failure: String?
    await switchPage {
      do {
        try await store.saveScene(new, layers: [:])
      } catch {
        failure = "장면을 만들지 못했습니다: \(error.localizedDescription)"
        return
      }
      await refreshScenes()
      await showScene(new.id)
    }
    return failure
  }

  func renameScene(_ id: String, to name: String) async -> String? {
    guard let name = SceneDocument.cleanedName(name) else { return "장면 이름을 적어 주세요" }
    if scene?.id == id {
      scene?.name = name
      documentDirty = true
      await saveNow()
    } else {
      do {
        try await store.renameScene(characterID: character.id, id: id, to: name)
      } catch {
        return "이름을 바꾸지 못했습니다: \(error.localizedDescription)"
      }
    }
    await refreshScenes()
    return nil
  }

  func deleteScene(_ id: String) async {
    if scene?.id == id {
      // 지울 장면을 저장하느라 시간을 쓰지 않게 바뀐 것을 버리고 설정화로 돌아간다.
      isSwitching = true
      saveTask?.cancel()
      dirtyLayers.removeAll()
      documentDirty = false
      await showSheet(of: character.id)
      isSwitching = false
    }
    do {
      try await store.deleteScene(characterID: character.id, id: id)
    } catch {
      message = "장면을 지우지 못했습니다: \(error.localizedDescription)"
    }
    await refreshScenes()
  }

  private func refreshScenes() async {
    let id = character.id
    let found = await store.scenes(characterID: id)
    if id == character.id { scenes = found }
  }

  var sceneSettings: SceneSettings { scene?.settings ?? SceneSettings() }

  func updateSceneSettings(_ change: (inout SceneSettings) -> Void) {
    guard var settings = scene?.settings else { return }
    let aspect = settings.aspect
    change(&settings)
    // 화면 비율은 만들 때 정하면 바꾸지 않는다 — 레이어 크기가 거기에 묶여 있다.
    settings.aspect = aspect
    guard settings != scene?.settings else { return }
    scene?.settings = settings
    refreshGuide()
    documentChanged()
  }

  // MARK: 기초선 · 구도 가이드

  func setHeads(_ heads: Double) {
    guard scene == nil else { return }
    character.heads = heads
    refreshGuide()
    documentChanged()
  }

  func setGuideVisible(_ visible: Bool) {
    page.guideVisible = visible
    documentChanged()
  }

  private func refreshGuide() {
    if let scene {
      requestSceneGuide(scene.settings)
    } else {
      try? renderer.setGuide(
        rgba: GuideImage.render(heads: character.heads), width: Format.canvasWidth,
        height: Format.canvasHeight)
    }
  }

  /// 슬라이더를 끄는 동안 값이 쉬지 않고 바뀌어도 메인 스레드 밖에서 한 번에 하나만 그리고,
  /// 그동안 들어온 값 중 마지막 것으로 한 번 더 그린다 — 화면이 끊기지 않고 늦게 따라가지도 않게.
  private func requestSceneGuide(_ settings: SceneSettings) {
    pendingGuide = settings
    guard guideWorker == nil else { return }
    guideWorker = Task {
      while let settings = pendingGuide {
        pendingGuide = nil
        let generation = pageGeneration
        let lines = HeightLines.defaults(heads: character.heads)
        let size = settings.aspect.canvasSize
        let rgba = await Task.detached(priority: .userInitiated) {
          SceneGuideImage.render(sceneGuide(settings, lines: lines))
        }.value
        guard generation == pageGeneration else { continue }
        try? renderer.setGuide(rgba: rgba, width: size.width, height: size.height)
        redraw()
      }
      guideWorker = nil
    }
  }

  // MARK: 획

  func beginStroke() -> Bool {
    guard !isSwitching, let layer = activeLayer else { return false }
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
    dirtyLayers.insert(page.activeLayerID)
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
    let layer = page.addLayer()
    try? renderer.setLayer(layer.id, image: nil)
    dirtyLayers.insert(layer.id)
    documentChanged()
  }

  func deleteLayer(_ id: UUID) {
    guard page.removeLayer(id) else { return }
    renderer.removeLayer(id)
    dirtyLayers.remove(id)
    refreshUndo()
    documentChanged()
  }

  func moveLayer(_ id: UUID, by offset: Int) {
    page.moveLayer(id, by: offset)
    documentChanged()
  }

  func selectLayer(_ id: UUID) {
    page.activeLayerID = id
    documentChanged()
  }

  func updateLayer(_ id: UUID, _ change: (inout LayerInfo) -> Void) {
    guard let i = page.layers.firstIndex(where: { $0.id == id }) else { return }
    change(&page.layers[i])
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
    // 문서와 레이어 픽셀을 같은 순간에 떠 둔다 — 기다리는 동안 다른 문서가 열려도 섞이지 않게.
    let sceneSnapshot = scene
    let characterSnapshot = character
    var layers: [UUID: [UInt8]] = [:]
    for id in dirtyLayers { layers[id] = renderer.layerBytes(id) }
    dirtyLayers.removeAll()
    documentDirty = false
    do {
      if let sceneSnapshot {
        try await store.saveScene(sceneSnapshot, layers: layers)
      } else {
        try await store.save(characterSnapshot, layers: layers)
      }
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
    if scene != nil {
      await shareScene()
      return
    }
    guard let folder = ExchangeFolder.url else {
      needsExchangeFolder = true
      return
    }
    isExporting = true
    defer { isExporting = false }
    do {
      let names = try await exportPanels(to: folder)
      message =
        "\(folder.lastPathComponent)/\(character.id)에 \(names.joined(separator: " · "))를 저장했습니다"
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
    guard scene == nil, let flat = renderer.flattenedBytes(layers: character.layers) else {
      throw CocoaError(.fileWriteUnknown)
    }
    let id = character.id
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

  /// 장면 하나 = 프레임 크기 투명 PNG 한 장. 교환 폴더가 아니라 공유 시트로 내보낸다(명세 4단계 「추출」).
  private func shareScene() async {
    guard let scene else { return }
    isExporting = true
    defer { isExporting = false }
    guard let png = await scenePNG() else {
      message = "추출하지 못했습니다"
      return
    }
    // 파일 이름이 공유 시트와 파일 앱에 그대로 보이므로 장면 이름을 쓰되, 경로 문자는 바꾼다.
    let name = scene.name.map { "/:\\".contains($0) ? "-" : $0 }
    let dir = FileManager.default.temporaryDirectory.appending(
      path: "SceneExport", directoryHint: .isDirectory)
    do {
      try? FileManager.default.removeItem(at: dir)
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      let url = dir.appending(path: "\(String(name)).png")
      try png.write(to: url, options: .atomic)
      shareURL = url
    } catch {
      message = "추출하지 못했습니다: \(error.localizedDescription)"
    }
  }

  /// 보이는 그림 레이어만 합친다. 구도 가이드는 넣지 않는다.
  private func scenePNG() async -> Data? {
    guard let scene, let flat = renderer.flattenedBytes(layers: scene.layers) else { return nil }
    let (width, height) = scene.canvasSize
    guard flat.count == width * height * 4 else { return nil }
    return await Task.detached(priority: .userInitiated) {
      PNG.encode(rgba: flat, width: width, height: height)
    }.value
  }

  #if DEBUG
    /// 시뮬레이터에는 펜슬이 없어서, 같은 엔진 경로로 획을 그려 화면과 추출을 확인한다.
    private func demoStroke(
      brush index: Int, color: Color, erase: Bool = false, _ points: [StrokeInput]
    ) {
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

    func runDemo(exportTo folder: URL?) async {
      let curve = (0...240).map { i -> StrokeInput in
        let t = Double(i) / 240
        return StrokeInput(
          location: CGPoint(x: 1200 + sin(t * .pi * 3) * 260, y: 300 + t * 1800),
          pressure: 0.15 + 0.85 * sin(t * .pi))
      }
      demoStroke(brush: 1, color: .black, curve)
      let soft = (0...120).map { i -> StrokeInput in
        let t = Double(i) / 120
        return StrokeInput(
          location: CGPoint(x: 2700 + t * 840, y: 900 + sin(t * .pi * 2) * 200), pressure: 0.8)
      }
      demoStroke(brush: 3, color: .blue, soft)
      addLayer()
      let marker = (0...80).map { i -> StrokeInput in
        StrokeInput(
          location: CGPoint(x: 4300 + Double(i) * 18, y: 1400 - Double(i) * 6), pressure: 1)
      }
      demoStroke(brush: 2, color: .red, marker)
      selectLayer(character.layers[0].id)
      let erase = (0...60).map { i -> StrokeInput in
        StrokeInput(location: CGPoint(x: 900 + Double(i) * 10, y: 1150), pressure: 1)
      }
      demoStroke(brush: 2, color: .black, erase: true, erase)
      tool = .brush
      if let folder {
        message = (try? await exportPanels(to: folder)).map {
          "시연 추출: \($0.joined(separator: ", "))"
        }
      }
    }

    /// 데모 장면을 새로 만들어 열고 획 몇 개를 그린다. `folder`를 주면 장면 추출 PNG를 거기에 쓴다.
    func runSceneDemo(exportTo folder: URL?) async {
      let name = "데모 장면"
      for old in scenes where old.name == name { await deleteScene(old.id) }
      if let error = await createScene(name: name, aspect: .wide) {
        message = error
        return
      }
      let arc = (0...200).map { i -> StrokeInput in
        let t = Double(i) / 200
        return StrokeInput(
          location: CGPoint(x: 1700 + sin(t * .pi * 2) * 180, y: 420 + t * 1400),
          pressure: 0.2 + 0.8 * sin(t * .pi))
      }
      demoStroke(brush: 1, color: .black, arc)
      addLayer()
      let wave = (0...120).map { i -> StrokeInput in
        let t = Double(i) / 120
        return StrokeInput(
          location: CGPoint(x: 2500 + t * 1000, y: 1500 + sin(t * .pi * 3) * 120), pressure: 0.9)
      }
      demoStroke(brush: 2, color: .red, wave)
      tool = .brush
      // 설정화로 갔다가 다시 열어, 크기가 다른 텍스처를 오가며 저장한 그림이 그대로 돌아오는지 본다.
      if let id = scene?.id {
        await openSheet()
        await openScene(id)
      }
      if let folder, let png = await scenePNG() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? png.write(to: folder.appending(path: "scene.png"), options: .atomic)
        message = "시연 추출: scene.png"
      }
    }
  #endif
}
