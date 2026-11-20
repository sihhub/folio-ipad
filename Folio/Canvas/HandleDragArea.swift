import SwiftUI
import UIKit

/// 손잡이를 끄는 투명한 면. 손가락과 펜슬 모두 받는다.
/// 같은 자리에 SwiftUI `DragGesture`를 두었을 때 iPad에서 손가락으로만 끌렸다 — 펜슬이 되는 캔버스 카메라(`CanvasMTKView`)처럼
/// UIKit 인식기에 펜슬을 넣어 받는다.
struct HandleDragArea: UIViewRepresentable {
  /// 닿은 자리(이 면의 좌표, pt). 손잡이를 잡았으면 true — 아니면 그 터치로는 아무 일도 하지 않는다.
  let grab: (CGPoint) -> Bool
  /// 잡은 터치의 지금 자리. 닿은 순간과 뗀 순간에도 온다.
  let move: (CGPoint) -> Void
  /// 손을 뗐을 때. 시스템이 터치를 거둬 가도 온다 — 손잡이가 잡힌 채로 남지 않게.
  let release: () -> Void

  func makeUIView(context: Context) -> HandleDragView { HandleDragView() }

  func updateUIView(_ view: HandleDragView, context: Context) {
    view.recognizer.grab = grab
    view.move = move
    view.release = release
  }
}

final class HandleDragView: UIView {
  let recognizer = HandleDragRecognizer()
  var move: (CGPoint) -> Void = { _ in }
  var release: () -> Void = {}

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    recognizer.allowedTouchTypes = [
      NSNumber(value: UITouch.TouchType.direct.rawValue),
      NSNumber(value: UITouch.TouchType.pencil.rawValue),
    ]
    recognizer.addTarget(self, action: #selector(onDrag))
    addGestureRecognizer(recognizer)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  @objc private func onDrag(_ g: HandleDragRecognizer) {
    switch g.state {
    case .began, .changed:
      move(g.point)
    case .ended:
      move(g.point)
      release()
    case .cancelled:
      release()
    default:
      break
    }
  }
}

/// 닿는 순간 손잡이를 잡는다 — `UIPanGestureRecognizer`는 조금 움직인 뒤에야 시작해서 쓰지 않는다.
/// 손잡이 밖에 닿으면 바로 실패해 그 터치로는 아무 일도 하지 않는다.
final class HandleDragRecognizer: UIGestureRecognizer {
  var grab: (CGPoint) -> Bool = { _ in false }
  /// 잡은 터치의 지금 자리. 펜슬의 정밀한 자리를 반올림하지 않고 쓴다.
  private(set) var point: CGPoint = .zero
  private var tracked: UITouch?

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
    // 끄는 동안 새로 닿은 손가락은 받지 않는다 — 잡은 손잡이가 그쪽으로 튀지 않게.
    guard tracked == nil, let touch = touches.first else {
      for t in touches where t !== tracked { ignore(t, for: event) }
      return
    }
    let p = touch.preciseLocation(in: view)
    guard grab(p) else {
      state = .failed
      return
    }
    tracked = touch
    point = p
    for t in touches where t !== touch { ignore(t, for: event) }
    state = .began
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
    guard let tracked, touches.contains(tracked) else { return }
    point = tracked.preciseLocation(in: view)
    state = .changed
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
    guard let tracked, touches.contains(tracked) else { return }
    point = tracked.preciseLocation(in: view)
    state = .ended
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
    guard let tracked, touches.contains(tracked) else { return }
    state = .cancelled
  }

  override func reset() {
    super.reset()
    tracked = nil
  }
}
