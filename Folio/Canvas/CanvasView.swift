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
    view.setNeedsDisplay()
  }
}

/// 펜슬은 그리기, 손가락 두 개는 확대·이동. 손가락으로 그리기는 설정에서 켠다(명세 1단계).
final class CanvasMTKView: MTKView, MTKViewDelegate, UIGestureRecognizerDelegate {
  private let model: EditorModel
  /// 캔버스 px → 뷰 포인트.
  private var viewTransform = ViewTransform(zoom: 0.2, offset: .zero)
  private var fitted = false
  private var strokeTouch: UITouch?
  private var sampler: StrokeSampler?
  private var lastInput: StrokeInput?

  init(model: EditorModel) {
    self.model = model
    super.init(frame: .zero, device: model.renderer.device)
    colorPixelFormat = .bgra8Unorm
    enableSetNeedsDisplay = true
    isPaused = true
    preferredFramesPerSecond = 120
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
    setNeedsDisplay()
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
    setNeedsDisplay()
  }

  @objc private func onPan(_ g: UIPanGestureRecognizer) {
    let t = g.translation(in: self)
    viewTransform.offset.x += t.x
    viewTransform.offset.y += t.y
    g.setTranslation(.zero, in: self)
    setNeedsDisplay()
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
    sampler = StrokeSampler(brush: model.currentBrush)
    consume(touch, event)
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesMoved(touches, with: event)
    guard let touch = strokeTouch, touches.contains(touch) else { return }
    consume(touch, event)
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesEnded(touches, with: event)
    guard let touch = strokeTouch, touches.contains(touch) else { return }
    consume(touch, event)
    if var s = sampler {
      model.renderer.addStamps(s.finish(at: lastInput))
      model.endStroke(bounds: s.bounds)
      sampler = s
    }
    reset()
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    super.touchesCancelled(touches, with: event)
    guard let touch = strokeTouch, touches.contains(touch) else { return }
    model.cancelStroke()
    reset()
  }

  private func reset() {
    strokeTouch = nil
    sampler = nil
    lastInput = nil
    setNeedsDisplay()
  }

  /// 화면 주사율보다 촘촘히 들어온 펜슬 점(coalesced)을 모두 쓴다 — 미세한 움직임을 버리지 않기 위해.
  private func consume(_ touch: UITouch, _ event: UIEvent?) {
    let samples = event?.coalescedTouches(for: touch) ?? [touch]
    var stamps: [Stamp] = []
    for s in samples {
      let input = StrokeInput(
        location: canvasPoint(s.preciseLocation(in: self)), pressure: pressure(of: s))
      lastInput = input
      stamps += sampler?.add(input) ?? []
    }
    model.renderer.addStamps(stamps)
    setNeedsDisplay()
  }

  private func pressure(of touch: UITouch) -> Double {
    guard touch.type == .pencil, touch.maximumPossibleForce > 0 else { return 1 }
    return Double(touch.force / touch.maximumPossibleForce)
  }

  // MARK: MTKViewDelegate

  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
    setNeedsDisplay()
  }

  func draw(in view: MTKView) {
    guard let drawable = currentDrawable, let pass = currentRenderPassDescriptor else { return }
    let s = contentScaleFactor
    let pixels = ViewTransform(
      zoom: viewTransform.zoom * s,
      offset: CGPoint(x: viewTransform.offset.x * s, y: viewTransform.offset.y * s))
    model.renderer.draw(
      to: drawable.texture, passDescriptor: pass, transform: pixels, content: model.content
    ) { $0.present(drawable) }
  }
}
