import FolioCore
import UIKit

/// 「비율 고치기」 손잡이(명세 3단계). 좌표는 캔버스 px.
enum ProportionHandle: Equatable {
  /// 어깨·가랑이·무릎 높이선. 세 칸과 선 이름 칸 어디서든 위아래로 끈다.
  case line(ProportionSet.Measure)
  /// 정면 칸의 어깨·고관절. `side`는 화면 오른쪽 +1, 왼쪽 −1. 값이 폭 하나라 좌우는 늘 함께 움직인다.
  case joint(ProportionSet.Measure, side: Double)

  static let lineMeasures: [ProportionSet.Measure] = [.shoulder, .crotch, .knee]
  static let jointMeasures: [ProportionSet.Measure] = [.shoulderWidth, .hipWidth]

  var measure: ProportionSet.Measure {
    switch self {
    case .line(let m), .joint(let m, _): m
    }
  }

  static var frontPanel: Panel { Format.panels.first { $0.view == .front }! }

  static func lineY(_ measure: ProportionSet.Measure, in p: ProportionSet) -> Double {
    Format.heightToY(p[measure], heads: p.heads)
  }

  /// 폭은 관절 중심 사이 거리라 손잡이는 그 관절의 높이선 위, 칸 중심에서 폭의 절반만큼 옆에 놓인다.
  static func jointPoint(_ measure: ProportionSet.Measure, side: Double, in p: ProportionSet)
    -> CGPoint
  {
    let height: ProportionSet.Measure = measure == .shoulderWidth ? .shoulder : .crotch
    let unit = Format.headPx(heads: p.heads)
    return CGPoint(
      x: frontPanel.centerX + side * p[measure] / 2 * unit, y: lineY(height, in: p))
  }

  /// `tolerance`는 캔버스 px. 관절 손잡이는 높이선 위에 있으므로 먼저 본다 — 그래야 어깨선 위에서도 폭을 잡을 수 있다.
  static func hit(_ point: CGPoint, tolerance: Double, in p: ProportionSet) -> ProportionHandle? {
    var best: (handle: ProportionHandle, distance: Double)?
    for m in jointMeasures {
      for side in [-1.0, 1.0] {
        let c = jointPoint(m, side: side, in: p)
        let d = Double(hypot(point.x - c.x, point.y - c.y))
        if d <= tolerance, d < (best?.distance ?? .infinity) { best = (.joint(m, side: side), d) }
      }
    }
    if let best { return best.handle }
    let canvas = Format.canvasRect.insetBy(dx: -tolerance, dy: -tolerance)
    guard canvas.contains(point) else { return nil }
    // 낮은 등신에서는 선이 화면에서 몇 pt 차이로 붙어 있어, 가장 가까운 선을 잡는다.
    for m in lineMeasures {
      let d = abs(Double(point.y) - lineY(m, in: p))
      if d <= tolerance, d < (best?.distance ?? .infinity) { best = (.line(m), d) }
    }
    return best?.handle
  }

  /// 잡은 자리에서 `delta`(캔버스 px)만큼 끈 값. 범위·순서는 받는 쪽(`ProportionSet.set`)이 지킨다.
  /// 잡은 순간의 값에서 재므로, 범위 끝에서 멈춘 뒤 되돌아오면 손가락과 다시 맞는다.
  func value(from start: ProportionSet, delta: CGVector) -> Double {
    let unit = Format.headPx(heads: start.heads)
    switch self {
    case .line(let m): return start[m] - delta.dy / unit
    case .joint(let m, let side): return start[m] + 2 * side * delta.dx / unit
    }
  }
}

/// 캔버스 위에 손잡이를 화면 크기 그대로 그린다 — 확대·축소해도 손잡이 크기와 잡히는 거리가 같게.
/// 터치는 받지 않는다(캔버스 뷰가 받아 손잡이를 고른다).
final class ProportionHandleView: UIView {
  private var proportions: ProportionSet?
  private var active: ProportionHandle?
  private var canvasTransform = ViewTransform(zoom: 1, offset: .zero)

  private static let accent = UIColor(red: 0.851, green: 0.38, blue: 0.11, alpha: 1)

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    backgroundColor = .clear
    isUserInteractionEnabled = false
    contentMode = .redraw
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  /// `proportions`가 nil이면 손잡이를 숨긴다.
  func update(
    proportions: ProportionSet?, active: ProportionHandle?, transform: ViewTransform
  ) {
    let changed =
      proportions != self.proportions || active != self.active
      || (proportions != nil
        && (transform.zoom != canvasTransform.zoom || transform.offset != canvasTransform.offset))
    self.proportions = proportions
    self.active = active
    canvasTransform = transform
    isHidden = proportions == nil
    if changed { setNeedsDisplay() }
  }

  private func toView(_ p: CGPoint) -> CGPoint {
    CGPoint(
      x: p.x * canvasTransform.zoom + canvasTransform.offset.x,
      y: p.y * canvasTransform.zoom + canvasTransform.offset.y)
  }

  override func draw(_ rect: CGRect) {
    guard let p = proportions, let ctx = UIGraphicsGetCurrentContext() else { return }
    let left = toView(CGPoint(x: 0, y: 0)).x
    let right = toView(CGPoint(x: Double(Format.canvasWidth), y: 0)).x
    let accent = Self.accent

    for m in ProportionHandle.lineMeasures {
      let isActive = active == .line(m)
      let y = toView(CGPoint(x: 0, y: ProportionHandle.lineY(m, in: p))).y
      ctx.setStrokeColor(accent.withAlphaComponent(isActive ? 0.9 : 0.45).cgColor)
      ctx.setLineWidth(isActive ? 3 : 1.5)
      ctx.move(to: CGPoint(x: left, y: y))
      ctx.addLine(to: CGPoint(x: right, y: y))
      ctx.strokePath()
      // 선 이름 칸 끝과 옆·뒤 칸 왼쪽에 손잡이를 둔다 — 선 어디를 잡아도 끌린다는 표시.
      // 정면 칸은 선 이름 칸 손잡이와 붙어 겹쳐 보이므로 두지 않는다.
      let knobs = [Format.labelGutter] + Format.panels.dropFirst().map { $0.left + 140 }
      for x in knobs {
        drawLineKnob(ctx, at: CGPoint(x: toView(CGPoint(x: x, y: 0)).x, y: y), active: isActive)
      }
    }

    for m in ProportionHandle.jointMeasures {
      for side in [-1.0, 1.0] {
        let isActive = active?.measure == m
        let c = toView(ProportionHandle.jointPoint(m, side: side, in: p))
        drawJointKnob(ctx, at: c, active: isActive)
      }
    }

    if let active {
      let anchor: CGPoint
      switch active {
      case .line(let m):
        anchor = CGPoint(
          x: toView(CGPoint(x: Format.labelGutter, y: 0)).x + 18,
          y: toView(CGPoint(x: 0, y: ProportionHandle.lineY(m, in: p))).y)
      case .joint(let m, _):
        anchor = toView(ProportionHandle.jointPoint(m, side: 1, in: p))
      }
      drawValueBubble(
        "\(active.measure.label) \(formatHeight(p[active.measure]))",
        near: CGPoint(x: anchor.x + 16, y: anchor.y - 34))
    }
  }

  private func drawLineKnob(_ ctx: CGContext, at c: CGPoint, active: Bool) {
    let r: CGFloat = active ? 12 : 9
    let knob = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
    ctx.setFillColor(UIColor.white.cgColor)
    ctx.fillEllipse(in: knob)
    ctx.setStrokeColor(Self.accent.cgColor)
    ctx.setLineWidth(2)
    ctx.strokeEllipse(in: knob)
    // 위아래로 끈다는 표시.
    ctx.setFillColor(Self.accent.cgColor)
    let a = r * 0.45
    for dir: CGFloat in [-1, 1] {
      ctx.move(to: CGPoint(x: c.x - a, y: c.y + dir * a * 0.35))
      ctx.addLine(to: CGPoint(x: c.x + a, y: c.y + dir * a * 0.35))
      ctx.addLine(to: CGPoint(x: c.x, y: c.y + dir * a * 1.25))
      ctx.closePath()
      ctx.fillPath()
    }
  }

  private func drawJointKnob(_ ctx: CGContext, at c: CGPoint, active: Bool) {
    let r: CGFloat = active ? 14 : 11
    let knob = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
    ctx.setFillColor(Self.accent.cgColor)
    ctx.fillEllipse(in: knob)
    ctx.setStrokeColor(UIColor.white.cgColor)
    ctx.setLineWidth(2)
    ctx.strokeEllipse(in: knob)
    // 좌우로 끈다는 표시.
    ctx.setFillColor(UIColor.white.cgColor)
    let a = r * 0.45
    for dir: CGFloat in [-1, 1] {
      ctx.move(to: CGPoint(x: c.x + dir * a * 0.35, y: c.y - a))
      ctx.addLine(to: CGPoint(x: c.x + dir * a * 0.35, y: c.y + a))
      ctx.addLine(to: CGPoint(x: c.x + dir * a * 1.25, y: c.y))
      ctx.closePath()
      ctx.fillPath()
    }
  }

  /// 기초선 글자는 화면에 맞추면 몇 pt라, 끄는 값은 손잡이 옆에 크게 따로 보인다.
  private func drawValueBubble(_ text: String, near origin: CGPoint) {
    let attributes: [NSAttributedString.Key: Any] = [
      .font: UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold),
      .foregroundColor: UIColor.white,
    ]
    let string = text as NSString
    let size = string.size(withAttributes: attributes)
    var box = CGRect(
      x: origin.x, y: origin.y, width: size.width + 16, height: size.height + 8)
    box.origin.x = min(max(box.minX, 4), bounds.width - box.width - 4)
    box.origin.y = min(max(box.minY, 4), bounds.height - box.height - 4)
    Self.accent.setFill()
    UIBezierPath(roundedRect: box, cornerRadius: box.height / 2).fill()
    string.draw(at: CGPoint(x: box.minX + 8, y: box.minY + 4), withAttributes: attributes)
  }
}
