import FolioCore
import MetalKit
import SwiftUI
import UIKit

struct CanvasView: UIViewRepresentable {
  let model: EditorModel

  func makeUIView(context: Context) -> CanvasMTKView {
    let view = CanvasMTKView(model: model)
    model.canvasView = view
    view.updateInputMode()
    return view
  }

  func updateUIView(_ view: CanvasMTKView, context: Context) {
    view.requestRedraw()
    view.updateHandles()
  }
}

/// 펜슬은 그리기, 손가락 두 개는 확대·이동. 손가락으로 그리기는 설정에서 켠다(명세 1단계).
/// 장면이 구도 잡기 상태이면 캔버스 위 손동작이 모두 카메라를 움직인다(명세 4단계 조작 표): 펜슬·한 손가락 끌기는 돌기,
/// 두 손가락은 벌리기(거리)·끌기(프레임 안 위치)·돌리기(기울기). 그동안 캔버스 확대·이동과 그리기는 쉰다.
///
/// 펜슬 지연을 줄이려고 MTKView를 직접 그리기 방식(`draw()`)으로 쓴다. 터치가 오면 그 자리에서 그리고,
/// 그 밖의 변경은 다음 화면 갱신(display link)에 한 번 그린다. 어느 쪽이든 한 프레임에 한 번만 그린다.
final class CanvasMTKView: MTKView, MTKViewDelegate, UIGestureRecognizerDelegate {
  private let model: EditorModel
  /// 캔버스 px → 뷰 포인트.
  private var viewTransform = ViewTransform(zoom: 0.2, offset: .zero)
  private var fitted = false
  /// 이 크기에서 바뀌면 다시 맞춘다(`fitAfterResize`).
  private var fitWhenResizedFrom: CGSize?
  private var strokeTouch: UITouch?
  /// 비율 상태의 손잡이. 화면 좌표로 그려 확대해도 크기가 같다.
  private let handleView = ProportionHandleView(frame: .zero)
  private struct HandleDrag {
    let touch: UITouch?
    let handle: ProportionHandle
    /// 잡은 자리(캔버스 px)와 그때의 비율 — 끄는 값은 늘 여기서 잰다.
    let start: CGPoint
    let before: ProportionSet
  }
  private var handleDrag: HandleDrag?
  private var zoomPinch: UIPinchGestureRecognizer!
  private var zoomPan: UIPanGestureRecognizer!
  private let cameraPan = UIPanGestureRecognizer()
  private let cameraPinch = UIPinchGestureRecognizer()
  private let cameraRotation = UIRotationGestureRecognizer()
  /// 카메라 손동작 가운데 지금 진행 중인 것들. 모두 끝나야 손동작 하나가 끝난다.
  private var activeCameraRecognizers: Set<ObjectIdentifier> = []
  /// 카메라 끌기에 지금 닿아 있는 손가락 수, 그리고 두 손가락을 쓴 적이 있는지 — 두 손가락을 뗄 때 먼저 뗀 손가락 탓에
  /// 남은 한 손가락이 카메라를 돌리지 않게 한다.
  private var cameraTouches = 0
  private var cameraUsedTwoFingers = false
  /// 손잡이를 잡는 거리(화면 pt). 손가락 끝보다 조금 작게 둔다 — 선이 붙어 있어도 원하는 선을 고를 수 있게.
  private static let grabRadius: CGFloat = 22

  /// 놓기(명세 9단계): 떠 있는 그림. 펜슬·한 손가락은 옮기고, 두 손가락은 키우고 돌린다(캔버스는 움직이지 않는다).
  private let placementView = PlacementOverlayView(frame: .zero)
  /// 그림에 닿아 있는 손가락·펜슬(먼저 닿은 둘)과 그 직전 자리(캔버스 px).
  private var placeTouches: [UITouch] = []
  private var placeLast: [ObjectIdentifier: CGPoint] = [:]
  /// 올가미: 두르는 중인 점(캔버스 px, 반올림하지 않는다)과 그 펜슬.
  private let lassoView = LassoOverlayView(frame: .zero)
  private var lassoTouch: UITouch?
  private var liveLasso = Lasso()
  /// 그리기 도우미(명세 10단계): 칠할 영역의 움직이는 점선, 좌우 대칭 축과 (미술·장면) 축 손잡이.
  private let regionView = RegionOverlayView(frame: .zero)
  private let mirrorView = MirrorAxisView(frame: .zero)
  /// 대칭 축 손잡이를 잡은 펜슬·손가락.
  private var axisTouch: UITouch?
  /// 모양 그리기: 펜슬이 이 자리(뷰 pt)에 머문 채 `holdDelay`가 지나면 획을 모양으로 바꾼다.
  private var holdAnchor: CGPoint = .zero
  private var holdDeadline: ContinuousClock.Instant?
  private var holdTask: Task<Void, Never>?
  static let holdDelay: Duration = .milliseconds(500)
  /// 이만큼(화면 pt) 안에서 떨리는 것은 멈춘 것으로 본다 — 펜슬을 대고 있으면 손이 조금씩 떨린다.
  static let holdSlop: CGFloat = 3

  private var displayLink: CADisplayLink?
  private var needsRedraw = false
  /// 이번 화면 갱신 주기에 이미 그렸는지. display link가 돌 때마다 내린다.
  private var drewThisFrame = false
  /// GPU에서 아직 끝나지 않은 프레임을 드로어블 수(3)보다 적게 둔다 — `currentDrawable`이 빈 드로어블을
  /// 기다리며 메인 스레드(곧 펜슬 입력)를 막는 일이 없게, 자리가 없으면 기다리지 않고 다음 프레임으로 미룬다.
  private let framesInFlight = DispatchSemaphore(value: 2)

  init(model: EditorModel) {
    self.model = model
    super.init(frame: .zero, device: model.renderer.device)
    colorPixelFormat = .bgra8Unorm
    enableSetNeedsDisplay = false
    isPaused = true
    isMultipleTouchEnabled = true
    delegate = self

    let pinch = UIPinchGestureRecognizer(target: self, action: #selector(onPinch))
    let pan = UIPanGestureRecognizer(target: self, action: #selector(onPan))
    pan.minimumNumberOfTouches = 2
    zoomPinch = pinch
    zoomPan = pan
    for g in [pinch, pan] as [UIGestureRecognizer] {
      g.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
      g.delegate = self
      addGestureRecognizer(g)
    }
    cameraPan.addTarget(self, action: #selector(onCameraPan))
    cameraPan.maximumNumberOfTouches = 2
    cameraPan.allowedTouchTypes = [
      NSNumber(value: UITouch.TouchType.direct.rawValue),
      NSNumber(value: UITouch.TouchType.pencil.rawValue),
    ]
    cameraPinch.addTarget(self, action: #selector(onCameraPinch))
    cameraRotation.addTarget(self, action: #selector(onCameraRotation))
    for g in [cameraPinch, cameraRotation] as [UIGestureRecognizer] {
      g.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
    }
    for g in [cameraPan, cameraPinch, cameraRotation] as [UIGestureRecognizer] {
      g.delegate = self
      g.isEnabled = false
      addGestureRecognizer(g)
    }
    addSubview(mirrorView)
    addSubview(regionView)
    addSubview(handleView)
    addSubview(placementView)
    addSubview(lassoView)
  }

  @available(*, unavailable)
  required init(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  func gestureRecognizer(
    _ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
  ) -> Bool { true }

  override func layoutSubviews() {
    super.layoutSubviews()
    handleView.frame = bounds
    placementView.frame = bounds
    lassoView.frame = bounds
    regionView.frame = bounds
    mirrorView.frame = bounds
    if !fitted, bounds.width > 0, bounds.height > 0 {
      fit()
      fitted = true
    }
    if let from = fitWhenResizedFrom, bounds.size != from, bounds.width > 0, bounds.height > 0 {
      fitWhenResizedFrom = nil
      fit()
    }
    updateHandles()
  }

  /// 판의 폭이 바뀔 때(모작 문서의 「트레이싱 | 모작」) — 새 크기로 놓인 뒤에 맞춘다. 지금 크기에서도 한 번 맞춰 둔다.
  func fitAfterResize() {
    fitWhenResizedFrom = bounds.size
    fit()
    setNeedsLayout()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    displayLink?.invalidate()
    displayLink = nil
    guard window != nil else { return }
    // display link는 대상을 붙잡으므로, 뷰를 놓아줄 수 있게 약한 참조를 거친다.
    let link = CADisplayLink(
      target: DisplayLinkTarget(self), selector: #selector(DisplayLinkTarget.tick))
    link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
    link.isPaused = true
    link.add(to: .main, forMode: .common)
    displayLink = link
    requestRedraw()
  }

  /// 화면에 맞출 자리 — 캔버스 위에 떠 있는 조절(왼쪽 슬라이더·아래 막대·위 안내 줄)이 덮는 곳을 뺀다.
  private var fitRect: CGRect {
    let margin: CGFloat = 24
    let rect = bounds.inset(by: EditorLayout.canvasInsets).insetBy(dx: margin, dy: margin)
    // 화면이 아주 작아 덮는 곳을 빼면 남지 않을 때는 전체에 맞춘다.
    guard rect.width > 0, rect.height > 0 else { return bounds }
    return rect
  }

  private var fitZoom: CGFloat {
    let canvas = model.renderer.canvasSize
    let rect = fitRect
    return min(rect.width / canvas.width, rect.height / canvas.height)
  }

  /// 문서를 바꾸면 캔버스 크기도 바뀌므로 그때마다 다시 맞춘다.
  func fit() {
    guard bounds.width > 0, bounds.height > 0 else { return }
    let zoom = fitZoom
    let canvas = model.renderer.canvasSize
    let rect = fitRect
    viewTransform = ViewTransform(
      zoom: zoom,
      offset: CGPoint(
        x: rect.minX + (rect.width - canvas.width * zoom) / 2,
        y: rect.minY + (rect.height - canvas.height * zoom) / 2))
    requestRedraw()
    updateHandles()
  }

  /// 손잡이·떠 있는 그림·올가미·칠할 영역·대칭 축을 지금 비율·확대에 맞춰 다시 놓는다. 비율 상태가 아니거나 장면이면
  /// 손잡이를 숨긴다.
  func updateHandles() {
    handleView.update(
      proportions: model.editsProportions ? model.character.proportions : nil,
      active: handleDrag?.handle, transform: viewTransform)
    updatePlacement()
    updateLasso()
    updateRegion()
    updateMirror()
  }

  /// 칠할 영역의 둘레. 그리기 상태에서만 보인다.
  func updateRegion() {
    guard let region = model.paintRegion, model.mode == .drawing, region.points.count >= 3 else {
      regionView.clear()
      return
    }
    regionView.show(region.points.map(viewPoint(fromCanvas:)))
  }

  /// 대칭 축(그리기 상태에서 켰을 때만). 미술·장면은 축 위쪽에 손잡이.
  func updateMirror() {
    guard model.mirrorEnabled, model.mode == .drawing else {
      mirrorView.clear()
      return
    }
    let height = model.renderer.canvasSize.height
    mirrorView.show(
      xs: model.mirrorAxes.map { viewPoint(fromCanvas: CGPoint(x: $0, y: 0)).x },
      top: viewPoint(fromCanvas: .zero).y,
      bottom: viewPoint(fromCanvas: CGPoint(x: 0, y: height)).y, knobAt: mirrorKnob)
  }

  /// 축 손잡이 자리(뷰 pt): 캔버스 위 끝 조금 아래. 확대해 위 끝이 화면 밖이면 보이는 곳 위쪽에 붙는다.
  private var mirrorKnob: CGPoint? {
    guard model.mirrorEnabled, model.mirrorAxisIsMovable, model.mode == .drawing else { return nil }
    let r = MirrorAxisView.knobRadius
    let top = viewPoint(fromCanvas: .zero).y + r + 8
    let minY = EditorLayout.canvasInsets.top + r + 8
    let maxY = max(minY, bounds.height - EditorLayout.canvasInsets.bottom - r)
    return CGPoint(
      x: viewPoint(fromCanvas: CGPoint(x: model.freeMirrorX, y: 0)).x,
      y: min(max(top, minY), maxY))
  }

  /// 캔버스 px → 뷰 pt.
  private var canvasToView: CGAffineTransform {
    CGAffineTransform(
      a: viewTransform.zoom, b: 0, c: 0, d: viewTransform.zoom, tx: viewTransform.offset.x,
      ty: viewTransform.offset.y)
  }

  func updatePlacement() {
    guard let picture = model.placing, let placement = model.placement else {
      placementView.clear()
      return
    }
    placementView.show(
      picture, placement: placement, transform: placement.transform.concatenating(canvasToView))
  }

  /// 두르는 중이면 그 점선, 아니면 닫힌 올가미. 닫힌 올가미의 화면 사각형을 모델에 알려 작은 막대를 그 옆에 놓게 한다.
  func updateLasso() {
    let drawing = lassoTouch != nil
    let shape = drawing ? liveLasso : model.lasso
    guard let shape, shape.points.count >= 2 else {
      lassoView.clear()
      if model.lassoFrame != nil { model.lassoFrame = nil }
      return
    }
    let points = shape.points.map(viewPoint(fromCanvas:))
    lassoView.show(points, closed: !drawing)
    guard !drawing else { return }
    let frame = shape.bounds.applying(canvasToView)
    if model.lassoFrame != frame { model.lassoFrame = frame }
  }

  private func canvasPoint(_ p: CGPoint) -> CGPoint {
    CGPoint(
      x: (p.x - viewTransform.offset.x) / viewTransform.zoom,
      y: (p.y - viewTransform.offset.y) / viewTransform.zoom)
  }

  func viewPoint(fromCanvas p: CGPoint) -> CGPoint {
    CGPoint(
      x: p.x * viewTransform.zoom + viewTransform.offset.x,
      y: p.y * viewTransform.zoom + viewTransform.offset.y)
  }

  @objc private func onPinch(_ g: UIPinchGestureRecognizer) {
    let location = g.location(in: self)
    let anchor = canvasPoint(location)
    // 픽셀 단위로 맞춰 그릴 수 있게 원본의 8배까지 키운다.
    let zoom = min(max(viewTransform.zoom * g.scale, fitZoom * 0.5), 8)
    viewTransform.zoom = zoom
    viewTransform.offset = CGPoint(x: location.x - anchor.x * zoom, y: location.y - anchor.y * zoom)
    g.scale = 1
    drawNow()
    updateHandles()
  }

  @objc private func onPan(_ g: UIPanGestureRecognizer) {
    let t = g.translation(in: self)
    viewTransform.offset.x += t.x
    viewTransform.offset.y += t.y
    g.setTranslation(.zero, in: self)
    drawNow()
    updateHandles()
  }

  // MARK: 구도 잡기 (장면 카메라)

  /// 장면 상태가 바뀌면 손동작을 바꿔 단다. 구도 잡기로 들어가면 프레임 전체가 보이게 화면에 맞춘다.
  /// 놓기 동안에는 캔버스 확대·이동을 쉬고, 손가락이 모두 그림을 움직인다(명세 9단계).
  func updateInputMode() {
    let framing = model.isFramingScene
    let placing = model.isPlacing
    zoomPinch.isEnabled = !framing && !placing
    zoomPan.isEnabled = !framing && !placing
    if !placing {
      placeTouches = []
      placeLast = [:]
    }
    if (framing || placing), strokeTouch != nil {
      strokeTouch = nil
      model.cancelStroke()
    }
    if (framing || placing), lassoTouch != nil {
      lassoTouch = nil
      updateLasso()
    }
    if (framing || placing), axisTouch != nil {
      axisTouch = nil
      model.liveMirrorX = nil
    }
    updateRegion()
    updateMirror()
    guard cameraPan.isEnabled != framing else { return }
    for g in [cameraPan, cameraPinch, cameraRotation] as [UIGestureRecognizer] {
      g.isEnabled = framing
    }
    if framing { fit() }
  }

  /// 화면 pt 이동을 「보이는 프레임의 짧은 변에 대한 비율」로 바꾼다(FolioCore `CameraControl`의 단위).
  private func frameFraction(_ t: CGPoint) -> CGVector {
    let canvas = model.renderer.canvasSize
    let short = min(canvas.width, canvas.height) * viewTransform.zoom
    guard short > 0 else { return .zero }
    return CGVector(dx: t.x / short, dy: t.y / short)
  }

  /// 손동작 셋(끌기·벌리기·돌리기)을 손동작 하나로 묶는다 — 처음 시작한 것이 시작, 마지막으로 끝난 것이 끝.
  private func trackCamera(_ g: UIGestureRecognizer) {
    let id = ObjectIdentifier(g)
    switch g.state {
    case .began:
      if activeCameraRecognizers.isEmpty { model.beginCameraGesture() }
      activeCameraRecognizers.insert(id)
    case .ended, .cancelled, .failed:
      guard activeCameraRecognizers.remove(id) != nil else { return }
      if activeCameraRecognizers.isEmpty {
        model.endCameraGesture()
        cameraTouches = 0
        cameraUsedTwoFingers = false
      }
    default:
      break
    }
  }

  @objc private func onCameraPan(_ g: UIPanGestureRecognizer) {
    trackCamera(g)
    guard g.state == .began || g.state == .changed else { return }
    let touches = g.numberOfTouches
    if touches != cameraTouches {
      // 손가락 수가 바뀐 순간의 이동은 버린다 — 한 손가락 돌기가 두 손가락 옮기기로 이어지며 튀지 않게.
      if cameraTouches != 0 { model.rebaseCameraGesture() }
      cameraTouches = touches
      cameraUsedTwoFingers = cameraUsedTwoFingers || touches >= 2
      if g.state == .changed {
        g.setTranslation(.zero, in: self)
        return
      }
    }
    let t = frameFraction(g.translation(in: self))
    g.setTranslation(.zero, in: self)
    if touches >= 2 {
      model.moveCamera(pan: t)
    } else if !cameraUsedTwoFingers {
      model.moveCamera(orbit: t)
    }
  }

  @objc private func onCameraPinch(_ g: UIPinchGestureRecognizer) {
    trackCamera(g)
    guard g.state == .began || g.state == .changed else { return }
    model.moveCamera(scale: Double(g.scale))
    g.scale = 1
  }

  @objc private func onCameraRotation(_ g: UIRotationGestureRecognizer) {
    trackCamera(g)
    guard g.state == .began || g.state == .changed else { return }
    // UIKit의 돌림은 y가 아래로 +인 화면에서 시계 방향이 +라 기울기 부호와 같다.
    model.moveCamera(rotation: Double(g.rotation) * 180 / .pi)
    g.rotation = 0
  }

  // MARK: 그리기 입력

  private func canDraw(_ touch: UITouch) -> Bool {
    touch.type == .pencil || (model.fingerDrawing && touch.type == .direct)
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesBegan(touches, with: event)
    // 구도 잡기 중에는 손동작이 모두 카메라로 간다.
    if model.isFramingScene { return }
    // 놓기 동안에는 펜슬·손가락 모두 그림을 움직인다 — 그리지 않는다.
    if model.isPlacing {
      for touch in touches where placeTouches.count < 2 && !placeTouches.contains(touch) {
        placeTouches.append(touch)
      }
      rememberPlaceTouches()
      return
    }
    // 비율 상태이면 그리는 입력으로 손잡이만 끈다 — 획은 만들지 않는다.
    if model.editsProportions {
      guard handleDrag == nil, strokeTouch == nil, let touch = touches.first(where: canDraw)
      else { return }
      beginHandleDrag(at: touch.preciseLocation(in: self), touch: touch)
      return
    }
    // 미술·장면의 대칭 축 손잡이는 펜슬·손가락 모두 끈다 — 손잡이 위에서는 그리지 않는다.
    if let knob = mirrorKnob, axisTouch == nil, strokeTouch == nil, lassoTouch == nil,
      let touch = touches.first(where: {
        let p = $0.location(in: self)
        return hypot(p.x - knob.x, p.y - knob.y) <= Self.grabRadius
      })
    {
      axisTouch = touch
      return
    }
    if model.tool == .lasso {
      guard lassoTouch == nil, strokeTouch == nil, !model.isSwitching,
        let touch = touches.first(where: canDraw)
      else { return }
      // 새로 두르면 앞의 올가미와 막대는 사라진다.
      model.cancelLasso()
      lassoTouch = touch
      liveLasso = Lasso()
      addLassoPoints(touch, event)
      return
    }
    guard strokeTouch == nil, axisTouch == nil, let touch = touches.first(where: canDraw),
      model.beginStroke()
    else { return }
    strokeTouch = touch
    displayLink?.isPaused = false
    consume(touch, event, predict: true)
    watchHold(touch, restart: true)
    drawNow()
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesMoved(touches, with: event)
    if model.isPlacing {
      if placeTouches.contains(where: touches.contains) { movePlaceTouches() }
      return
    }
    if let touch = handleDrag?.touch, touches.contains(touch) {
      moveHandleDrag(to: touch.preciseLocation(in: self))
      return
    }
    if let touch = axisTouch, touches.contains(touch) {
      model.dragMirrorAxis(to: Double(canvasPoint(touch.preciseLocation(in: self)).x))
      updateMirror()
      return
    }
    if let touch = lassoTouch, touches.contains(touch) {
      addLassoPoints(touch, event)
      return
    }
    guard let touch = strokeTouch, touches.contains(touch) else { return }
    consume(touch, event, predict: true)
    watchHold(touch, restart: false)
    drawNow()
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesEnded(touches, with: event)
    if model.isPlacing {
      if placeTouches.contains(where: touches.contains) { movePlaceTouches() }
      releasePlaceTouches(touches)
      return
    }
    if let touch = handleDrag?.touch, touches.contains(touch) {
      moveHandleDrag(to: touch.preciseLocation(in: self))
      endHandleDrag()
      return
    }
    if let touch = axisTouch, touches.contains(touch) {
      model.dragMirrorAxis(to: Double(canvasPoint(touch.preciseLocation(in: self)).x))
      axisTouch = nil
      model.endMirrorAxisDrag()
      updateMirror()
      return
    }
    if let touch = lassoTouch, touches.contains(touch) {
      addLassoPoints(touch, event)
      lassoTouch = nil
      // 손을 떼면 처음 점과 이어 닫는다. 넓이가 없으면(점·선) 버린다.
      model.closeLasso(liveLasso)
      liveLasso = Lasso()
      updateLasso()
      return
    }
    guard let touch = strokeTouch, touches.contains(touch) else { return }
    cancelHold()
    consume(touch, event, predict: false)
    strokeTouch = nil
    model.finishStroke()
    drawNow()
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesCancelled(touches, with: event)
    if model.isPlacing {
      releasePlaceTouches(touches)
      return
    }
    if let touch = handleDrag?.touch, touches.contains(touch) {
      cancelHandleDrag()
      return
    }
    if let touch = axisTouch, touches.contains(touch) {
      axisTouch = nil
      model.liveMirrorX = nil
      updateMirror()
      return
    }
    if let touch = lassoTouch, touches.contains(touch) {
      lassoTouch = nil
      liveLasso = Lasso()
      updateLasso()
      return
    }
    guard let touch = strokeTouch, touches.contains(touch) else { return }
    cancelHold()
    strokeTouch = nil
    model.cancelStroke()
    drawNow()
  }

  // MARK: 모양 그리기 (명세 10단계)

  /// 펜슬이 `holdSlop` 넘게 움직이면 기다림을 새로 시작한다. 멈춘 채 `holdDelay`가 지나면 모양으로 바꿔 본다.
  /// 바뀐 뒤에는 더 보지 않는다(그 뒤 움직임은 끝점·크기를 고친다).
  /// 펜슬 점마다 기다림을 새로 만들지 않고 마감 시각만 미룬다 — 입력 경로에 일을 더하지 않게.
  private func watchHold(_ touch: UITouch, restart: Bool) {
    guard model.shapeSnapping, !model.isShapedStroke else {
      cancelHold()
      return
    }
    let p = touch.location(in: self)
    if !restart, holdDeadline != nil,
      hypot(p.x - holdAnchor.x, p.y - holdAnchor.y) <= Self.holdSlop
    {
      return
    }
    holdAnchor = p
    holdDeadline = .now + Self.holdDelay
    guard holdTask == nil else { return }
    holdTask = Task { [weak self] in
      while let deadline = self?.holdDeadline {
        try? await Task.sleep(until: deadline, clock: .continuous)
        guard !Task.isCancelled, let self else { return }
        // 기다리는 사이 펜슬이 움직여 마감이 밀렸으면 다시 기다린다.
        guard let current = self.holdDeadline, current <= .now else { continue }
        self.holdDeadline = nil
        self.holdTask = nil
        if self.strokeTouch != nil, self.model.snapShape() { self.drawNow() }
        return
      }
      self?.holdTask = nil
    }
  }

  private func cancelHold() {
    holdDeadline = nil
    holdTask?.cancel()
    holdTask = nil
  }

  // MARK: 놓기 (명세 9단계)

  private func placePoint(_ touch: UITouch) -> CGPoint {
    canvasPoint(touch.preciseLocation(in: self))
  }

  /// 닿은 손가락 수가 바뀌면 거기서 새로 잰다 — 한 손가락 옮기기가 두 손가락 돌리기로 이어지며 튀지 않게.
  private func rememberPlaceTouches() {
    placeLast = Dictionary(
      uniqueKeysWithValues: placeTouches.map { (ObjectIdentifier($0), placePoint($0)) })
  }

  private func movePlaceTouches() {
    guard !placeTouches.isEmpty else { return }
    let now = placeTouches.map(placePoint)
    let before = zip(placeTouches, now).map { touch, p in placeLast[ObjectIdentifier(touch)] ?? p }
    if now.count >= 2 {
      model.followPlacement(from: (before[0], before[1]), to: (now[0], now[1]))
    } else {
      model.movePlacement(by: CGVector(dx: now[0].x - before[0].x, dy: now[0].y - before[0].y))
    }
    rememberPlaceTouches()
    updatePlacement()
  }

  private func releasePlaceTouches(_ touches: Set<UITouch>) {
    placeTouches.removeAll { touches.contains($0) }
    rememberPlaceTouches()
  }

  // MARK: 올가미 (명세 9·10단계)

  /// 화면 주사율보다 촘촘히 들어온 점(coalesced)까지 모두 캔버스 px 그대로 담는다.
  private func addLassoPoints(_ touch: UITouch, _ event: UIEvent?) {
    for sample in event?.coalescedTouches(for: touch) ?? [touch] {
      liveLasso.add(canvasPoint(sample.preciseLocation(in: self)))
    }
    updateLasso()
  }

  // MARK: 비율 손잡이

  /// 화면 좌표 `point`에 손잡이가 있으면 잡는다. 없으면 아무것도 하지 않는다(그리지도 않는다).
  @discardableResult
  func beginHandleDrag(at point: CGPoint, touch: UITouch? = nil) -> Bool {
    let p = canvasPoint(point)
    let proportions = model.character.proportions
    guard
      let handle = ProportionHandle.hit(
        p, tolerance: Self.grabRadius / viewTransform.zoom, in: proportions)
    else { return false }
    handleDrag = HandleDrag(touch: touch, handle: handle, start: p, before: proportions)
    updateHandles()
    return true
  }

  func moveHandleDrag(to point: CGPoint) {
    guard let drag = handleDrag else { return }
    let p = canvasPoint(point)
    let delta = CGVector(dx: p.x - drag.start.x, dy: p.y - drag.start.y)
    model.dragProportion(
      drag.handle.measure, to: drag.handle.value(from: drag.before, delta: delta))
    updateHandles()
  }

  func endHandleDrag() {
    guard handleDrag != nil else { return }
    handleDrag = nil
    model.endProportionDrag()
    updateHandles()
  }

  /// 손가락 두 개로 확대하려다 잡힌 경우 등 — 잡기 전 값으로 돌린다.
  func cancelHandleDrag() {
    guard let drag = handleDrag else { return }
    handleDrag = nil
    model.applyProportions(drag.before)
    updateHandles()
  }

  /// 펜슬이 추정으로 보냈던 필압을 확정해 줄 때. 펜을 뗀 뒤에도 온다.
  override func touchesEstimatedPropertiesUpdated(_ touches: Set<UITouch>) {
    let updates = touches.compactMap { t -> ForceUpdate? in
      guard let index = t.estimationUpdateIndex?.intValue else { return nil }
      return ForceUpdate(
        estimationIndex: index, pressure: pressure(of: t),
        isFinal: !t.estimatedPropertiesExpectingUpdates.contains(.force))
    }
    if model.updateForce(updates) { drawNow() }
  }

  /// 화면 주사율보다 촘촘히 들어온 펜슬 점(coalesced)을 모두 쓴다 — 미세한 움직임을 버리지 않기 위해.
  private func consume(_ touch: UITouch, _ event: UIEvent?, predict: Bool) {
    let samples = (event?.coalescedTouches(for: touch) ?? [touch]).map { s in
      StrokeSample(
        input: input(s),
        estimationIndex: s.estimatedPropertiesExpectingUpdates.contains(.force)
          ? s.estimationUpdateIndex?.intValue : nil)
    }
    let predicted = predict ? (event?.predictedTouches(for: touch) ?? []).map(input) : []
    model.addSamples(samples, predicted: predicted)
  }

  private func input(_ touch: UITouch) -> StrokeInput {
    StrokeInput(
      location: canvasPoint(touch.preciseLocation(in: self)), pressure: pressure(of: touch))
  }

  private func pressure(of touch: UITouch) -> Double {
    guard touch.type == .pencil, touch.maximumPossibleForce > 0 else { return 1 }
    return Double(touch.force / touch.maximumPossibleForce)
  }

  // MARK: 화면 갱신

  /// 입력 직후 — 다음 화면 갱신을 기다리지 않고 지금 그린다. 이번 프레임에 이미 그렸으면 다음 프레임으로 미룬다.
  func drawNow() {
    needsRedraw = true
    if drewThisFrame {
      displayLink?.isPaused = false
    } else {
      render()
    }
  }

  /// 입력이 아닌 변경(레이어 조작·문서 열기 등) — 다음 화면 갱신에 한 번 그린다.
  func requestRedraw() {
    needsRedraw = true
    displayLink?.isPaused = false
  }

  private func render() {
    guard needsRedraw else { return }
    needsRedraw = false
    draw()
    // 그렸다는 표시를 다음 프레임에 내려야 하므로 display link를 깨워 둔다.
    displayLink?.isPaused = false
  }

  fileprivate func displayLinkFired() {
    drewThisFrame = false
    if needsRedraw {
      render()
    } else if strokeTouch == nil {
      displayLink?.isPaused = true
    }
  }

  // MARK: MTKViewDelegate

  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
    requestRedraw()
  }

  func draw(in view: MTKView) {
    guard framesInFlight.wait(timeout: .now()) == .success else {
      requestRedraw()
      return
    }
    let slot = framesInFlight
    guard let drawable = currentDrawable, let pass = currentRenderPassDescriptor else {
      slot.signal()
      return
    }
    drewThisFrame = true
    let s = contentScaleFactor
    let pixels = ViewTransform(
      zoom: viewTransform.zoom * s,
      offset: CGPoint(x: viewTransform.offset.x * s, y: viewTransform.offset.y * s))
    let committed = model.renderer.draw(
      to: drawable.texture, passDescriptor: pass, transform: pixels, content: model.content
    ) { cb in
      cb.present(drawable)
      cb.addCompletedHandler { _ in slot.signal() }
    }
    if !committed { slot.signal() }
  }
}

/// CADisplayLink가 뷰를 붙잡지 않게 하는 약한 다리.
private final class DisplayLinkTarget: NSObject {
  weak var view: CanvasMTKView?

  init(_ view: CanvasMTKView) {
    self.view = view
  }

  @objc func tick(_ link: CADisplayLink) {
    guard let view else {
      link.invalidate()
      return
    }
    view.displayLinkFired()
  }
}
