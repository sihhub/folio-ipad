import CoreGraphics

// docs/spec.md 「캔버스」 version 1의 고정값. 게임 프로젝트와의 약속이므로 명세를 먼저 고친다.
public enum Format {
  public static let version = 1

  public static let canvasWidth = 6000
  public static let canvasHeight = 2400
  public static let labelGutter: Double = 240
  public static let panelWidth: Double = 1920

  public static let headTopY: Double = 120
  public static let soleY: Double = 2280
  public static let figureHeight: Double = soleY - headTopY

  public static let armAngleDegrees: Double = 30

  public static let headsOptions: [Double] = Array(stride(from: 5.0, through: 9.0, by: 0.5))
  public static let headsDefault: Double = 7

  public static var canvasRect: CGRect {
    CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight)
  }

  public static func headPx(heads: Double) -> Double {
    figureHeight / heads
  }

  public static func heightToY(_ height: Double, heads: Double) -> Double {
    soleY - height * headPx(heads: heads)
  }

  public static let panels: [Panel] = [
    Panel(view: .front, label: "정면", left: 240),
    Panel(view: .side, label: "옆", left: 2160),
    Panel(view: .back, label: "뒤", left: 4080),
  ]
}

public enum PanelView: String, CaseIterable, Sendable, Codable {
  case front, side, back
}

public struct Panel: Sendable, Equatable {
  public let view: PanelView
  public let label: String
  public let left: Double

  public var centerX: Double { left + Format.panelWidth / 2 }

  public var rect: CGRect {
    CGRect(x: left, y: 0, width: Format.panelWidth, height: Double(Format.canvasHeight))
  }

  /// 명세 「주고받는 폴더」의 파일 이름.
  public var fileName: String { "\(view.rawValue).png" }
}
