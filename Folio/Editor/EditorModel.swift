import FolioCore
import Observation
import SwiftUI
import UIKit

enum Tool: String, CaseIterable, Identifiable {
  /// `lasso`: 올가미(명세 9·10단계) — 둘러 그린 곳을 지우거나, 칠할 영역으로 삼거나, 떼어 옮기고 복제한다.
  case brush, eraser, lasso
  var id: Self { self }
  var label: String {
    switch self {
    case .brush: "브러시"
    case .eraser: "지우개"
    case .lasso: "올가미"
    }
  }
}

/// 편집 화면의 문서와 그리기. 새 그림 문서(명세 「그림 문서」)와 예전 문서(명세 「예전 문서」)를 같은 조작으로 고친다 —
/// 둘 다 레이어만 있는 그림이다. 기초선·구도 가이드는 없다.
@Observable
final class EditorModel {
  let renderer: Renderer
  @ObservationIgnored let store: DocumentStore

  /// 열린 그림 문서. 트레이싱·모작 시절 문서의 레이어 밖 원본은 보기 ③에서만 캔버스 밑에 깐다(렌더러의 밑깔림).
  var study: StudyDocument?
  /// 열린 예전 문서 — 레이어만 보이는 그림으로 연다. 문서 파일의 예전 값은 그대로 들고 있다가 다시 쓴다.
  var legacy: LegacyDocument?
  private(set) var brushes: [Brush] = Brush.presets
  private(set) var brushID: UUID = Brush.presets[0].id
  var tool: Tool = .brush {
    didSet {
      // 다른 도구로 바꾸면 두른 올가미는 사라진다(명세 9단계).
      if tool != .lasso, lasso != nil { cancelLasso() }
      if tool != .lasso { paintTool = tool }
    }
  }
  /// 올가미로 가기 전에 쓰던 붓·지우개 — 「이 안에만 그리기」를 고르면 그 도구로 돌아가 바로 칠한다.
  @ObservationIgnored var paintTool: Tool = .brush
  var color: Color = .black
  var fingerDrawing: Bool {
    didSet { UserDefaults.standard.set(fingerDrawing, forKey: "fingerDrawing") }
  }
  /// 모양 그리기(명세 10단계): 펜슬을 떼지 않고 멈추면 반듯한 모양으로 바꾼다. 처음 켬, 기기에 기억한다.
  var shapeSnapping: Bool {
    didSet { UserDefaults.standard.set(shapeSnapping, forKey: "shapeSnapping") }
  }
  /// 좌우 대칭(명세 10단계). 저장하지 않는다 — 다른 그림을 열면 꺼진다.
  var mirrorEnabled = false {
    didSet { canvasView?.updateHandles() }
  }
  /// 대칭 축을 손잡이로 끄는 동안의 x. 손을 떼면 문서에 넣는다.
  var liveMirrorX: Double?
  /// 칠할 영역(명세 10단계 「영역 안에만 칠하기」)으로 삼은 올가미. 저장하지 않는다.
  var paintRegion: Lasso?
  private(set) var canUndo = false
  private(set) var canRedo = false
  private(set) var isExporting = false
  private(set) var isSwitching = false
  var message: String?
  /// 공유 시트로 내보낼 파일들. 값이 생기면 화면이 공유 시트를 띄우고, 닫히면 nil로 돌린다.
  var shareFiles: [URL]?

  @ObservationIgnored weak var canvasView: CanvasMTKView?
  @ObservationIgnored private var history = EditHistory()
  @ObservationIgnored private var live: LiveStroke?
  @ObservationIgnored private var settleTask: Task<Void, Never>?
  @ObservationIgnored private var dirtyLayers: Set<UUID> = []
  /// 원본 파일을 (다시) 써야 하는 그림 레이어 — 넣을 때와, 지운 그림 레이어를 되살릴 때. 원본은 바뀌지 않으므로 그때만 쓴다.
  @ObservationIgnored private var dirtyOriginals: Set<UUID> = []
  @ObservationIgnored private var documentDirty = false
  @ObservationIgnored private var saveTask: Task<Void, Never>?
  @ObservationIgnored private var brushSaveTask: Task<Void, Never>?
  /// 아무 문서도 열지 않았을 때 자리만 채운다.
  @ObservationIgnored private var placeholder = StudyDocument.blank(
    name: "", kind: .character, aspect: .square)

  // 그림 넣기 · 놓기 · 올가미(명세 9단계, `Tracing.swift`).
  /// 넣어서 자리를 잡는 중인 그림. 있으면 「놓기」 상태다.
  var placing: PlacingPicture?
  /// 놓는 그림의 지금 자리. 끄는 동안 쉬지 않고 바뀌어서 화면이 읽는 값(`placing`)과 따로 둔다.
  @ObservationIgnored var placement: PicturePlacement?
  /// 「놓기」로 그림을 캔버스에 굽는 중.
  var isBaking = false
  /// 손을 떼어 닫힌 올가미(캔버스 px). 있으면 그 옆에 작은 막대가 뜬다.
  var lasso: Lasso?
  /// 닫힌 올가미 둘레의 화면 사각형(캔버스 뷰 좌표) — 작은 막대를 그 옆에 놓는다. 캔버스가 확대·이동할 때마다 고친다.
  var lassoFrame: CGRect?
  /// 올가미 막대의 일(지우기·영역 만들기·떼어 내기)을 하는 중.
  var isLassoBusy = false

  init(renderer: Renderer, store: DocumentStore) {
    self.renderer = renderer
    self.store = store
    fingerDrawing = UserDefaults.standard.bool(forKey: "fingerDrawing")
    shapeSnapping = UserDefaults.standard.object(forKey: "shapeSnapping") as? Bool ?? true
  }

  /// 문서와 상관없는 것(브러시)을 읽는다.
  func load() async {
    brushes = await store.loadBrushes() ?? Brush.presets
    let saved = UserDefaults.standard.string(forKey: "brushID").flatMap(UUID.init(uuidString:))
    brushID = brushes.first { $0.id == saved }?.id ?? brushes[0].id
    await updateTip()
  }

  /// 캔버스에 열린 문서.
  var page: any LayeredDocument {
    get {
      if let study { return study }
      if let legacy { return legacy }
      return placeholder
    }
    set {
      if let s = newValue as? StudyDocument {
        study = s
      } else if let l = newValue as? LegacyDocument {
        legacy = l
      }
    }
  }

  var isStudy: Bool { study != nil }

  /// 위쪽 줄에 적는 지금 그림 이름.
  var pageName: String { study?.name ?? legacy?.name ?? "" }

  /// 트레이싱·모작 시절 그림 문서의 원본은 ③에서만 옅게 깔고, 예전 장면·미술의 밑깔림은 그 문서의 값대로 깐다.
  var content: Renderer.Content {
    let view = pictureView
    if let study {
      return Renderer.Content(
        layers: study.layers, underlayVisible: study.hasOriginal && view.showsOriginal,
        underlayOpacity: PictureView.originalOpacity, view: view)
    }
    return Renderer.Content(
      layers: page.layers, underlayVisible: underlay?.isVisible ?? false,
      underlayOpacity: underlay?.opacity ?? 1, view: view)
  }

  /// 열린 문서를 저장소에서 가리키는 값.
  var pageRef: SketchRef {
    if let study { return .study(study.id) }
    guard let legacy else { return .study(placeholder.id) }
    return SketchRef(legacy: legacy.kind, id: legacy.id)
  }

  var activeLayer: LayerInfo? { page.layers.first { $0.id == page.activeLayerID } }

  private func redraw() { canvasView?.requestRedraw() }

  // MARK: 문서 열기

  /// 이전 문서의 텍스처와 되돌리기 기록을 먼저 놓고 새 크기로 바꾼다.
  private func resetCanvas(width: Int, height: Int) -> Bool {
    dirtyLayers.removeAll()
    dirtyOriginals.removeAll()
    history.removeAll()
    settleTask?.cancel()
    live = nil
    do {
      try renderer.reset(width: width, height: height)
      return true
    } catch {
      message = "캔버스를 만들지 못했습니다: \(error.localizedDescription)"
      return false
    }
  }

  private func didOpenPage() {
    placing = nil
    placement = nil
    lasso = nil
    lassoFrame = nil
    // 칠할 영역·대칭은 그 그림에서만 쓴다(명세 10단계). 렌더러의 영역 마스크는 캔버스를 비울 때 함께 걷혔다.
    paintRegion = nil
    mirrorEnabled = false
    liveMirrorX = nil
    canvasView?.updateInputMode()
    refreshUndo()
    canvasView?.fit()
    canvasView?.updateHandles()
    redraw()
  }

  @discardableResult
  private func showStudy(_ id: String) async -> Bool {
    guard let loaded = await store.loadStudy(id) else {
      message = "그림을 열지 못했습니다"
      return false
    }
    let size = loaded.0.canvasSize
    guard resetCanvas(width: size.width, height: size.height) else { return false }
    legacy = nil
    study = loaded.0
    for layer in loaded.0.layers {
      try? renderer.setLayer(layer.id, image: loaded.1[layer.id].flatMap(PNG.decode))
    }
    if loaded.0.hasOriginal { await showStudyOriginal(loaded.0) }
    documentDirty = false
    await showPictures(for: .study(id))
    didOpenPage()
    return true
  }

  /// 트레이싱·모작 시절 문서의 원본을 렌더러의 밑깔림으로 올린다(보기 ③에서만 보인다, 명세 「예전 문서」). 못 읽으면 원본 없이
  /// 연다 — 그린 레이어는 그대로 고칠 수 있게. 캔버스가 원본 비율이고 긴 변 2400이라 그만큼만 푼다.
  private func showStudyOriginal(_ study: StudyDocument) async {
    let side = StudyDocument.longSide
    guard let url = await store.studyOriginal(study),
      let image = await Task.detached(
        priority: .userInitiated,
        operation: { ReferenceImageIO.image(url: url, maxPixel: side) }
      ).value
    else {
      message = "원본 그림을 찾지 못했습니다"
      return
    }
    try? renderer.setUnderlay(image)
  }

  /// 예전 문서: 그 문서의 캔버스 크기 그대로, 레이어만 올린다. 예전 장면·미술의 밑깔림은 그대로 깐다.
  @discardableResult
  private func showLegacy(_ ref: SketchRef) async -> Bool {
    guard let loaded = await store.loadLegacy(ref) else {
      message = "그림을 열지 못했습니다"
      return false
    }
    let size = loaded.0.canvasSize
    guard resetCanvas(width: size.width, height: size.height) else { return false }
    study = nil
    legacy = loaded.0
    for layer in loaded.0.layers {
      try? renderer.setLayer(layer.id, image: loaded.1[layer.id].flatMap(PNG.decode))
    }
    await showUnderlay(loaded.0.underlay, for: ref)
    documentDirty = false
    await showPictures(for: ref)
    didOpenPage()
    return true
  }

  /// 그림 레이어의 원본·펜슬 자리를 올린다(명세 9단계). 파일이 없거나 맞지 않는 레이어는 보통 레이어로 연다 — 레이어 그림은
  /// 그대로 보이고, 세 가지 보기에만 들지 않는다.
  private func showPictures(for ref: SketchRef) async {
    let layers = page.layers
    guard layers.contains(where: \.isPicture) else { return }
    let files = await store.loadPictures(ref, layers: layers)
    let decoded = await Task.detached(priority: .userInitiated) {
      layers.compactMap { layer -> (UUID, PictureOriginal, [UInt8], [UInt8])? in
        guard let rect = layer.original, let file = files[layer.id],
          let original = PNG.rgba(file.original, width: rect.width, height: rect.height),
          let pencil = file.pencil.flatMap({ PNG.gray($0, width: rect.width, height: rect.height) })
        else { return nil }
        return (layer.id, rect, original, pencil)
      }
    }.value
    var shown = Set<UUID>()
    for (id, rect, original, pencil) in decoded
    where (try? renderer.setPicture(id, rect: rect, original: original, pencil: pencil)) != nil {
      shown.insert(id)
    }
    for i in page.layers.indices
    where page.layers[i].isPicture && !shown.contains(page.layers[i].id) {
      page.layers[i].original = nil
      documentDirty = true
    }
  }

  /// 문서를 바꾸는 동안에는 그리기를 막는다 — 저장한 뒤에 찍힌 획이 텍스처와 함께 사라지지 않게.
  private func switchPage(_ open: () async -> Void) async {
    isSwitching = true
    defer { isSwitching = false }
    await saveNow()
    await open()
  }

  // MARK: 갤러리에서 열고 닫기

  /// 갤러리 카드를 연다. 열던 문서는 먼저 저장한다. 열지 못하면 false.
  @discardableResult
  func open(_ ref: SketchRef) async -> Bool {
    var opened = false
    await switchPage {
      if case .study(let id) = ref {
        opened = await showStudy(id)
      } else {
        opened = await showLegacy(ref)
      }
    }
    return opened
  }

  /// 책으로 돌아갈 때 — 저장을 마치고, 큰 레이어 텍스처를 놓는다.
  func close() async {
    isSwitching = true
    defer { isSwitching = false }
    await saveNow()
    // 놓던 그림은 아직 문서에 들지 않았으므로 버린다. 옮기던 그림은 레이어를 고치지 않은 채라 떼기 전 그대로 남는다.
    placing = nil
    placement = nil
    renderer.setHole(nil, layerID: nil)
    lasso = nil
    lassoFrame = nil
    // 편집 화면을 닫으면 칠할 영역이 풀린다(명세 10단계).
    paintRegion = nil
    renderer.setRegion(nil)
    mirrorEnabled = false
    // 저장에 실패했으면 텍스처를 쥐고 있는다 — 다음에 문서를 열 때 저장을 다시 시도한다.
    guard !documentDirty, dirtyLayers.isEmpty else { return }
    _ = resetCanvas(width: Int(renderer.canvasSize.width), height: Int(renderer.canvasSize.height))
  }

  // MARK: 예전 장면·미술의 밑깔림

  /// 열린 예전 장면·미술의 밑깔림(잠긴 참고 그림). 새로 만들지는 않는다.
  var underlay: ReferenceUnderlay? { legacy?.underlay }

  /// 문서를 열 때 캔버스를 비운 뒤 부른다. 그림 파일을 못 읽으면 밑깔림 없이 연다(문서의 값은 그대로 둔다).
  private func showUnderlay(_ underlay: ReferenceUnderlay?, for ref: SketchRef) async {
    guard let underlay, let data = await store.loadUnderlay(underlay.fileName, for: ref) else {
      return
    }
    try? renderer.setUnderlay(PNG.decode(data))
  }

  func setUnderlayVisible(_ visible: Bool) {
    guard legacy?.underlay != nil else { return }
    legacy?.underlay?.isVisible = visible
    documentChanged()
  }

  func setUnderlayOpacity(_ opacity: Double) {
    guard legacy?.underlay != nil else { return }
    legacy?.underlay?.opacity = min(max(opacity, 0), 1)
    documentChanged()
  }

  // MARK: 획

  /// 펜을 뗀 뒤 펜슬이 필압 확정값을 보내 주기를 기다리는 시간. 이 안에 온 값은 반영하고, 지나면 획을 레이어에
  /// 합친 뒤 늦게 온 값은 버린다 — 합친 뒤에 고치려면 레이어를 되돌려 다시 합쳐야 해서, 그만한 값어치가 없다.
  /// 기다리는 동안에도 획은 화면에 그대로 보이고, 다음 획·되돌리기·레이어 조작·저장이 오면 그 자리에서 합친다.
  static let forceSettleWindow: Duration = .milliseconds(500)

  func beginStroke() -> Bool {
    settleStroke()
    // 놓기 동안과 올가미는 그리지 않는다.
    guard !isSwitching, placing == nil, tool != .lasso, let layer = activeLayer
    else { return false }
    guard layer.isVisible else {
      message = "숨긴 레이어에는 그릴 수 없습니다"
      return false
    }
    renderer.beginStroke(
      layerID: layer.id,
      style: StrokeStyle(
        color: rgba(color), opacity: Float(currentBrush.opacity), erase: tool == .eraser))
    live = LiveStroke(brush: currentBrush)
    return true
  }

  /// 새 입력이 오면 앞의 예측분은 버리고 `predicted`로 새로 미리 그린다.
  /// 모양으로 바뀐 획이면 새 입력은 모양의 끝점·크기만 고친다(명세 10단계 「모양 그리기」).
  func addSamples(_ samples: [StrokeSample], predicted: [StrokeInput] = []) {
    guard var stroke = live, !stroke.ended else { return }
    if stroke.isShaped {
      if let last = samples.last {
        renderer.restartStroke(stamps: stroke.adjustShape(to: last.input.location))
      }
      live = stroke
      return
    }
    if stroke.inputs.isEmpty, !samples.isEmpty {
      renderer.setStrokeMirror(strokeMirrorAxis)
    }
    var stamps: [Stamp] = []
    for sample in samples { stamps += stroke.add(sample) }
    renderer.addStamps(stamps)
    renderer.setPrediction(stroke.predict(predicted))
    live = stroke
  }

  /// 모양 그리기: 펜슬을 떼지 않고 멈췄을 때 캔버스 뷰가 부른다. 그은 획이 모양으로 알아보이면 바꿔 다시 찍고 true.
  /// 한 획 안에서 한 번만 바뀐다. 끈 동안·떼고 난 뒤에는 바꾸지 않는다.
  @discardableResult
  func snapShape() -> Bool {
    guard shapeSnapping, var stroke = live, !stroke.ended, !stroke.isShaped,
      let stamps = stroke.snap()
    else { return false }
    renderer.setPrediction([])
    renderer.restartStroke(stamps: stamps)
    live = stroke
    #if DEBUG
      // 시연(실행 인자)으로 띄웠을 때만 적는다 — iPad에 깐 Debug 앱이 평소에 파일을 쌓지 않게.
      if ScreenDemo.current != nil { shapeLogForDemo(stroke.shape) }
    #endif
    return true
  }

  /// 그리는 중인 획이 모양으로 바뀌었는지.
  var isShapedStroke: Bool { live?.isShaped == true }

  /// 펜을 뗐을 때. 확정을 기다리는 필압이 없으면 바로 레이어에 합친다.
  func finishStroke() {
    guard var stroke = live, !stroke.ended else { return }
    renderer.addStamps(stroke.end())
    renderer.setPrediction([])
    live = stroke
    guard !stroke.isSettled else {
      settleStroke()
      return
    }
    settleTask?.cancel()
    settleTask = Task { [weak self] in
      try? await Task.sleep(for: Self.forceSettleWindow)
      guard !Task.isCancelled else { return }
      self?.settleStroke()
    }
  }

  /// 확정된 필압으로 입력을 고치고, 바뀐 게 있으면 획을 처음부터 다시 찍는다. 다시 그려야 하면 true.
  @discardableResult
  func updateForce(_ updates: [ForceUpdate]) -> Bool {
    guard var stroke = live else { return false }
    var changed = false
    for update in updates where stroke.apply(update) { changed = true }
    if changed { renderer.restartStroke(stamps: stroke.replay()) }
    live = stroke
    if stroke.ended, stroke.isSettled { settleStroke() }
    return changed
  }

  /// 펜을 뗀 획이 확정을 기다리고 있으면 지금 레이어에 합친다 — 기록 순서·저장이 그 획을 빠뜨리지 않게.
  func settleStroke() {
    guard let stroke = live, stroke.ended else { return }
    settleTask?.cancel()
    settleTask = nil
    live = nil
    guard let result = renderer.endStroke(bounds: stroke.bounds) else { return }
    dirtyLayers.insert(result.layerID)
    if let snapshot = result.snapshot { history.record(.stroke(snapshot)) }
    refreshUndo()
    redraw()
    scheduleSave()
  }

  func cancelStroke() {
    settleTask?.cancel()
    settleTask = nil
    live = nil
    renderer.cancelStroke()
    redraw()
  }

  func undo() {
    settleStroke()
    guard let edit = history.popUndo() else { return }
    history.pushRedo(apply(edit, undo: true))
    afterHistoryChange()
  }

  func redo() {
    settleStroke()
    guard let edit = history.popRedo() else { return }
    history.pushUndo(apply(edit, undo: false))
    afterHistoryChange()
  }

  /// 한 칸을 되돌리거나 다시 한다. 레이어를 넣고 뺀 칸은 그때 옮긴 텍스처를 담아 돌려준다.
  private func apply(_ edit: Edit, undo: Bool) -> Edit {
    switch edit {
    case .stroke(let snapshot):
      if renderer.restore(snapshot, before: undo) { dirtyLayers.insert(snapshot.layerID) }
      return edit
    case .addLayer(let slot):
      return .addLayer(undo ? takeOut(slot) : putBack(slot))
    case .deleteLayer(let slot):
      return .deleteLayer(undo ? putBack(slot) : takeOut(slot))
    case .moveLayer(let id, let from, let to):
      placeLayer(id, at: undo ? from : to)
      return edit
    }
  }

  /// 레이어를 문서와 캔버스에서 빼서 텍스처째 `slot`에 담는다.
  private func takeOut(_ slot: LayerSlot) -> LayerSlot {
    let id = slot.info.id
    guard page.layers.count > 1, let index = page.layers.firstIndex(where: { $0.id == id }) else {
      return slot
    }
    let taken = LayerSlot(
      info: page.layers[index], index: index, wasActive: page.activeLayerID == id,
      pixels: renderer.detachLayer(id))
    page.layers.remove(at: index)
    if taken.wasActive { page.activeLayerID = page.layers[max(0, index - 1)].id }
    dirtyLayers.remove(id)
    dirtyOriginals.remove(id)
    documentDirty = true
    return taken
  }

  /// `slot`에 담긴 레이어를 그 자리에 그대로 돌려놓는다.
  private func putBack(_ slot: LayerSlot) -> LayerSlot {
    let id = slot.info.id
    guard !page.layers.contains(where: { $0.id == id }) else { return slot }
    let attached = slot.pixels.map { renderer.attachLayer(id, $0) } ?? false
    if !attached { try? renderer.setLayer(id, image: nil) }
    var info = slot.info
    // 원본을 되살리지 못했으면 보통 레이어로 넣는다 — 원본 없는 그림 레이어가 남지 않게.
    if info.isPicture, !renderer.isPicture(id) { info.original = nil }
    page.layers.insert(info, at: min(max(slot.index, 0), page.layers.count))
    if slot.wasActive { page.activeLayerID = id }
    // 지운 뒤 저장했다면 그 PNG 파일(그림 레이어면 원본·펜슬 자리까지)도 지워졌으므로 다시 쓴다.
    dirtyLayers.insert(id)
    if info.isPicture { dirtyOriginals.insert(id) }
    documentDirty = true
    var placed = slot
    placed.pixels = nil
    return placed
  }

  private func placeLayer(_ id: UUID, at target: Int) {
    guard let index = page.layers.firstIndex(where: { $0.id == id }) else { return }
    let layer = page.layers.remove(at: index)
    page.layers.insert(layer, at: min(max(target, 0), page.layers.count))
    documentDirty = true
  }

  private func afterHistoryChange() {
    refreshUndo()
    redraw()
    scheduleSave()
  }

  private func refreshUndo() {
    canUndo = history.canUndo
    canRedo = history.canRedo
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
    settleStroke()
    let layer = page.addLayer()
    try? renderer.setLayer(layer.id, image: nil)
    dirtyLayers.insert(layer.id)
    history.record(
      .addLayer(
        LayerSlot(info: layer, index: page.activeIndex ?? 0, wasActive: true, pixels: nil)))
    documentDirty = true
    afterHistoryChange()
  }

  /// 그림을 구운 레이어(캔버스 크기 RGBA)를 지금 레이어 바로 위에 `name`으로 넣고 고른다(명세 9단계 「놓기」).
  /// `original`(그림이 놓인 사각형만 잘라 낸 것)을 주면 그림 레이어로 넣는다 — 원본과 펜슬 자리를 함께 기억한다.
  /// 되돌리기 한 칸 — 레이어 추가와 같은 칸이라 되돌리면 텍스처째 빼 두었다가 다시 하기에 그대로 넣는다. 넣지 못하면 false.
  @discardableResult
  func insertLayer(
    named name: String, rgba: [UInt8], original: (rect: PictureOriginal, rgba: [UInt8])? = nil
  ) -> Bool {
    settleStroke()
    var layer = page.addLayer()
    guard let index = page.layers.firstIndex(where: { $0.id == layer.id }) else { return false }
    do {
      try renderer.setLayer(layer.id, rgba: rgba)
    } catch {
      page.removeLayer(layer.id)
      return false
    }
    if let original,
      (try? renderer.setPicture(
        layer.id, rect: original.rect, original: original.rgba, pencil: nil)) != nil
    {
      layer.original = original.rect
      dirtyOriginals.insert(layer.id)
    }
    layer.name = name
    page.layers[index] = layer
    dirtyLayers.insert(layer.id)
    history.record(.addLayer(LayerSlot(info: layer, index: index, wasActive: true, pixels: nil)))
    documentDirty = true
    afterHistoryChange()
    return true
  }

  /// 지금 레이어를 `mask`만큼 지운다(명세 9단계 올가미로 지우기). 되돌리기 한 칸. 지우지 못하면 false.
  @discardableResult
  func erase(_ layerID: UUID, mask: LassoMask) -> Bool {
    settleStroke()
    guard let snapshot = renderer.erase(layerID: layerID, mask: mask) else { return false }
    dirtyLayers.insert(layerID)
    history.record(.stroke(snapshot))
    afterHistoryChange()
    return true
  }

  /// 옮기기·복제의 「놓기」(명세 10단계): `erase`만큼 떼어 낸 자리를 지우고(옮기기) 구운 그림을 같은 레이어 새 자리에 붙인다.
  /// 되돌리기 한 칸 — 떼기 전으로 돌아간다. 하지 못하면 false.
  @discardableResult
  func pasteLifted(_ layerID: UUID, erase mask: LassoMask?, paste: (rgba: [UInt8], rect: CGRect)?)
    -> Bool
  {
    settleStroke()
    guard let snapshot = renderer.liftAndPaste(layerID: layerID, erase: mask, paste: paste) else {
      return false
    }
    dirtyLayers.insert(layerID)
    history.record(.stroke(snapshot))
    afterHistoryChange()
    return true
  }

  func deleteLayer(_ id: UUID) {
    settleStroke()
    guard page.layers.count > 1, let layer = page.layers.first(where: { $0.id == id }) else {
      return
    }
    let slot = takeOut(LayerSlot(info: layer, index: 0, wasActive: false, pixels: nil))
    history.record(.deleteLayer(slot))
    afterHistoryChange()
  }

  func moveLayer(_ id: UUID, by offset: Int) {
    settleStroke()
    guard let from = page.layers.firstIndex(where: { $0.id == id }) else { return }
    page.moveLayer(id, by: offset)
    guard let to = page.layers.firstIndex(where: { $0.id == id }), to != from else { return }
    history.record(.moveLayer(id: id, from: from, to: to))
    documentDirty = true
    afterHistoryChange()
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

  func documentChanged() {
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
    settleStroke()
    saveTask?.cancel()
    guard documentDirty || !dirtyLayers.isEmpty else { return }
    // 문서와 레이어 픽셀을 같은 순간에 떠 둔다 — 기다리는 동안 다른 문서가 열려도 섞이지 않게.
    let studySnapshot = study
    let legacySnapshot = legacy
    guard studySnapshot != nil || legacySnapshot != nil else { return }
    var layers: [UUID: [UInt8]] = [:]
    for id in dirtyLayers { layers[id] = renderer.layerBytes(id) }
    // 그림 레이어는 펜슬 자리를 레이어와 함께, 원본은 처음 한 번만 쓴다(명세 9단계).
    var pictures: [UUID: PictureFiles] = [:]
    for layer in page.layers where dirtyLayers.contains(layer.id) {
      guard let rect = layer.original, renderer.isPicture(layer.id) else { continue }
      pictures[layer.id] = PictureFiles(
        rect: rect,
        original: dirtyOriginals.contains(layer.id) ? renderer.originalBytes(layer.id) : nil,
        pencil: renderer.pencilBytes(layer.id))
    }
    let originals = dirtyOriginals
    let thumbnail = thumbnailInput()
    dirtyLayers.removeAll()
    dirtyOriginals.removeAll()
    documentDirty = false
    do {
      if let studySnapshot {
        try await store.saveStudy(
          studySnapshot, layers: layers, pictures: pictures, thumbnail: thumbnail)
      } else if let legacySnapshot {
        try await store.saveLegacy(
          legacySnapshot, layers: layers, pictures: pictures, thumbnail: thumbnail)
      }
    } catch {
      message = "저장하지 못했습니다: \(error.localizedDescription)"
      // 고쳐짐 표시를 되살려야 다음 편집이나 앱이 뒤로 갈 때의 저장이 다시 시도한다.
      // 바로 다시 예약하지 않는 건, 디스크가 찬 동안 실패와 알림이 끝없이 되풀이되기 때문이다.
      // 그사이 다른 문서가 열렸으면 그 문서에 붙이지 않는다.
      if studySnapshot?.id == study?.id, legacySnapshot?.id == legacy?.id {
        dirtyLayers.formUnion(layers.keys)
        dirtyOriginals.formUnion(originals)
        documentDirty = true
      }
    }
  }

  /// 갤러리 썸네일 재료: 보이는 레이어를 줄여 합친 것과, 그린 것이 없을 때 옅게 깔 원본.
  private func thumbnailInput() -> Thumbnailer.Input {
    let (w, h) = page.canvasSize
    var original: URL?
    if let study, let name = study.originalFileName, StudyDocument.isValidOriginalFileName(name) {
      original = store.folder.studyDir(study.id)?.appending(path: name)
    }
    let scale = Thumbnail.frameScale(width: w, height: h)
    return Thumbnailer.Input(
      drawing: renderer.thumbnailDrawing(layers: page.layers, scale: scale),
      canvas: (w, h), original: original)
  }

  /// 앱이 뒤로 갈 때 — 저장이 끝날 때까지 iOS가 앱을 멈추지 않게 시간을 받아 둔다.
  func saveInBackground() async {
    let task = UIApplication.shared.beginBackgroundTask(withName: "save")
    await saveNow()
    UIApplication.shared.endBackgroundTask(task)
  }

  // MARK: 내보내기 (명세 「그림 문서 › 내보내기」)

  /// 「내보내기」: 보이는 레이어를 합친 캔버스 크기 투명 PNG 하나를 공유 시트로. 원본·밑깔림·대칭 축은 넣지 않는다.
  /// 세 가지 보기의 규칙(명세 9단계)을 따른다. 교환 폴더에는 쓰지 않는다.
  func export() async {
    settleStroke()
    isExporting = true
    defer { isExporting = false }
    guard let png = await exportPNG() else {
      message = "내보내지 못했습니다"
      return
    }
    // 파일 이름이 공유 시트와 파일 앱에 그대로 보이므로 그림 이름을 쓰되, 경로 문자는 바꾼다.
    let name = String(pageName.map { "/:\\".contains($0) ? "-" : $0 })
    let dir = FileManager.default.temporaryDirectory.appending(
      path: "Export", directoryHint: .isDirectory)
    do {
      try? FileManager.default.removeItem(at: dir)
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      let url = dir.appending(path: "\(name.isEmpty ? "그림" : name).png")
      try png.write(to: url, options: .atomic)
      shareFiles = [url]
    } catch {
      message = "내보내지 못했습니다: \(error.localizedDescription)"
    }
  }

  /// 보이는 레이어만 합친다(②·③ 보기면 그림 레이어는 펜슬 자리만).
  func exportPNG() async -> Data? {
    guard let flat = renderer.flattenedBytes(layers: page.layers, view: pictureView) else {
      return nil
    }
    let (width, height) = (Int(renderer.canvasSize.width), Int(renderer.canvasSize.height))
    guard flat.count == width * height * 4 else { return nil }
    return await Task.detached(priority: .userInitiated) {
      PNG.encode(rgba: flat, width: width, height: height)
    }.value
  }

  #if DEBUG
    /// 시연 그림은 정해진 id(`demo-…`)로 서재 밖에 새로 만들어 연다 — 사용자의 그림과 섞이거나 지워지지 않게.
    /// 획을 캔버스 곳곳에 긋는 검사가 있어 크기를 정할 수 있게 둔다.
    func openFreshDemoStudy(_ id: String, width: Int = 6000, height: Int = 2400) async {
      await saveNow()
      try? await store.deleteStudy(id)
      let first = LayerInfo(name: "레이어 1")
      let demo = StudyDocument(
        id: id, name: id, kind: .character, width: width, height: height, originalFileName: nil,
        layers: [first], activeLayerID: first.id)
      try? await store.saveStudy(demo, layers: [:])
      await open(.study(id))
    }

    /// 한도를 넘을 때 오래된 기록부터 버리는지 작은 한도로 보려고 쓴다(기록은 비운다).
    func setHistoryBudgetForDemo(_ bytes: Int) {
      history = EditHistory(budgetBytes: bytes)
      refreshUndo()
    }

    var historyForDemo: (undo: Int, redo: Int, bytes: Int) {
      (history.undoStack.count, history.redoStack.count, history.bytes)
    }

    /// 펜을 뗀 획이 아직 레이어에 합쳐지지 않고 필압 확정을 기다리는지.
    var isAwaitingForceForDemo: Bool { live?.ended == true }

    /// 그리기 도우미 시연(`DrawingHelpers.swift`)의 획 하나. `snap`이면 펜슬을 멈춘 것처럼 모양 그리기를 부르고,
    /// `adjust`의 점들로 떼지 않은 채 더 움직인다. `finish`가 false면 펜을 떼지 않은 채(그리는 중으로) 둔다. 바뀌었으면 true.
    @discardableResult
    func helperDemoStroke(
      brush index: Int, color: Color, erase: Bool = false, _ points: [StrokeInput],
      snap: Bool = false, adjust: [CGPoint] = [], finish: Bool = true
    ) -> Bool {
      brushID = brushes[min(index, brushes.count - 1)].id
      try? renderer.setTip(
        alpha: roundTipAlpha(size: 128, hardness: currentBrush.hardness), size: 128)
      tool = erase ? .eraser : .brush
      self.color = color
      guard beginStroke() else { return false }
      addSamples(points.map { StrokeSample(input: $0) })
      let snapped = snap && snapShape()
      for p in adjust {
        addSamples([StrokeSample(input: StrokeInput(location: p, pressure: 1))])
      }
      if finish { finishStroke() }
      redraw()
      return snapped
    }

    /// 모양 그리기가 무엇으로 바꿨는지 `DemoExport/shapes.txt`에 한 줄씩 더한다 — 시뮬레이터에서 실제 끌기(XCUITest)로
    /// 멈춤을 확인할 때 읽는다.
    func shapeLogForDemo(_ shape: DrawnShape?) {
      let line: String =
        switch shape {
        case .line: "직선"
        case .polyline(let p): "꺾은선 \(p.count)점"
        case .quad: "사각형"
        case .ellipse: "타원"
        case nil: "없음"
        }
      let url = URL.documentsDirectory.appending(path: "DemoExport/shapes.txt")
      try? FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
      try? (old + line + "\n").write(to: url, atomically: true, encoding: .utf8)
    }
  #endif
}
