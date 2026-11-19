import FolioCore
import MetalKit
import SwiftUI
import UIKit

struct CanvasView: UIViewRepresentable {
  let model: EditorModel

  func makeUIView(context: Context) -> CanvasMTKView {
    let view = CanvasMTKView(model: model)
    model.canvasView = view
    return view
  }

  func updateUIView(_ view: CanvasMTKView, context: Context) {
    view.requestRedraw()
  }
}

/// 펜슬은 그리기, 손가락 두 개는 확대·이동. 손가락으로 그리기는 설정에서 켠다(명세 1단계).
///
/// 펜슬 지연을 줄이려고 MTKView를 직접 그리기 방식(`draw()`)으로 쓴다. 터치가 오면 그 자리에서 그리고,
/// 그 밖의 변경은 다음 화면 갱신(display link)에 한 번 그린다. 어느 쪽이든 한 프레임에 한 번만 그린다.
final class CanvasMTKView: MTKView, MTKViewDelegate, UIGestureRecognizerDelegate {
  private let model: EditorModel
  /// 캔버스 px → 뷰 포인트.
  private var viewTransform = ViewTransform(zoom: 0.2, offset: .zero)
  private var fitted = false
  private var strokeTouch: UITouch?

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
    for g in [pinch, pan] as [UIGestureRecognizer] {
      g.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
      g.delegate = self
      addGestureRecognizer(g)
    }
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
    if !fitted, bounds.width > 0, bounds.height > 0 {
      fit()
      fitted = true
    }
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

  private var fitZoom: CGFloat {
    let margin: CGFloat = 24
    let canvas = model.renderer.canvasSize
    return min(
      (bounds.width - margin * 2) / canvas.width, (bounds.height - margin * 2) / canvas.height)
  }

  /// 문서를 바꾸면 캔버스 크기도 바뀌므로 그때마다 다시 맞춘다.
  func fit() {
    guard bounds.width > 0, bounds.height > 0 else { return }
    let zoom = fitZoom
    let canvas = model.renderer.canvasSize
    viewTransform = ViewTransform(
      zoom: zoom,
      offset: CGPoint(
        x: (bounds.width - canvas.width * zoom) / 2, y: (bounds.height - canvas.height * zoom) / 2))
    requestRedraw()
  }

  private func canvasPoint(_ p: CGPoint) -> CGPoint {
    CGPoint(
      x: (p.x - viewTransform.offset.x) / viewTransform.zoom,
      y: (p.y - viewTransform.offset.y) / viewTransform.zoom)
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
  }

  @objc private func onPan(_ g: UIPanGestureRecognizer) {
    let t = g.translation(in: self)
    viewTransform.offset.x += t.x
    viewTransform.offset.y += t.y
    g.setTranslation(.zero, in: self)
    drawNow()
  }

  // MARK: 그리기 입력

  private func canDraw(_ touch: UITouch) -> Bool {
    touch.type == .pencil || (model.fingerDrawing && touch.type == .direct)
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesBegan(touches, with: event)
    guard strokeTouch == nil, let touch = touches.first(where: canDraw), model.beginStroke()
    else { return }
    strokeTouch = touch
    displayLink?.isPaused = false
    consume(touch, event, predict: true)
    drawNow()
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesMoved(touches, with: event)
    guard let touch = strokeTouch, touches.contains(touch) else { return }
    consume(touch, event, predict: true)
    drawNow()
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesEnded(touches, with: event)
    guard let touch = strokeTouch, touches.contains(touch) else { return }
    consume(touch, event, predict: false)
    strokeTouch = nil
    model.finishStroke()
    drawNow()
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesCancelled(touches, with: event)
    guard let touch = strokeTouch, touches.contains(touch) else { return }
    strokeTouch = nil
    model.cancelStroke()
    drawNow()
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
