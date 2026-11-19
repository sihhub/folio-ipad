import UIKit

/// 왼쪽 아래 걷기 조이스틱(명세 「걷기」). 손잡이를 민 만큼 앞뒤·옆으로 걷는다. 값은 단위 원 안이고,
/// dx = 오른쪽, dy = 앞(위로 밀면 +)이다. 손을 떼면 가운데로 돌아간다.
final class WorldJoystickView: UIView {
  static let size: CGFloat = 132
  private static let knobSize: CGFloat = 56

  private(set) var value = CGVector.zero
  var onChange: ((CGVector) -> Void)?
  private let knob = UIView()
  private var tracking: UITouch?

  override init(frame: CGRect) {
    super.init(frame: frame)
    isMultipleTouchEnabled = false
    backgroundColor = UIColor.black.withAlphaComponent(0.28)
    layer.borderColor = UIColor.white.withAlphaComponent(0.55).cgColor
    layer.borderWidth = 1.5
    knob.backgroundColor = UIColor.white.withAlphaComponent(0.9)
    knob.layer.shadowColor = UIColor.black.cgColor
    knob.layer.shadowOpacity = 0.25
    knob.layer.shadowRadius = 4
    knob.layer.shadowOffset = CGSize(width: 0, height: 2)
    knob.isUserInteractionEnabled = false
    addSubview(knob)
    isAccessibilityElement = true
    accessibilityLabel = "걷기 조이스틱"
    accessibilityHint = "밀어서 앞뒤와 옆으로 걷습니다"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  override var intrinsicContentSize: CGSize { CGSize(width: Self.size, height: Self.size) }

  override func layoutSubviews() {
    super.layoutSubviews()
    layer.cornerRadius = bounds.width / 2
    knob.bounds = CGRect(x: 0, y: 0, width: Self.knobSize, height: Self.knobSize)
    knob.layer.cornerRadius = Self.knobSize / 2
    if tracking == nil { knob.center = CGPoint(x: bounds.midX, y: bounds.midY) }
  }

  private var reach: CGFloat { (bounds.width - Self.knobSize) / 2 }

  private func move(to point: CGPoint) {
    let center = CGPoint(x: bounds.midX, y: bounds.midY)
    var d = CGVector(dx: point.x - center.x, dy: point.y - center.y)
    let l = hypot(d.dx, d.dy)
    if l > reach, l > 0 { d = CGVector(dx: d.dx / l * reach, dy: d.dy / l * reach) }
    knob.center = CGPoint(x: center.x + d.dx, y: center.y + d.dy)
    guard reach > 0 else { return }
    // 가운데 조금은 쉬게 둔다 — 엄지를 얹기만 해도 미끄러지지 않게.
    var v = CGVector(dx: d.dx / reach, dy: -d.dy / reach)
    let m = hypot(v.dx, v.dy)
    let dead: CGFloat = 0.08
    v =
      m < dead
      ? .zero
      : CGVector(dx: v.dx / m * (m - dead) / (1 - dead), dy: v.dy / m * (m - dead) / (1 - dead))
    value = v
    onChange?(v)
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard tracking == nil, let touch = touches.first else { return }
    tracking = touch
    move(to: touch.location(in: self))
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard let tracking, touches.contains(tracking) else { return }
    move(to: tracking.location(in: self))
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard let tracking, touches.contains(tracking) else { return }
    release()
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard let tracking, touches.contains(tracking) else { return }
    release()
  }

  private func release() {
    tracking = nil
    value = .zero
    onChange?(.zero)
    UIView.animate(withDuration: 0.18, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
      self.knob.center = CGPoint(x: self.bounds.midX, y: self.bounds.midY)
    }
  }
}
