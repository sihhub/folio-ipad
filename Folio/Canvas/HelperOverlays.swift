import UIKit

/// 칠할 영역(명세 10단계)의 둘레: 움직이는 점선. 화면에만 보이고 레이어에 그리지 않는다.
final class RegionOverlayView: UIView {
  private let shadow = CAShapeLayer()
  private let ants = CAShapeLayer()
  private static let dash: [NSNumber] = [6, 5]

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    isHidden = true
    clipsToBounds = true
    for shape in [shadow, ants] {
      shape.fillColor = nil
      shape.lineJoin = .round
      layer.addSublayer(shape)
    }
    // 흰 종이와 검은 그림 어디서나 보이게 검은 선 위에 흰 점선. 올가미(두르는 중)와 헷갈리지 않게 점선이 흐른다.
    shadow.strokeColor = UIColor.black.withAlphaComponent(0.7).cgColor
    shadow.lineWidth = 1.5
    ants.strokeColor = UIColor.white.cgColor
    ants.lineWidth = 1.5
    ants.lineDashPattern = Self.dash
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  /// `points`: 이 뷰의 pt.
  func show(_ points: [CGPoint]) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let path = CGMutablePath()
    path.addLines(between: points)
    path.closeSubpath()
    shadow.path = path
    ants.path = path
    isHidden = false
    CATransaction.commit()
    guard ants.animation(forKey: "march") == nil else { return }
    let march = CABasicAnimation(keyPath: "lineDashPhase")
    march.fromValue = 0
    march.toValue = Self.dash.reduce(0) { $0 + $1.doubleValue }
    march.duration = 0.6
    march.repeatCount = .infinity
    ants.add(march, forKey: "march")
  }

  func clear() {
    guard !isHidden else { return }
    shadow.path = nil
    ants.path = nil
    ants.removeAllAnimations()
    isHidden = true
  }
}

/// 좌우 대칭 축(명세 10단계): 옅은 세로 점선. 가이드라 화면에만 그리고 추출에 들지 않는다.
/// 미술·장면은 축 위쪽에 끄는 손잡이를 둔다.
final class MirrorAxisView: UIView {
  private let lines = CAShapeLayer()
  private let knob = CAShapeLayer()
  private let arrows = CAShapeLayer()
  static let knobRadius: CGFloat = 14
  /// 가이드 선(옅은 파랑)과 같은 색 — 그림 선과 헷갈리지 않게.
  private static let color = UIColor(red: 0.29, green: 0.55, blue: 0.95, alpha: 1)

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    isHidden = true
    clipsToBounds = true
    lines.fillColor = nil
    lines.strokeColor = Self.color.withAlphaComponent(0.55).cgColor
    lines.lineWidth = 1.5
    lines.lineDashPattern = [7, 6]
    knob.fillColor = UIColor.white.cgColor
    knob.strokeColor = Self.color.cgColor
    knob.lineWidth = 2
    knob.shadowColor = UIColor.black.cgColor
    knob.shadowOpacity = 0.3
    knob.shadowRadius = 3
    knob.shadowOffset = CGSize(width: 0, height: 1)
    arrows.fillColor = nil
    arrows.strokeColor = Self.color.cgColor
    arrows.lineWidth = 2
    arrows.lineCap = .round
    arrows.lineJoin = .round
    for l in [lines, knob, arrows] { layer.addSublayer(l) }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  /// `xs`: 축들의 이 뷰 x(pt), `top`·`bottom`: 캔버스 위아래 끝의 y. `knobAt`이 있으면 그 자리에 손잡이를 그린다.
  func show(xs: [CGFloat], top: CGFloat, bottom: CGFloat, knobAt: CGPoint?) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let path = CGMutablePath()
    for x in xs {
      path.move(to: CGPoint(x: x, y: top))
      path.addLine(to: CGPoint(x: x, y: bottom))
    }
    lines.path = path
    if let c = knobAt {
      let r = Self.knobRadius
      knob.path = CGPath(
        ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil)
      // 좌우로 끈다는 표시: ‹ ›
      let a = CGMutablePath()
      let (w, h) = (r * 0.32, r * 0.36)
      a.move(to: CGPoint(x: c.x - r * 0.15, y: c.y - h))
      a.addLine(to: CGPoint(x: c.x - r * 0.15 - w, y: c.y))
      a.addLine(to: CGPoint(x: c.x - r * 0.15, y: c.y + h))
      a.move(to: CGPoint(x: c.x + r * 0.15, y: c.y - h))
      a.addLine(to: CGPoint(x: c.x + r * 0.15 + w, y: c.y))
      a.addLine(to: CGPoint(x: c.x + r * 0.15, y: c.y + h))
      arrows.path = a
    } else {
      knob.path = nil
      arrows.path = nil
    }
    isHidden = false
    CATransaction.commit()
  }

  func clear() {
    guard !isHidden else { return }
    lines.path = nil
    knob.path = nil
    arrows.path = nil
    isHidden = true
  }
}
