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

@Observable
final class EditorModel {
  let renderer: Renderer
  @ObservationIgnored let store: DocumentStore

  /// 열린 설정화. 장면·세계관이 열려 있는 동안에는 쓰지 않는다 — 장면의 마네킹은 장면이 지닌 비율을 따른다.
  private(set) var character: CharacterDocument
  /// 열린 장면(장면 스케치). nil이고 `world`도 nil이면 설정화가 열려 있다.
  private(set) var scene: SceneDocument?
  /// 열린 미술 설정(옛 세계관 스케치).
  private(set) var world: WorldDocument?
  /// 열린 물건 설정(명세 8단계). 상태 전환 없이 그리기만 한다.
  private(set) var design: DesignDocument?
  /// 열린 모작 문서(명세 11단계). 원본은 레이어가 아니라 화면에만 보인다(`StudyEditing.swift`).
  var study: StudyDocument?
  /// 모작 문서의 원본 — 모작 상태의 왼쪽 판이 보인다. 트레이싱의 밑그림은 렌더러가 따로 쥔다.
  private(set) var studyOriginal: UIImage?
  /// 세계관 스케치의 구도 상태(3D 보기와 아래 막대가 쓴다). `WorldEditing.swift`.
  var worldFraming: WorldFramingModel?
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
  /// 좌우 대칭(명세 10단계). 저장하지 않는다 — 다른 스케치를 열면 꺼진다.
  var mirrorEnabled = false {
    didSet { canvasView?.updateHandles() }
  }
  /// 미술·장면의 대칭 축을 손잡이로 끄는 동안의 x. 손을 떼면 문서에 넣는다.
  var liveMirrorX: Double?
  /// 칠할 영역(명세 10단계 「영역 안에만 칠하기」)으로 삼은 올가미. 저장하지 않는다.
  var paintRegion: Lasso?
  private(set) var canUndo = false
  private(set) var canRedo = false
  private(set) var isExporting = false
  private(set) var isSwitching = false
  var message: String?
  var needsExchangeFolder = false
  /// 공유 시트로 내보낼 파일들. 값이 생기면 화면이 공유 시트를 띄우고, 닫히면 nil로 돌린다.
  var shareFiles: [URL]?
  /// 비율 상태(상태 전환의 「비율」). 켜져 있으면 설정화에서 그리는 입력이 손잡이만 끈다.
  private(set) var isEditingProportions = false
  /// 손으로 끄는 동안의 장면 카메라. 손을 떼면 장면에 넣는다 — 끄는 동안 `scene`을 고치면 장면을 읽는 화면
  /// (레이어 패널·위쪽 줄 등) 전체가 프레임마다 다시 계산되어서, 끄는 동안 바뀌는 값은 따로 둔다.
  private(set) var liveCamera: SceneCameraState?
  private(set) var presets = PresetLibrary()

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
  @ObservationIgnored private var guideWorker: Task<Void, Never>?
  @ObservationIgnored private var pendingGuide: GuideJob?
  /// 끄는 동안 기초선 대신 미리보기를 깔았는지 — 손을 떼면 정식으로 다시 그려야 한다.
  @ObservationIgnored private var guideIsPreview = false
  /// 문서를 열 때마다 올린다 — 이전 문서를 위해 그리던 가이드가 늦게 끝나면 버리기 위해.
  @ObservationIgnored private var pageGeneration = 0
  @ObservationIgnored private var cameraGesture: CameraGesture?
  /// 원근 격자 고치기(명세 5단계 「원근 격자」). 켜져 있으면 캔버스 위 손동작이 지평선·소실점을 끈다(`PerspectiveEditing.swift`).
  var isEditingPerspective = false
  /// 끄는 동안의 격자. 손을 떼면 문서에 넣는다 — 끄는 동안 문서를 고치면 문서를 읽는 화면 전체가 프레임마다 다시 계산된다.
  var livePerspective: PerspectiveGrid?

  // 따라 그리기(명세 9단계, `Tracing.swift`).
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
    // 문서는 갤러리에서 고를 때 연다(`open`). 그 전까지 자리만 채운다.
    character = .new(id: "캐릭터1")
  }

  /// 문서와 상관없는 것(브러시·프리셋)을 읽는다.
  func load() async {
    brushes = await store.loadBrushes() ?? Brush.presets
    presets = await store.loadPresets() ?? PresetLibrary()
    let saved = UserDefaults.standard.string(forKey: "brushID").flatMap(UUID.init(uuidString:))
    brushID = brushes.first { $0.id == saved }?.id ?? brushes[0].id
    await updateTip()
  }

  /// 캔버스에 열린 문서 — 장면·미술·물건 설정·모작 문서가 열려 있으면 그것, 아니면 설정화.
  var page: any LayeredDocument {
    get {
      if let scene { return scene }
      if let world { return world }
      if let design { return design }
      if let study { return study }
      return character
    }
    set {
      if let s = newValue as? SceneDocument {
        scene = s
      } else if let w = newValue as? WorldDocument {
        world = w
      } else if let d = newValue as? DesignDocument {
        design = d
      } else if let m = newValue as? StudyDocument {
        study = m
      } else if let c = newValue as? CharacterDocument {
        character = c
      }
    }
  }

  var isScene: Bool { scene != nil }
  var isWorld: Bool { world != nil }
  var isDesign: Bool { design != nil }
  var isStudy: Bool { study != nil }
  /// 캐릭터 설정화(정면·옆·뒤)가 열려 있는지.
  var isSheet: Bool { scene == nil && world == nil && design == nil && study == nil }

  /// 위쪽 줄에 적는 지금 스케치 이름.
  var pageName: String {
    scene?.name ?? world?.name ?? design?.name ?? study?.name ?? character.id
  }

  var content: Renderer.Content {
    Renderer.Content(
      layers: page.layers, guideVisible: page.guideVisible, guideOpacity: page.guideOpacity,
      underlayVisible: study.map(\.showsOriginalUnderCanvas) ?? underlay?.isVisible ?? false,
      underlayOpacity: study?.originalOpacity ?? underlay?.opacity ?? 1, view: pictureView)
  }

  /// 열린 문서를 저장소에서 가리키는 값.
  var pageRef: SketchRef {
    if let scene { return .scene(scene.id) }
    if let world { return .world(world.id) }
    if let design { return .design(design.id) }
    if let study { return .study(study.id) }
    return .character(character.id)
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
    pageGeneration += 1
    studyOriginal = nil
    do {
      try renderer.reset(width: width, height: height)
      return true
    } catch {
      message = "캔버스를 만들지 못했습니다: \(error.localizedDescription)"
      return false
    }
  }

  private func didOpenPage() {
    isEditingPerspective = false
    livePerspective = nil
    placing = nil
    placement = nil
    lasso = nil
    lassoFrame = nil
    // 칠할 영역·대칭은 그 스케치에서만 쓴다(명세 10단계). 렌더러의 영역 마스크는 캔버스를 비울 때 함께 걷혔다.
    paintRegion = nil
    mirrorEnabled = false
    liveMirrorX = nil
    guideIsPreview = false
    cameraGesture = nil
    liveCamera = nil
    canvasView?.updateInputMode()
    refreshGuide()
    refreshUndo()
    canvasView?.fit()
    canvasView?.updateHandles()
    redraw()
  }

  private func showSheet(of id: String) async {
    let loaded = await store.load(id)
    guard resetCanvas(width: Format.canvasWidth, height: Format.canvasHeight) else { return }
    character = loaded?.0 ?? .new(id: id)
    scene = nil
    world = nil
    design = nil
    study = nil
    for layer in character.layers {
      try? renderer.setLayer(layer.id, image: loaded?.1[layer.id].flatMap(PNG.decode))
    }
    documentDirty = loaded == nil
    await showPictures(for: .character(id))
    didOpenPage()
  }

  @discardableResult
  private func showScene(_ id: String) async -> Bool {
    guard var loaded = await store.loadScene(id) else {
      message = "장면을 열지 못했습니다"
      return false
    }
    // 처음 여는 새 장면과 카메라 값이 들어오기 전 장면은 빠른 구도로 카메라를 잡아 둔다 — 손동작이 그 값에서 시작한다.
    // 따라 그리기 장면은 카메라를 두지 않는다(명세 9단계).
    let filledCamera = !loaded.0.isTracing && loaded.0.fillCamera()
    let size = loaded.0.canvasSize
    guard resetCanvas(width: size.width, height: size.height) else { return false }
    scene = loaded.0
    world = nil
    design = nil
    study = nil
    for layer in loaded.0.layers {
      try? renderer.setLayer(layer.id, image: loaded.1[layer.id].flatMap(PNG.decode))
    }
    await showUnderlay(loaded.0.underlay, for: .scene(id))
    documentDirty = filledCamera
    await showPictures(for: .scene(id))
    didOpenPage()
    return true
  }

  @discardableResult
  private func showWorld(_ id: String) async -> Bool {
    guard let loaded = await store.loadWorld(id) else {
      message = "미술 설정을 열지 못했습니다"
      return false
    }
    let size = loaded.0.canvasSize
    guard resetCanvas(width: size.width, height: size.height) else { return false }
    scene = nil
    design = nil
    study = nil
    world = loaded.0
    worldFraming = makeWorldFraming(for: loaded.0)
    for layer in loaded.0.layers {
      try? renderer.setLayer(layer.id, image: loaded.1[layer.id].flatMap(PNG.decode))
    }
    await showUnderlay(loaded.0.underlay, for: .world(id))
    documentDirty = false
    await showPictures(for: .world(id))
    didOpenPage()
    return true
  }

  @discardableResult
  private func showDesign(_ id: String) async -> Bool {
    guard let loaded = await store.loadDesign(id) else {
      message = "물건 설정을 열지 못했습니다"
      return false
    }
    guard resetCanvas(width: Format.canvasWidth, height: Format.canvasHeight) else { return false }
    scene = nil
    world = nil
    study = nil
    design = loaded.0
    for layer in loaded.0.layers {
      try? renderer.setLayer(layer.id, image: loaded.1[layer.id].flatMap(PNG.decode))
    }
    documentDirty = false
    await showPictures(for: .design(id))
    didOpenPage()
    return true
  }

  @discardableResult
  private func showStudy(_ id: String) async -> Bool {
    guard let loaded = await store.loadStudy(id) else {
      message = "모작 문서를 열지 못했습니다"
      return false
    }
    let size = loaded.0.canvasSize
    guard resetCanvas(width: size.width, height: size.height) else { return false }
    scene = nil
    world = nil
    design = nil
    study = loaded.0
    for layer in loaded.0.layers {
      try? renderer.setLayer(layer.id, image: loaded.1[layer.id].flatMap(PNG.decode))
    }
    await showStudyOriginal(loaded.0)
    documentDirty = false
    await showPictures(for: .study(id))
    didOpenPage()
    return true
  }

  /// 원본을 트레이싱의 밑그림(렌더러)과 모작의 왼쪽 판에 올린다. 못 읽으면 원본 없이 연다 — 그린 레이어는 그대로 고칠 수 있게.
  private func showStudyOriginal(_ study: StudyDocument) async {
    let side = Self.studyOriginalSide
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
    studyOriginal = UIImage(cgImage: image)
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
      switch ref {
      case .character(let id):
        await showSheet(of: id)
        opened = true
      case .scene(let id):
        opened = await showScene(id)
      case .world(let id):
        opened = await showWorld(id)
      case .design(let id):
        opened = await showDesign(id)
      case .study(let id):
        opened = await showStudy(id)
      }
    }
    return opened
  }

  /// 책으로 돌아갈 때 — 저장을 마치고, 큰 레이어 텍스처를 놓는다.
  func close() async {
    isSwitching = true
    defer { isSwitching = false }
    await saveNow()
    isEditingProportions = false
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

  // MARK: 장면

  var sceneSettings: SceneSettings { scene?.settings ?? SceneSettings() }

  /// 구도선·바닥 원근선처럼 마네킹과 카메라를 옮기지 않는 설정.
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

  // MARK: 장면 카메라 (명세 「구도 잡기와 그리기」)

  /// 구도 잡기 상태의 장면이 열려 있는지. 이때 캔버스 위 손동작은 카메라를 움직이고 그림은 그려지지 않는다.
  var isFramingScene: Bool { scene?.mode == .framing && scene?.isTracing != true }

  /// 지금 카메라 — 끄는 중이면 끄는 값.
  var sceneCamera: SceneCameraState? {
    liveCamera ?? scene.map { $0.settings.resolvedCamera(proportions: $0.proportions) }
  }

  /// 모션·빠른 구도·렌즈는 구도 잡기에서만 바꾼다 — 그리기에서 바꾸면 이미 그린 그림 아래에서 가이드가 움직인다.
  private func changeCamera(_ change: (inout SceneSettings, ProportionSet) -> Void) {
    guard isFramingScene, let proportions = scene?.proportions else { return }
    endCameraGesture()
    updateSceneSettings { change(&$0, proportions) }
  }

  func setSceneMotion(_ motion: Motion) {
    changeCamera { $0.setMotion(motion, proportions: $1) }
  }

  /// 빠른 구도. 주지 않은 값은 지금 것을 쓴다 — 방향은 손으로 돌려 둔 지금 카메라 방향.
  func applyQuickFraming(
    shot: ShotSize? = nil, angle: CameraAngle? = nil, direction: Double? = nil
  ) {
    let current = sceneCamera?.direction
    changeCamera { settings, proportions in
      settings.applyQuick(
        shot: shot ?? settings.shot, angle: angle ?? settings.angle,
        direction: direction ?? current ?? settings.direction, proportions: proportions)
    }
  }

  func setSceneLens(_ lens: Lens) {
    changeCamera { $0.setLens(lens, proportions: $1) }
  }

  /// 캔버스 위 손동작 하나(손가락을 대고 뗄 때까지). 손동작 함수가 시작 카메라와 쌓인 양을 받으므로 여기서 쌓는다.
  private struct CameraGesture {
    let control: CameraControl
    var start: SceneCameraState
    var orbit = CGVector.zero
    var pan = CGVector.zero
    var scale = 1.0
    var rotation = 0.0

    var camera: SceneCameraState {
      let turned = control.orbit(start, by: orbit)
      return control.pan(control.roll(control.zoom(turned, by: scale), by: rotation), by: pan)
    }

    mutating func rebase() {
      start = camera
      (orbit, pan, scale, rotation) = (.zero, .zero, 1, 0)
    }
  }

  func beginCameraGesture() {
    guard isFramingScene, cameraGesture == nil, let scene,
      let camera = scene.settings.camera
    else { return }
    cameraGesture = CameraGesture(
      control: CameraControl(settings: scene.settings, proportions: scene.proportions),
      start: camera)
  }

  /// 끄는 양을 더한다. 이동량은 화면에 보이는 프레임의 짧은 변에 대한 비율, 배율은 곱, 돌림은 도(시계 방향 +).
  func moveCamera(
    orbit: CGVector = .zero, pan: CGVector = .zero, scale: Double = 1, rotation: Double = 0
  ) {
    guard var gesture = cameraGesture, let scene else { return }
    var settings = scene.settings
    gesture.orbit.dx += orbit.dx
    gesture.orbit.dy += orbit.dy
    gesture.pan.dx += pan.dx
    gesture.pan.dy += pan.dy
    gesture.scale *= scale
    gesture.rotation += rotation
    cameraGesture = gesture
    let camera = gesture.camera
    guard camera != liveCamera else { return }
    liveCamera = camera
    settings.camera = camera
    guideIsPreview = true
    requestGuide(.scene(settings, scene.proportions, preview: true))
  }

  /// 손가락 수가 바뀌면(한 손가락 돌기 → 두 손가락 옮기기) 쌓인 양을 지금 카메라에 굳히고 새로 쌓는다.
  func rebaseCameraGesture() {
    cameraGesture?.rebase()
  }

  /// 손을 뗐을 때 — 끄던 값을 장면에 넣고 가이드를 정식 해상도로 다시 그린다.
  func endCameraGesture() {
    guard let gesture = cameraGesture else { return }
    cameraGesture = nil
    liveCamera = nil
    let camera = gesture.camera
    if scene?.settings.camera != camera {
      scene?.settings.camera = camera
      documentChanged()
    }
    guideIsPreview = false
    refreshGuide()
  }

  /// 「이 구도로 그리기」 — 카메라를 고정하고 펜슬로 그린다.
  func startDrawingScene() {
    guard isFramingScene else { return }
    endCameraGesture()
    scene?.mode = .drawing
    documentChanged()
    canvasView?.updateInputMode()
  }

  /// 그리기 → 구도(상태 전환의 「구도」). 그린 그림이 있으면 화면이 먼저 묻는다(`sceneHasDrawing()`).
  func reframeScene() {
    guard let scene, scene.mode == .drawing else { return }
    settleStroke()
    self.scene?.mode = .framing
    documentChanged()
    canvasView?.updateInputMode()
  }

  /// 그림 레이어(숨긴 것 포함)에 칠한 픽셀이 하나라도 있는지.
  func sceneHasDrawing() -> Bool {
    settleStroke()
    guard !isSheet else { return false }
    return page.layers.contains { layer in
      guard let bytes = renderer.layerBytes(layer.id) else { return false }
      // RGBA 바이트를 네 개씩 묶어 읽으면 알파는 맨 위 바이트다(리틀 엔디언).
      return bytes.withUnsafeBytes { raw in
        raw.bindMemory(to: UInt32.self).contains { $0 >> 24 != 0 }
      }
    }
  }

  // MARK: 장면 몸 (명세 4단계 「장면」 — 「몸 ▾」)

  /// 몸은 모션·렌즈처럼 구도 잡기에서만 바꾼다 — 그리기에서 바꾸면 이미 그린 그림 아래에서 마네킹이 움직인다.
  /// 카메라는 `SceneDocument.setProportions`가 새 몸에 맞춘다. 되돌리기 기록에는 넣지 않는다(장면 설정 바꾸기와 같다).
  /// `preview`면 슬라이더를 끄는 동안이라 가벼운 미리보기 가이드를 깔고, 손을 떼면 `endProportionDrag`가 정식으로 다시 그린다.
  private func changeSceneBody(preview: Bool = false, _ change: (inout ProportionSet) -> Void) {
    guard isFramingScene else { return }
    endCameraGesture()
    guard var scene else { return }
    var proportions = scene.proportions
    change(&proportions)
    guard proportions != scene.proportions else { return }
    scene.setProportions(proportions)
    self.scene = scene
    if preview {
      guideIsPreview = true
      requestGuide(.scene(scene.settings, scene.proportions, preview: true))
    } else {
      guideIsPreview = false
      refreshGuide()
    }
    documentChanged()
  }

  /// 명세: 등신을 바꾸면 그 등신의 기본값으로 다시 깐다(체형·과장은 그대로). 고친 비율을 버려도 되는지는 화면이 먼저 묻는다
  /// (`sceneHeadsChangeDiscardsEdits`).
  func setSceneHeads(_ heads: Double) {
    guard let current = scene?.proportions.heads, heads != current else { return }
    changeSceneBody { $0.changeHeads(to: heads) }
  }

  /// 장면의 등신을 바꾸면 고친 비율(옮겨 올 때 복사한 캐릭터 비율, 입힌 프리셋 등)이 기본값으로 돌아가는지.
  var sceneHeadsChangeDiscardsEdits: Bool { scene.map { !$0.proportions.isDefault } ?? false }

  func setSceneBuild(_ build: ProportionSet.Build) {
    changeSceneBody { $0.setBuild(build) }
  }

  /// 과장 슬라이더를 끄는 동안.
  func dragSceneExaggeration(_ value: Double) {
    changeSceneBody(preview: true) { $0.setExaggeration(value) }
  }

  // MARK: 기초선 · 구도 가이드

  /// 명세: 등신을 바꾸면 그 등신의 기본값으로 다시 깐다. 고친 비율을 버려도 되는지는 화면이 먼저 묻는다
  /// (`headsChangeDiscardsEdits`).
  func setHeads(_ heads: Double) {
    guard isSheet, heads != character.heads else { return }
    var proportions = character.proportions
    proportions.changeHeads(to: heads)
    applyProportions(proportions)
  }

  /// 등신을 바꾸면 고친 비율이 기본값으로 돌아가는지.
  var headsChangeDiscardsEdits: Bool { !character.proportions.isDefault }

  func setGuideVisible(_ visible: Bool) {
    page.guideVisible = visible
    documentChanged()
  }

  func setGuideOpacity(_ opacity: Double) {
    page.guideOpacity = min(max(opacity, 0), 1)
    documentChanged()
  }

  func refreshGuide() {
    if let scene, scene.isTracing {
      requestGuide(.tracingScene(scene.settings))
    } else if let scene {
      var settings = scene.settings
      if let liveCamera { settings.camera = liveCamera }
      requestGuide(.scene(settings, scene.proportions, preview: false))
    } else if var world {
      // 격자를 고치는 동안에는 화면 위 겹침이 격자를 따라 그리므로 가이드 그림에서는 뺀다 — 두 겹으로 보이지 않게.
      if isEditingPerspective {
        world.perspective = world.resolvedPerspective
        world.perspective?.isVisible = false
      }
      requestGuide(.world(world))
    } else if let design {
      requestGuide(.design(design))
    } else if isStudy {
      // 모작 문서에는 가이드가 없다(명세 11단계). 캔버스를 비울 때 걷힌 그대로 둔다.
      return
    } else {
      requestGuide(.sheet(character.proportions, preview: false))
    }
  }

  /// 「⋯ › 크기 바꾸기」(명세 8단계) — 기초선만 그 크기로 다시 깐다. 그린 그림은 그대로다. 되돌리기 기록에는 넣지 않는다
  /// (구도선 종류 바꾸기처럼 문서 설정이다).
  func setDesignSize(_ size: Double) {
    guard var document = design, document.size != size, size > 0 else { return }
    document.size = size
    design = document
    refreshGuide()
    documentChanged()
  }

  /// 「⋯ › 분류 바꾸기」(명세 8단계). 기초선·그림은 그대로다.
  func setDesignCategory(_ category: ObjectCategory) {
    guard design != nil, design?.category != category else { return }
    design?.category = category
    documentChanged()
  }

  /// 「⋯ › 놓이는 곳」에서 미술 설정 하나를 켜고 끈다(명세 8단계).
  func setDesignPlaced(_ placed: Bool, in worldID: String, bookWorldIDs: [String]) {
    guard var document = design else { return }
    document.setPlaced(placed, in: worldID, bookWorldIDs: bookWorldIDs)
    guard document != design else { return }
    design = document
    documentChanged()
  }

  /// 세계관 스케치의 구도선 종류. 그림은 움직이지 않으므로 그리는 중에도 바꾼다.
  func setWorldComposition(_ grid: CompositionGrid) {
    guard world != nil, world?.composition != grid else { return }
    world?.composition = grid
    refreshGuide()
    documentChanged()
  }

  /// 메인 스레드 밖에서 그릴 기초선·구도 가이드 한 장.
  private enum GuideJob: Sendable {
    /// `preview`면 끄는 동안 깔 작은 그림.
    case sheet(ProportionSet, preview: Bool)
    case scene(SceneSettings, ProportionSet, preview: Bool)
    /// 따라 그리기 장면(명세 9단계): 구도선만.
    case tracingScene(SceneSettings)
    case world(WorldDocument)
    case design(DesignDocument)

    /// 끄는 동안의 미리보기 배율. 화면에 맞춘 설정화·장면이 기기 픽셀로 이 정도라 맞춘 상태에서는 흐려 보이지 않는다.
    nonisolated static let previewScale = 1.0 / 3

    nonisolated var isPreview: Bool {
      switch self {
      case .sheet(_, let preview), .scene(_, _, let preview): preview
      case .tracingScene, .world, .design: false
      }
    }

    nonisolated func render() -> (rgba: [UInt8], width: Int, height: Int) {
      switch self {
      case .sheet(let proportions, let preview):
        return GuideImage.render(proportions: proportions, scale: preview ? Self.previewScale : 1)
      case .scene(let settings, let proportions, let preview):
        // 카메라를 끄는 동안 3840 px 전체를 매번 CoreGraphics로 그리고 텍스처에 올리면 한 장에 수십 ms가 걸려
        // 손을 늦게 따라온다. 끄는 동안은 3분의 1 크기(픽셀 수 9분의 1)로 그려 캔버스에 늘려 깔고, 손을 떼면 정식으로 그린다.
        var image = SceneGuideImage.render(
          sceneGuide(settings, proportions: proportions), scale: preview ? Self.previewScale : 1)
        ReferenceGuideImage.overlay(
          settings.reference, canvas: settings.aspect.canvasSize, on: &image)
        return image
      case .tracingScene(let settings):
        return SceneGuideImage.render(tracingSceneGuide(settings))
      case .world(let world):
        var image = WorldGuideImage.render(world)
        PerspectiveGridImage.overlay(
          world.resolvedPerspective, canvas: world.canvasSize, on: &image)
        ReferenceGuideImage.overlay(world.reference, canvas: world.canvasSize, on: &image)
        return image
      case .design(let design):
        return DesignGuideImage.render(design)
      }
    }
  }

  /// 슬라이더나 손잡이를 끄는 동안 값이 쉬지 않고 바뀌어도 메인 스레드 밖에서 한 번에 하나만 그리고,
  /// 그동안 들어온 것 중 마지막 것으로 한 번 더 그린다 — 화면이 끊기지 않고 늦게 따라가지도 않게.
  private func requestGuide(_ job: GuideJob) {
    pendingGuide = job
    guard guideWorker == nil else { return }
    guideWorker = Task {
      while let job = pendingGuide {
        pendingGuide = nil
        let generation = pageGeneration
        #if DEBUG
          let started = ContinuousClock.now
        #endif
        let image = await Task.detached(priority: .userInitiated) { job.render() }.value
        guard generation == pageGeneration else { continue }
        if job.isPreview {
          try? renderer.setGuidePreview(rgba: image.rgba, width: image.width, height: image.height)
        } else {
          try? renderer.setGuide(rgba: image.rgba, width: image.width, height: image.height)
          // 그사이 새로 끌기 시작했으면 걷지 않는다 — 걷으면 다음 미리보기까지 옛 기초선이 한 번 비친다.
          if pendingGuide == nil { renderer.clearGuidePreview() }
        }
        #if DEBUG
          // 텍스처에 올리는 데까지 잰다 — 화면에 보이기까지 손을 따라오는 데 드는 시간이라서.
          guideTimingsForDemo.append((job.isPreview, ContinuousClock.now - started))
        #endif
        redraw()
      }
      guideWorker = nil
    }
  }

  // MARK: 참고 그림 (명세 6단계)

  /// 열린 장면·세계관의 밑깔림.
  var underlay: ReferenceUnderlay? { scene?.underlay ?? world?.underlay }

  /// 열린 장면·세계관의 참고 구도.
  var referenceGuide: ReferenceGuide? { scene?.settings.reference ?? world?.reference }

  /// 문서를 열 때 캔버스를 비운 뒤 부른다. 그림 파일을 못 읽으면 밑깔림 없이 연다(문서의 값은 그대로 둔다).
  private func showUnderlay(_ underlay: ReferenceUnderlay?, for ref: SketchRef) async {
    guard let underlay, let data = await store.loadUnderlay(underlay.fileName, for: ref) else {
      return
    }
    try? renderer.setUnderlay(PNG.decode(data))
  }

  func setUnderlayVisible(_ visible: Bool) {
    if scene?.underlay != nil {
      scene?.underlay?.isVisible = visible
    } else if world?.underlay != nil {
      world?.underlay?.isVisible = visible
    } else {
      return
    }
    documentChanged()
  }

  func setUnderlayOpacity(_ opacity: Double) {
    let value = min(max(opacity, 0), 1)
    if scene?.underlay != nil {
      scene?.underlay?.opacity = value
    } else if world?.underlay != nil {
      world?.underlay?.opacity = value
    } else {
      return
    }
    documentChanged()
  }

  /// 참고 구도만 숨기고 보인다. 가이드의 다른 선은 그대로다.
  func setReferenceGuideVisible(_ visible: Bool) {
    if scene?.settings.reference != nil {
      updateSceneSettings { $0.reference?.isVisible = visible }
    } else if world?.reference != nil {
      world?.reference?.isVisible = visible
      refreshGuide()
      documentChanged()
    }
  }

  // MARK: 비율 (명세 3단계)

  /// 장면에서는 손잡이가 없다 — 마네킹은 비율을 따르기만 한다.
  var editsProportions: Bool { isEditingProportions && isSheet }

  func setEditingProportions(_ on: Bool) {
    settleStroke()
    isEditingProportions = on
    // 기초선을 숨긴 채로는 무엇을 끄는지 보이지 않는다.
    if on, isSheet, !character.guideVisible { setGuideVisible(true) }
    canvasView?.updateHandles()
    redraw()
  }

  /// 손잡이·슬라이더를 끄는 동안. 값은 `ProportionSet.set`으로만 바꿔 범위·순서를 지키고,
  /// 기초선은 가벼운 미리보기로 따라온다. 되돌리기 기록에는 넣지 않는다(명세 1단계: 획·레이어 단위).
  func dragProportion(_ measure: ProportionSet.Measure, to value: Double) {
    guard isSheet else { return }
    var proportions = character.proportions
    proportions.set(measure, to: value)
    guard proportions != character.proportions else { return }
    character.proportions = proportions
    guideIsPreview = true
    requestGuide(.sheet(proportions, preview: true))
    proportionsChanged()
  }

  /// 손을 뗐을 때 — 끄는 동안 미리보기를 깔았으면 정식 기초선으로 다시 그린다.
  func endProportionDrag() {
    guard guideIsPreview else { return }
    guideIsPreview = false
    refreshGuide()
  }

  /// 숫자 칸·버튼처럼 한 번에 바뀌는 값.
  func setProportion(_ measure: ProportionSet.Measure, to value: Double) {
    dragProportion(measure, to: value)
    endProportionDrag()
  }

  /// 비율 전체를 바꾼다(프리셋 입히기, 파일 불러오기, 기본값으로, 등신 바꾸기).
  func applyProportions(_ proportions: ProportionSet) {
    guard isSheet else { return }
    guideIsPreview = false
    guard proportions != character.proportions else {
      refreshGuide()
      return
    }
    character.proportions = proportions
    refreshGuide()
    proportionsChanged()
  }

  /// 체형을 바꾸면 그 체형의 기본값 위에 사용자가 고친 만큼(차이)을 얹는다(`ProportionSet.setBuild`).
  func setBuild(_ build: ProportionSet.Build) {
    guard isSheet else { return }
    var proportions = character.proportions
    proportions.setBuild(build)
    applyProportions(proportions)
  }

  /// 과장 슬라이더를 끄는 동안 — 비율 손잡이처럼 가벼운 미리보기 기초선을 깐다.
  func dragExaggeration(_ value: Double) {
    guard isSheet else { return }
    var proportions = character.proportions
    proportions.setExaggeration(value)
    guard proportions != character.proportions else { return }
    character.proportions = proportions
    guideIsPreview = true
    requestGuide(.sheet(proportions, preview: true))
    proportionsChanged()
  }

  func resetProportions() {
    var proportions = character.proportions
    proportions.resetToDefaults()
    applyProportions(proportions)
  }

  private func proportionsChanged() {
    documentDirty = true
    scheduleSave()
    canvasView?.updateHandles()
  }

  /// 실패하면 그 까닭을 돌려주고 아무것도 바꾸지 않는다.
  func savePreset(named name: String) async -> String? {
    guard presets.add(name: name, proportions: character.proportions) != nil else {
      return "프리셋 이름을 적어 주세요"
    }
    await savePresets()
    return nil
  }

  /// 값을 복사해 입힌다 — 나중에 프리셋을 고치거나 지워도 이 캐릭터(또는 장면)는 그대로다.
  func applyPreset(_ id: UUID) {
    guard let preset = presets.preset(id), let proportions = presets.apply(id) else { return }
    if isScene {
      guard isFramingScene else { return }
      changeSceneBody { $0 = proportions }
    } else {
      applyProportions(proportions)
    }
    message = "「\(preset.name)」 비율을 입혔습니다"
  }

  func renamePreset(_ id: UUID, to name: String) async -> String? {
    guard presets.rename(id, to: name) != nil else { return "프리셋 이름을 적어 주세요" }
    await savePresets()
    return nil
  }

  func deletePreset(_ id: UUID) async {
    presets.remove(id)
    await savePresets()
  }

  private func savePresets() async {
    do {
      try await store.savePresets(presets)
    } catch {
      message = "프리셋을 저장하지 못했습니다: \(error.localizedDescription)"
    }
  }

  /// 「비율 불러오기」. 남이 쓴 파일이라 규칙을 어기면 고쳐 읽지 않고, 그 까닭을 돌려주며 아무것도 바꾸지 않는다.
  func importProportions(from url: URL) -> String? {
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    guard let data = try? Data(contentsOf: url) else { return "파일을 읽지 못했습니다" }
    return importProportions(data)
  }

  func importProportions(_ data: Data) -> String? {
    do {
      let (id, proportions) = try ProportionsFile.decode(data)
      applyProportions(proportions)
      message =
        id == character.id ? "비율을 불러왔습니다" : "「\(id)」의 비율을 불러왔습니다"
      return nil
    } catch {
      return error.message
    }
  }

  // MARK: 획

  /// 펜을 뗀 뒤 펜슬이 필압 확정값을 보내 주기를 기다리는 시간. 이 안에 온 값은 반영하고, 지나면 획을 레이어에
  /// 합친 뒤 늦게 온 값은 버린다 — 합친 뒤에 고치려면 레이어를 되돌려 다시 합쳐야 해서, 그만한 값어치가 없다.
  /// 기다리는 동안에도 획은 화면에 그대로 보이고, 다음 획·되돌리기·레이어 조작·저장이 오면 그 자리에서 합친다.
  static let forceSettleWindow: Duration = .milliseconds(500)

  func beginStroke() -> Bool {
    settleStroke()
    // 구도 잡기 중에는 그리지 않는다 — 그린 그림은 카메라를 따라 움직이지 않으므로. 놓기 동안과 올가미도 그리지 않는다.
    guard !isSwitching, !isFramingScene, placing == nil, tool != .lasso, let layer = activeLayer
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
    // 대칭 축은 획을 시작한 자리로 고른다(설정화·메카·소품은 그 칸의 축).
    if stroke.inputs.isEmpty, let first = samples.first {
      renderer.setStrokeMirror(mirrorAxis(forStrokeAt: first.input.location))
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
    let sceneSnapshot = scene
    let worldSnapshot = world
    let designSnapshot = design
    let studySnapshot = study
    let characterSnapshot = character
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
      if let sceneSnapshot {
        try await store.saveScene(
          sceneSnapshot, layers: layers, pictures: pictures, thumbnail: thumbnail)
      } else if let worldSnapshot {
        try await store.saveWorld(
          worldSnapshot, layers: layers, pictures: pictures, thumbnail: thumbnail)
      } else if let designSnapshot {
        try await store.saveDesign(
          designSnapshot, layers: layers, pictures: pictures, thumbnail: thumbnail)
      } else if let studySnapshot {
        try await store.saveStudy(
          studySnapshot, layers: layers, pictures: pictures, thumbnail: thumbnail)
      } else {
        try await store.save(
          characterSnapshot, layers: layers, pictures: pictures, thumbnail: thumbnail)
      }
    } catch {
      message = "저장하지 못했습니다: \(error.localizedDescription)"
      // 고쳐짐 표시를 되살려야 다음 편집이나 앱이 뒤로 갈 때의 저장이 다시 시도한다.
      // 바로 다시 예약하지 않는 건, 디스크가 찬 동안 실패와 알림이 끝없이 되풀이되기 때문이다.
      // 그사이 다른 문서가 열렸으면 그 문서에 붙이지 않는다.
      if sceneSnapshot?.id == scene?.id, worldSnapshot?.id == world?.id,
        designSnapshot?.id == design?.id, studySnapshot?.id == study?.id,
        characterSnapshot.id == character.id
      {
        dirtyLayers.formUnion(layers.keys)
        dirtyOriginals.formUnion(originals)
        documentDirty = true
      }
    }
  }

  /// 갤러리 썸네일 재료: 보이는 그림 레이어를 줄여 합친 것과, 그림이 없을 때 옅게 깔 가이드.
  private func thumbnailInput() -> Thumbnailer.Input {
    let guide: Thumbnailer.Guide
    if let scene, scene.isTracing {
      guide = .tracingScene(scene.settings)
    } else if let scene {
      guide = .scene(scene.settings, scene.proportions)
    } else if let world {
      guide = .world(world)
    } else if let design {
      guide = .design(design)
    } else if let study {
      // 원본 파일은 저장하는 actor 쪽에서 읽는다(그린 것이 없을 때만).
      let original =
        StudyDocument.isValidOriginalFileName(study.originalFileName)
        ? store.folder.studyDir(study.id)?.appending(path: study.originalFileName) : nil
      guide = .study(study, original: original)
    } else {
      guide = .sheet(character.proportions)
    }
    return Thumbnailer.Input(
      drawing: renderer.thumbnailDrawing(layers: page.layers, scale: guide.scale), guide: guide)
  }

  /// 앱이 뒤로 갈 때 — 저장이 끝날 때까지 iOS가 앱을 멈추지 않게 시간을 받아 둔다.
  func saveInBackground() async {
    let task = UIApplication.shared.beginBackgroundTask(withName: "save")
    await saveNow()
    UIApplication.shared.endBackgroundTask(task)
  }

  // MARK: 추출

  func export() async {
    if isDesign {
      await shareDesign()
      return
    }
    if !isSheet {
      await sharePage()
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

  /// 칸별 PNG와 `proportions.json`(명세 3단계)을 `<교환 폴더>/<id>/`에 쓴다.
  func exportPanels(to folder: URL) async throws -> [String] {
    await saveNow()
    // ②·③ 보기면 그림 레이어는 펜슬 자리만 넣는다(명세 9단계 「추출」). 파일 크기·형식은 그대로다.
    guard isSheet, let flat = renderer.flattenedBytes(layers: character.layers, view: pictureView)
    else {
      throw CocoaError(.fileWriteUnknown)
    }
    let id = character.id
    let proportions = try ProportionsFile.encode(id: id, character.proportions)
    return try await Task.detached(priority: .userInitiated) {
      let panels = Format.panels.compactMap { panel -> (fileName: String, data: Data)? in
        let bytes = cropRGBA(flat, width: Format.canvasWidth, rect: panel.rect)
        guard
          let png = PNG.encode(
            rgba: bytes, width: Int(panel.rect.width), height: Int(panel.rect.height))
        else { return nil }
        return (panel.fileName, png)
      }
      return try ExchangeFolder.write(
        files: panels + [(ProportionsFile.fileName, proportions)], characterID: id, to: folder)
    }.value
  }

  /// 장면·세계관 하나 = 프레임 크기 투명 PNG 한 장. 교환 폴더가 아니라 공유 시트로 내보낸다(명세 4단계 「추출」).
  private func sharePage() async {
    guard !isSheet else { return }
    isExporting = true
    defer { isExporting = false }
    guard let png = await scenePNG() else {
      message = "추출하지 못했습니다"
      return
    }
    // 파일 이름이 공유 시트와 파일 앱에 그대로 보이므로 스케치 이름을 쓰되, 경로 문자는 바꾼다.
    let name = pageName.map { "/:\\".contains($0) ? "-" : $0 }
    let dir = FileManager.default.temporaryDirectory.appending(
      path: "SceneExport", directoryHint: .isDirectory)
    do {
      try? FileManager.default.removeItem(at: dir)
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      let url = dir.appending(path: "\(String(name)).png")
      try png.write(to: url, options: .atomic)
      shareFiles = [url]
    } catch {
      message = "추출하지 못했습니다: \(error.localizedDescription)"
    }
  }

  /// 물건 설정: 칸별 투명 PNG 세 장(`front.png` · `side.png` · `top.png`)을 공유 시트로 내보낸다(명세 8단계).
  /// 교환 폴더(fantasia와의 약속)에는 쓰지 않는다. 기초선은 넣지 않는다.
  private func shareDesign() async {
    guard let design else { return }
    settleStroke()
    isExporting = true
    defer { isExporting = false }
    guard let flat = renderer.flattenedBytes(layers: design.layers, view: pictureView),
      flat.count == Format.canvasWidth * Format.canvasHeight * 4
    else {
      message = "추출하지 못했습니다"
      return
    }
    let files = await Task.detached(priority: .userInitiated) {
      DesignView.allCases.compactMap { view -> (fileName: String, data: Data)? in
        let rect = view.rect
        let bytes = cropRGBA(flat, width: Format.canvasWidth, rect: rect)
        return PNG.encode(rgba: bytes, width: Int(rect.width), height: Int(rect.height))
          .map { (view.fileName, $0) }
      }
    }.value
    guard files.count == DesignView.allCases.count else {
      message = "추출하지 못했습니다"
      return
    }
    // 공유 시트와 파일 앱에는 파일 이름만 보이므로, 스케치 이름의 폴더에 둔다(경로 문자는 바꾼다).
    let name = String(design.name.map { "/:\\".contains($0) ? "-" : $0 })
    let dir = FileManager.default.temporaryDirectory.appending(
      path: "DesignExport", directoryHint: .isDirectory)
    do {
      try? FileManager.default.removeItem(at: dir)
      let folder = dir.appending(path: name, directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      var urls: [URL] = []
      for file in files {
        let url = folder.appending(path: file.fileName)
        try file.data.write(to: url, options: .atomic)
        urls.append(url)
      }
      shareFiles = urls
    } catch {
      message = "추출하지 못했습니다: \(error.localizedDescription)"
    }
  }

  /// 보이는 그림 레이어만 합친다. 구도 가이드·구도선은 넣지 않는다.
  private func scenePNG() async -> Data? {
    guard !isSheet, let flat = renderer.flattenedBytes(layers: page.layers, view: pictureView)
    else {
      return nil
    }
    let (width, height) = (Int(renderer.canvasSize.width), Int(renderer.canvasSize.height))
    guard flat.count == width * height * 4 else { return nil }
    return await Task.detached(priority: .userInitiated) {
      PNG.encode(rgba: flat, width: width, height: height)
    }.value
  }

  #if DEBUG
    /// 기초선을 그리는 데 걸린 시간(미리보기인지, 걸린 시간). 끄는 동안 미리보기가 값어치 있는지 재려고 쓴다.
    @ObservationIgnored var guideTimingsForDemo: [(preview: Bool, duration: Duration)] = []

    var isRenderingGuideForDemo: Bool { guideWorker != nil }

    /// 시연 장면은 정해진 id(`demo-…`)로 서재 밖에 새로 만들어 연다 — 사용자의 장면 스케치와 섞이거나 지워지지 않게.
    /// 실패하면 그 까닭을 돌려준다.
    func openFreshDemoScene(
      _ id: String, name: String, aspect: FrameAspect = .wide,
      proportions: ProportionSet = .defaults(heads: Format.headsDefault)
    ) async -> String? {
      await saveNow()
      try? await store.deleteScene(id)
      var new = SceneDocument.new(name: name, aspect: aspect, proportions: proportions)
      new.id = id
      do {
        try await store.saveScene(new, layers: [:])
      } catch {
        return "장면을 만들지 못했습니다: \(error.localizedDescription)"
      }
      return await open(.scene(id)) ? nil : "장면을 열지 못했습니다"
    }

    /// 저장된 것을 지우고 빈 설정화로 연다 — 시연을 늘 같은 상태에서 시작하려고.
    func openFreshDemoCharacter(_ id: String) async {
      await saveNow()
      try? await store.deleteCharacter(id)
      await showSheet(of: id)
      await saveNow()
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
      addSamples(points.map { StrokeSample(input: $0) })
      finishStroke()
    }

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
      let sheetID = character.id
      if let error = await openFreshDemoScene("demo-scene", name: "데모 장면") {
        message = error
        return
      }
      // 새 장면은 구도 잡기로 열린다. 빠른 구도 그대로 그리기로 넘어간다.
      startDrawingScene()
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
        await open(.character(sheetID))
        await open(.scene(id))
      }
      if let folder, let png = await scenePNG() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? png.write(to: folder.appending(path: "scene.png"), options: .atomic)
        message = "시연 추출: scene.png"
      }
    }
  #endif
}
