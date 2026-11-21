import FolioCore
import UIKit

/// 놓기(명세 9단계): 캔버스 위에 떠 있는 그림과 그 테두리. 레이어에 굽기 전이라 화면에만 그린다.
final class PlacementOverlayView: UIView {
  /// 놓는 동안 그림 아래의 기초선·구도 가이드가 비쳐 보이게 조금 옅게 띄운다. 구운 레이어는 그대로의 진하기다.
  static let floatingOpacity: Float = 0.75

  private let imageLayer = CALayer()
  private let outlineShadow = CAShapeLayer()
  private let outline = CAShapeLayer()
  private var shownID: UUID?

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    isHidden = true
    // 캔버스 밖으로 멀리 끈 그림이 위쪽 줄 위까지 덮지 않게.
    clipsToBounds = true
    imageLayer.anchorPoint = .zero
    imageLayer.position = .zero
    imageLayer.opacity = Self.floatingOpacity
    // 큰 그림을 줄여 보일 때 거칠어지지 않게.
    imageLayer.minificationFilter = .trilinear
    imageLayer.magnificationFilter = .linear
    for shape in [outlineShadow, outline] {
      shape.fillColor = nil
      shape.lineJoin = .round
    }
    outlineShadow.strokeColor = UIColor.black.withAlphaComponent(0.55).cgColor
    outlineShadow.lineWidth = 3
    outline.strokeColor = UIColor(Theme.signal).cgColor
    outline.lineWidth = 1.5
    outline.lineDashPattern = [8, 5]
    layer.addSublayer(imageLayer)
    layer.addSublayer(outlineShadow)
    layer.addSublayer(outline)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  /// `transform`: 그림 px → 이 뷰의 pt.
  func show(_ picture: PlacingPicture, placement: PicturePlacement, transform: CGAffineTransform) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    if shownID != picture.id {
      shownID = picture.id
      imageLayer.contents = picture.image
      imageLayer.bounds = CGRect(origin: .zero, size: placement.pictureSize)
    }
    imageLayer.setAffineTransform(transform)
    let (w, h) = (placement.pictureSize.width, placement.pictureSize.height)
    let corners = [
      CGPoint(x: 0, y: 0), CGPoint(x: w, y: 0), CGPoint(x: w, y: h), CGPoint(x: 0, y: h),
    ]
    .map { $0.applying(transform) }
    let path = CGMutablePath()
    path.addLines(between: corners)
    path.closeSubpath()
    outlineShadow.path = path
    outline.path = path
    isHidden = false
    CATransaction.commit()
  }

  func clear() {
    guard shownID != nil || !isHidden else { return }
    shownID = nil
    imageLayer.contents = nil
    outline.path = nil
    outlineShadow.path = nil
    isHidden = true
  }
}

/// 올가미(명세 9단계): 화면에만 보이는 점선. 레이어에 그리지 않는다.
final class LassoOverlayView: UIView {
  private let shadow = CAShapeLayer()
  private let line = CAShapeLayer()

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    isHidden = true
    clipsToBounds = true
    for shape in [shadow, line] {
      shape.lineJoin = .round
      shape.lineCap = .round
    }
    // 흰 종이와 검은 그림 어디서나 보이게 검은 테두리 위에 흰 점선.
    shadow.strokeColor = UIColor.black.withAlphaComponent(0.6).cgColor
    shadow.lineWidth = 3
    shadow.fillColor = nil
    line.strokeColor = UIColor.white.cgColor
    line.lineWidth = 1.5
    line.lineDashPattern = [6, 5]
    line.fillColor = nil
    layer.addSublayer(shadow)
    layer.addSublayer(line)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  /// `points`: 이 뷰의 pt. 닫힌 올가미면 안쪽을 아주 옅게 칠해 무엇을 둘렀는지 보인다.
  func show(_ points: [CGPoint], closed: Bool) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let path = CGMutablePath()
    path.addLines(between: points)
    if closed { path.closeSubpath() }
    shadow.path = path
    line.path = path
    shadow.fillColor = closed ? UIColor.white.withAlphaComponent(0.08).cgColor : nil
    isHidden = false
    CATransaction.commit()
  }

  func clear() {
    shadow.path = nil
    line.path = nil
    isHidden = true
  }
}
