import FolioCore
import MetalKit
import SwiftUI
import UIKit

/// 세계관 스케치의 구도 상태 화면(명세 5단계): 덩어리 세계를 선 위주로 실시간으로 그리고, 걷기 조이스틱과 손동작으로
/// 카메라를 움직인다. 편집 화면의 구도 상태에 이 뷰를 캔버스 대신 깔고, 아래 막대는 `WorldFramingModel`을 부른다.
struct WorldFramingView: UIViewRepresentable {
  let model: WorldFramingModel
  /// 떠 있는 조절(위 안내 줄·아래 막대)이 덮는 자리. 프레임은 이 안쪽에 캔버스와 같은 여백으로 맞춘다 —
  /// 「이 구도로 그리기」로 캔버스가 나타나도 그림이 같은 자리에 있게.
  var insets: UIEdgeInsets = .zero
  /// 프레임 위에 얹을 구도선(캔버스 px).
  var overlay: [GuideStroke] = []

  func makeUIView(context: Context) -> WorldFramingUIView {
    WorldFramingUIView(model: model)
  }

  func updateUIView(_ view: WorldFramingUIView, context: Context) {
    view.frameInsets = insets
    view.overlay = overlay
    view.navigationChanged()
  }
}

/// 렌더러·조이스틱·손동작을 한 뷰에 묶는다.
///
/// 걷기: 왼쪽 아래 조이스틱으로 걷고, 나머지 화면을 펜슬·한 손가락으로 끌면 고개를 돌리며, 두 손가락 위아래 끌기로 눈높이를 바꾼다.
/// 돌기(4단계 손동작과 같다): 한 손가락 끌기 = 화면 가운데 지점 둘레로 돌기, 벌리기 = 가까이·멀리, 두 손가락 끌기 = 옮기기,
/// 두 손가락 돌리기 = 기울기. 움직이는 동안만 화면 갱신(display link)을 돌려 가만히 있을 때는 그리지 않는다.
final class WorldFramingUIView: UIView, MTKViewDelegate, UIGestureRecognizerDelegate {
  let model: WorldFramingModel
  var frameInsets: UIEdgeInsets = .zero {
    didSet { if frameInsets != oldValue { setNeedsLayout() } }
  }
  var overlay: [GuideStroke] = [] {
    didSet { if overlay != oldValue { setNeedsLayout() } }
  }
  /// 캔버스 화면 맞추기(`CanvasMTKView.fitRect`)와 같은 여백.
  static let frameMargin: CGFloat = 24

  private let metalView: MTKView
  private var renderer: WorldRenderer?
  private let joystick = WorldJoystickView()
  private let heightLabel = UILabel()
  private let overlayLayer = CAShapeLayer()
  private var displayLink: CADisplayLink?
  private var lastTick: CFTimeInterval?
  /// 걷기 손동작(고개·눈높이)과 돌기 손동작. 손가락을 대고 뗄 때까지 하나다.
  private var look: WorldLookGesture?
  private var orbit: WorldOrbitGesture?
  private var activeRecognizers: Set<ObjectIdentifier> = []
  private var orbitTouches = 0

  private let lookPan = UIPanGestureRecognizer()
  private let liftPan = UIPanGestureRecognizer()
  private let orbitPan = UIPanGestureRecognizer()
  private let orbitPinch = UIPinchGestureRecognizer()
  private let orbitRotation = UIRotationGestureRecognizer()

  /// GPU에서 아직 끝나지 않은 프레임을 드로어블 수보다 적게 둔다 — 빈 드로어블을 기다리며 메인 스레드를 막지 않게.
  private let framesInFlight = DispatchSemaphore(value: 2)
  #if DEBUG
    /// 움직이는 동안의 프레임 시간(명세: iPad에서 60fps 목표). 화면 오른쪽 위에 작게 보인다.
    private let timingLabel = UILabel()
    private var frameIntervals: [Double] = []
    private var cpuTimes: [Double] = []
    private var gpuTimes: [Double] = []
  #endif

  init(model: WorldFramingModel) {
    self.model = model
    let device = MTLCreateSystemDefaultDevice()
    metalView = MTKView(frame: .zero, device: device)
    super.init(frame: .zero)
    backgroundColor = UIColor(white: 0.06, alpha: 1)
    if let device { renderer = try? WorldRenderer(device: device) }
    renderer?.setWorld(model.world)

    metalView.colorPixelFormat = .bgra8Unorm
    metalView.framebufferOnly = true
    metalView.enableSetNeedsDisplay = false
    metalView.isPaused = true
    metalView.delegate = self
    metalView.isUserInteractionEnabled = false
    addSubview(metalView)
    overlayLayer.fillColor = nil
    overlayLayer.strokeColor =
      UIColor(
        red: WorldGuideRaster.color.r, green: WorldGuideRaster.color.g,
        blue: WorldGuideRaster.color.b, alpha: 0.45
      ).cgColor
    overlayLayer.lineWidth = 1
    layer.addSublayer(overlayLayer)

    joystick.onChange = { [weak self] _ in self?.startTicking() }
    addSubview(joystick)
    heightLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
    heightLabel.textColor = .white
    heightLabel.layer.shadowColor = UIColor.black.cgColor
    heightLabel.layer.shadowOpacity = 0.6
    heightLabel.layer.shadowRadius = 2
    heightLabel.layer.shadowOffset = .zero
    addSubview(heightLabel)
    #if DEBUG
      timingLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
      timingLabel.textColor = UIColor.white.withAlphaComponent(0.8)
      timingLabel.textAlignment = .right
      addSubview(timingLabel)
    #endif

    let direct = NSNumber(value: UITouch.TouchType.direct.rawValue)
    let pencil = NSNumber(value: UITouch.TouchType.pencil.rawValue)
    lookPan.maximumNumberOfTouches = 1
    lookPan.allowedTouchTypes = [direct, pencil]
    lookPan.addTarget(self, action: #selector(onLook))
    liftPan.minimumNumberOfTouches = 2
    liftPan.maximumNumberOfTouches = 2
    liftPan.allowedTouchTypes = [direct]
    liftPan.addTarget(self, action: #selector(onLift))
    orbitPan.maximumNumberOfTouches = 2
    orbitPan.allowedTouchTypes = [direct, pencil]
    orbitPan.addTarget(self, action: #selector(onOrbitPan))
    orbitPinch.allowedTouchTypes = [direct]
    orbitPinch.addTarget(self, action: #selector(onOrbitPinch))
    orbitRotation.allowedTouchTypes = [direct]
    orbitRotation.addTarget(self, action: #selector(onOrbitRotation))
    for g in [lookPan, liftPan, orbitPan, orbitPinch, orbitRotation] as [UIGestureRecognizer] {
      g.delegate = self
      addGestureRecognizer(g)
    }
    isMultipleTouchEnabled = true

    model.onLiveChange = { [weak self] in self?.liveChanged() }
    navigationChanged()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  // MARK: 배치

  /// 캔버스(고른 화면 비율)가 놓이는 자리(뷰 pt). 떠 있는 조절을 피해 가운데에 맞춘다.
  var frameRect: CGRect {
    let margin = Self.frameMargin
    let area = bounds.inset(by: frameInsets).insetBy(dx: margin, dy: margin)
    guard area.width > 0, area.height > 0 else { return bounds }
    let aspect = model.canvasSize.width / max(model.canvasSize.height, 1)
    var size = CGSize(width: area.width, height: area.width / aspect)
    if size.height > area.height { size = CGSize(width: area.height * aspect, height: area.height) }
    return CGRect(
      x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width,
      height: size.height)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    metalView.frame = bounds
    layoutOverlay()
    let size = WorldJoystickView.size
    // 구도 상태에는 왼쪽 막대가 없으므로 조이스틱은 화면 왼쪽 끝 가까이에 둔다.
    let left: CGFloat = 28
    let bottom = bounds.maxY - max(frameInsets.bottom, 0) - 28
    joystick.frame = CGRect(x: left, y: bottom - size, width: size, height: size)
    heightLabel.frame = CGRect(x: left, y: bottom - size - 26, width: 200, height: 20)
    #if DEBUG
      timingLabel.frame = CGRect(
        x: bounds.maxX - frameInsets.right - 340, y: frameRect.minY + 6, width: 320, height: 16)
    #endif
    requestRender()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    displayLink?.invalidate()
    displayLink = nil
    guard window != nil else { return }
    let link = CADisplayLink(
      target: WorldDisplayLinkTarget(self), selector: #selector(WorldDisplayLinkTarget.tick))
    link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 60)
    link.isPaused = true
    link.add(to: .main, forMode: .common)
    displayLink = link
    requestRender()
  }

  /// 구도선을 프레임에 맞춰 놓는다.
  private func layoutOverlay() {
    let rect = frameRect
    let k = rect.width / max(model.canvasSize.width, 1)
    let path = CGMutablePath()
    for stroke in overlay where stroke.points.count >= 2 {
      path.addLines(
        between: stroke.points.map { CGPoint(x: rect.minX + $0.x * k, y: rect.minY + $0.y * k) })
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    overlayLayer.frame = bounds
    overlayLayer.path = path
    CATransaction.commit()
  }

  /// 걷기·돌기가 바뀌면 조이스틱과 손동작을 바꿔 끼운다.
  func navigationChanged() {
    let walking = model.navigation == .walk
    joystick.isHidden = !walking
    heightLabel.isHidden = !walking
    lookPan.isEnabled = walking
    liftPan.isEnabled = walking
    orbitPan.isEnabled = !walking
    orbitPinch.isEnabled = !walking
    orbitRotation.isEnabled = !walking
    if renderer?.world?.id != model.world.id { renderer?.setWorld(model.world) }
    updateHeightLabel()
    requestRender()
  }

  private func liveChanged() {
    // 막대에서 걷기·돌기를 바꿔도 여기로 온다.
    if lookPan.isEnabled != (model.navigation == .walk) { navigationChanged() }
    if renderer?.world?.id != model.world.id { renderer?.setWorld(model.world) }
    updateHeightLabel()
    if model.isMoving { startTicking() } else { requestRender() }
  }

  private func updateHeightLabel() {
    let h = model.control.eyeHeight(model.live)
    heightLabel.text = "눈높이 " + h.formatted(.number.precision(.fractionLength(1))) + " m"
  }

  // MARK: 그리기

  private var isActive: Bool {
    joystick.value != .zero || !activeRecognizers.isEmpty || model.isMoving
  }

  private func startTicking() {
    lastTick = nil
    displayLink?.isPaused = false
  }

  /// 움직이지 않을 때 한 번만 그린다.
  func requestRender() {
    guard displayLink?.isPaused ?? true else { return }
    metalView.draw()
  }

  fileprivate func displayLinkFired(_ link: CADisplayLink) {
    let now = link.timestamp
    let dt = lastTick.map { now - $0 } ?? 1.0 / 60
    lastTick = now
    #if DEBUG
      let started = CACurrentMediaTime()
    #endif
    if joystick.value != .zero {
      model.finishTransition()
      let walked = model.control.walk(model.live, stick: joystick.value, duration: dt)
      look?.rebase(walked)
      model.setLive(walked, commit: false)
    }
    metalView.draw()
    #if DEBUG
      record(interval: dt, cpu: CACurrentMediaTime() - started)
    #endif
    if !isActive {
      model.commitLive()
      link.isPaused = true
      lastTick = nil
    }
  }

  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
    requestRender()
  }

  func draw(in view: MTKView) {
    guard let renderer, framesInFlight.wait(timeout: .now()) == .success else { return }
    let slot = framesInFlight
    guard let drawable = view.currentDrawable,
      let commandBuffer = renderer.queue.makeCommandBuffer()
    else {
      slot.signal()
      return
    }
    let scale = view.drawableSize.width / max(bounds.width, 1)
    let rect = frameRect
    let viewpoint = model.viewpoint(at: CACurrentMediaTime())
    let world = model.world
    let frame = WorldRenderer.Frame(
      viewpoint: viewpoint, canvasSize: model.canvasSize,
      frame: CGRect(
        x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale,
        height: rect.height * scale),
      fade: worldFadeRange(
        world, viewpoint: viewpoint, aspect: model.canvasSize.width / model.canvasSize.height),
      gridCell: worldGridCell(world, eyeHeight: viewpoint.eye.y), lineWidth: max(1, scale / 2))
    renderer.encode(commandBuffer, target: drawable.texture, frame: frame)
    commandBuffer.present(drawable)
    #if DEBUG
      commandBuffer.addCompletedHandler { [weak self] cb in
        let gpu = (cb.gpuEndTime - cb.gpuStartTime) * 1000
        slot.signal()
        Task { @MainActor in self?.record(gpu: gpu) }
      }
    #else
      commandBuffer.addCompletedHandler { _ in slot.signal() }
    #endif
    commandBuffer.commit()
  }

  #if DEBUG
    private func record(interval: Double? = nil, cpu: Double? = nil, gpu: Double? = nil) {
      if let interval { frameIntervals.append(interval * 1000) }
      if let cpu { cpuTimes.append(cpu * 1000) }
      if let gpu { gpuTimes.append(gpu) }
      guard frameIntervals.count >= 30 else { return }
      func median(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.sorted()[v.count / 2] }
      func worst(_ v: [Double]) -> Double { v.max() ?? 0 }
      timingLabel.text = String(
        format: "프레임 %.1f ms (최대 %.1f) · CPU %.1f · GPU %.1f ms", median(frameIntervals),
        worst(frameIntervals), median(cpuTimes), median(gpuTimes))
      frameIntervals.removeAll()
      cpuTimes.removeAll()
      gpuTimes.removeAll()
    }
  #endif

  // MARK: 손동작

  func gestureRecognizer(
    _ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
  ) -> Bool { true }

  /// 조이스틱 위의 손가락은 고개를 돌리지 않는다.
  func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
    !(joystick.isHidden == false && joystick.frame.contains(touch.location(in: self)))
  }

  /// 손동작 여럿(끌기·벌리기·돌리기)을 하나로 묶는다 — 처음 시작한 것이 시작, 마지막으로 끝난 것이 끝.
  private func track(_ g: UIGestureRecognizer) {
    let id = ObjectIdentifier(g)
    switch g.state {
    case .began:
      if activeRecognizers.isEmpty {
        model.finishTransition()
        if model.navigation == .walk {
          look = WorldLookGesture(control: model.control, start: model.live)
        } else {
          orbit = WorldOrbitGesture(control: model.control, start: model.live)
          orbitTouches = 0
        }
        startTicking()
      }
      activeRecognizers.insert(id)
    case .ended, .cancelled, .failed:
      guard activeRecognizers.remove(id) != nil else { return }
      if activeRecognizers.isEmpty {
        look = nil
        orbit = nil
        model.commitLive()
      }
    default:
      break
    }
  }

  /// 화면 pt 이동을 프레임 높이에 대한 비율로(FolioCore `WorldControl`의 단위).
  private func fraction(_ t: CGPoint) -> CGVector {
    let h = max(frameRect.height, 1)
    return CGVector(dx: t.x / h, dy: t.y / h)
  }

  @objc private func onLook(_ g: UIPanGestureRecognizer) {
    track(g)
    guard g.state == .began || g.state == .changed else { return }
    let t = fraction(g.translation(in: self))
    g.setTranslation(.zero, in: self)
    // 두 손가락으로 눈높이를 바꾸는 동안에는 고개를 돌리지 않는다.
    guard liftPan.state != .began && liftPan.state != .changed else { return }
    look?.add(look: t)
    if let look { model.setLive(look.camera, commit: false) }
  }

  @objc private func onLift(_ g: UIPanGestureRecognizer) {
    track(g)
    guard g.state == .began || g.state == .changed else { return }
    let t = fraction(g.translation(in: self))
    g.setTranslation(.zero, in: self)
    look?.add(lift: Double(t.dy))
    if let look { model.setLive(look.camera, commit: false) }
  }

  @objc private func onOrbitPan(_ g: UIPanGestureRecognizer) {
    track(g)
    guard g.state == .began || g.state == .changed else { return }
    let touches = g.numberOfTouches
    if touches != orbitTouches {
      // 손가락 수가 바뀐 순간의 이동은 버린다 — 한 손가락 돌기가 두 손가락 옮기기로 이어지며 튀지 않게.
      if orbitTouches != 0 { orbit?.rebase() }
      orbitTouches = touches
      g.setTranslation(.zero, in: self)
      return
    }
    let t = fraction(g.translation(in: self))
    g.setTranslation(.zero, in: self)
    if touches >= 2 { orbit?.add(pan: t) } else { orbit?.add(orbit: t) }
    if let orbit { model.setLive(orbit.camera, commit: false) }
  }

  @objc private func onOrbitPinch(_ g: UIPinchGestureRecognizer) {
    track(g)
    guard g.state == .began || g.state == .changed else { return }
    orbit?.add(scale: Double(g.scale))
    g.scale = 1
    if let orbit { model.setLive(orbit.camera, commit: false) }
  }

  @objc private func onOrbitRotation(_ g: UIRotationGestureRecognizer) {
    track(g)
    guard g.state == .began || g.state == .changed else { return }
    // UIKit의 돌림은 y가 아래로 +인 화면에서 시계 방향이 +라 기울기 부호와 같다.
    orbit?.add(rotation: Double(g.rotation) * 180 / .pi)
    g.rotation = 0
    if let orbit { model.setLive(orbit.camera, commit: false) }
  }
}

/// CADisplayLink가 뷰를 붙잡지 않게 하는 약한 다리.
private final class WorldDisplayLinkTarget: NSObject {
  weak var view: WorldFramingUIView?

  init(_ view: WorldFramingUIView) {
    self.view = view
  }

  @objc func tick(_ link: CADisplayLink) {
    guard let view else {
      link.invalidate()
      return
    }
    view.displayLinkFired(link)
  }
}
