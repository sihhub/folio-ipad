import CoreGraphics
import Foundation

// 명세 8단계 「메카·소품 설정」: 정면 · 옆 · 위 3면도 칸에 모눈과 크기 비교 사람을 깔고 그린다.
// 저장 형식은 앱 내부용이라 약속에 들지 않는다. 캔버스와 칸 자리만 캐릭터 설정화(`Format`)와 같다.

/// 메카 설정(탈것·기계)과 소품 설정(손에 들거나 곳곳에 놓이는 물건). 같은 틀을 쓰고 탭만 다르다.
public enum DesignKind: String, Codable, CaseIterable, Sendable {
  case mecha, prop

  public var label: String {
    switch self {
    case .mecha: "메카 설정"
    case .prop: "소품 설정"
    }
  }

  /// 새로 만들 때 처음 골라 둔 크기(m).
  public var defaultSize: Double {
    switch self {
    case .mecha: 10
    case .prop: 1
    }
  }

  /// 새 이름 「메카 N」 · 「소품 N」의 앞말.
  public var namePrefix: String {
    switch self {
    case .mecha: "메카"
    case .prop: "소품"
    }
  }
}

/// 3면도의 칸. 자리는 설정화의 정면 · 옆 · 뒤 칸(`Format.panels`)과 같다.
public enum DesignView: String, CaseIterable, Sendable {
  case front, side, top

  public var label: String {
    switch self {
    case .front: "정면"
    case .side: "옆"
    case .top: "위"
    }
  }

  /// 추출 PNG 이름.
  public var fileName: String { "\(rawValue).png" }

  /// 캔버스 위 칸(설정화 칸과 같은 자리).
  public var rect: CGRect {
    switch self {
    case .front: Format.panels[0].rect
    case .side: Format.panels[1].rect
    case .top: Format.panels[2].rect
    }
  }
}

/// 새로 만들 때 고르는 크기(가장 긴 변, m).
public enum DesignSize {
  public static let options: [Double] = [0.3, 1, 2, 5, 10, 30, 100]

  /// 「0.3 m」 · 「10 m」.
  public static func label(_ meters: Double) -> String { "\(formatHeight(meters)) m" }
}

/// 길이 글자. 1 m 아래는 cm(1 cm 아래는 mm)로 적는다 — 「모눈 0.02 m」보다 「모눈 2 cm」가 바로 읽힌다.
public func formatLength(_ meters: Double) -> String {
  if meters >= 1 { return "\(formatHeight(meters)) m" }
  if meters >= 0.01 { return "\(formatHeight(meters * 100)) cm" }
  return "\(formatHeight(meters * 1000)) mm"
}

/// 메카 · 소품 설정 하나.
public struct DesignDocument: Codable, Equatable, Identifiable, LayeredDocument {
  /// 앱 안 폴더 이름. 사용자가 고치는 이름(`name`)과 나눠, 이름을 바꿔도 폴더는 그대로 둔다.
  public var id: String
  public var name: String
  public var kind: DesignKind
  /// 가장 긴 변(m). 기초선의 축척 · 모눈 · 크기 비교 사람이 여기서 정해진다. 바꿔도 그린 그림은 그대로다.
  public var size: Double
  public var layers: [LayerInfo]
  public var activeLayerID: UUID
  public var guideVisible: Bool
  public var guideOpacity: Double

  public init(
    id: String, name: String, kind: DesignKind, size: Double, layers: [LayerInfo],
    activeLayerID: UUID, guideVisible: Bool = true, guideOpacity: Double = 1
  ) {
    self.id = id
    self.name = name
    self.kind = kind
    self.size = size
    self.layers = layers
    self.activeLayerID = activeLayerID
    self.guideVisible = guideVisible
    self.guideOpacity = guideOpacity
  }

  public static func new(name: String, kind: DesignKind, size: Double? = nil) -> DesignDocument {
    let first = LayerInfo(name: "레이어 1")
    return DesignDocument(
      id: SceneDocument.makeID(), name: name, kind: kind, size: size ?? kind.defaultSize,
      layers: [first], activeLayerID: first.id)
  }

  public var canvasSize: (width: Int, height: Int) { (Format.canvasWidth, Format.canvasHeight) }

  /// 폴더 이름 규칙은 장면과 같다.
  public static func isValidID(_ id: String) -> Bool { SceneDocument.isValidID(id) }

  /// 「메카 N」 · 「소품 N」에서 지금 있는 가장 큰 N 다음 번호.
  public static func defaultName(kind: DesignKind, existing names: [String]) -> String {
    let prefix = "\(kind.namePrefix) "
    let numbers = names.compactMap { name -> Int? in
      guard name.hasPrefix(prefix) else { return nil }
      return Int(name.dropFirst(prefix.count))
    }
    return "\(prefix)\((numbers.max() ?? 0) + 1)"
  }
}

// MARK: - 기초선

/// 크기 비교에 세우는 것. 사람이 칸에 다 들어가지 않으면 손을 놓는다.
public enum SizeComparison: Sendable, Equatable {
  case person, hand
}

/// 기초선 한 줄(캔버스 px). 획 모양 없이 자로 그은 선이다.
public struct DesignGuideLine: Equatable, Sendable {
  public enum Kind: Sendable, Equatable {
    /// 칸 경계(설정화 칸 선과 같다).
    case border
    case grid
    /// 정면 · 옆 칸의 바닥선.
    case floor
    /// 정면 · 옆 칸의 가운데 세로선, 위 칸의 가운데 십자선.
    case center
  }

  public var kind: Kind
  public var from: CGPoint
  public var to: CGPoint
}

/// 칸 하나의 기초선.
public struct DesignPanelGuide: Equatable, Sendable {
  public var view: DesignView
  public var rect: CGRect
  public var lines: [DesignGuideLine]
  /// 크기 비교 사람 · 손(캔버스 px). 위 칸은 비어 있다.
  public var figure: [GuideStroke]
  /// `figure`가 차지하는 사각형(머리카락을 빼고 그린 것 그대로). 위 칸은 nil.
  public var figureBounds: CGRect?
}

/// 메카 · 소품 설정의 기초선(명세 8단계). 크기 하나로 축척 · 모눈 · 크기 비교 사람의 자리가 모두 정해진다.
public struct DesignGuide: Equatable, Sendable {
  /// 고른 크기가 칸 폭에서 차지하는 몫.
  public static let fill = 0.8
  /// 모눈이 칸 폭에 드는 칸 수.
  public static let gridCells: ClosedRange<Double> = 8...20
  public static let personHeight = 1.7
  /// 펼친 손의 길이(손목 → 가운뎃손가락 끝).
  public static let handLength = 0.19
  /// 바닥선 높이. 설정화의 발바닥과 같은 자리다.
  public static let floorY = Format.soleY
  /// 모눈을 까는 위아래 범위. 위쪽(머리 끝 위)은 칸 이름 · 모눈 글자 자리다.
  public static let gridTop = Format.headTopY
  /// 위 칸 십자의 가운데 높이.
  public static let topCenterY = (Format.headTopY + Format.soleY) / 2
  /// 물건 자리와 사람 사이, 사람과 칸 끝 사이(칸 폭에 대한 몫).
  static let gap = 0.02
  static let edge = 0.025

  public let size: Double
  /// 캔버스 px / m.
  public let scale: Double
  /// 모눈 간격(m).
  public let gridSpacing: Double
  public let comparison: SizeComparison
  public let panels: [DesignPanelGuide]

  public init(size: Double) {
    let size = size > 0 && size.isFinite ? size : DesignKind.mecha.defaultSize
    self.size = size
    let scale = Self.fill * Format.panelWidth / size
    self.scale = scale
    let spacing = designGridSpacing(panelMeters: Format.panelWidth / scale)
    gridSpacing = spacing
    let comparison: SizeComparison =
      Self.personHeight * scale <= Self.floorY - Self.gridTop ? .person : .hand
    self.comparison = comparison
    panels = DesignView.allCases.map { view in
      let rect = view.rect
      var panel = DesignPanelGuide(
        view: view, rect: rect,
        lines: designLines(view: view, rect: rect, spacing: spacing * scale), figure: [],
        figureBounds: nil)
      if view != .top {
        let (strokes, bounds) = comparisonFigure(
          comparison, view: view, rect: rect, scale: scale)
        panel.figure = strokes
        panel.figureBounds = bounds
      }
      return panel
    }
  }

  /// 칸 위에 적는 글자. 예: 「모눈 1 m」.
  public var gridLabel: String { "모눈 \(formatLength(gridSpacing))" }

  public func panel(_ view: DesignView) -> DesignPanelGuide {
    panels.first { $0.view == view }!
  }
}

/// 1 · 2 · 5 × 10ⁿ m 가운데 `panelMeters`(칸 폭)에 8~20칸이 드는 간격. 여럿이면 가장 큰 것 — 선이 적어 그림을 덜 가린다.
/// 8~20은 2.5배 넓이라 1 · 2 · 5 사이(가장 넓은 틈이 2 → 5의 2.5배)를 늘 하나는 품는다.
public func designGridSpacing(panelMeters: Double) -> Double {
  guard panelMeters > 0, panelMeters.isFinite else { return 1 }
  let cells = DesignGuide.gridCells
  // 칸 수를 셀 때 부동소수점 끝자리 때문에 경계(꼭 8칸 · 20칸)를 놓치지 않게.
  let tolerance = 1e-9
  let low = Int((log10(panelMeters / cells.upperBound)).rounded(.down)) - 1
  let high = Int((log10(panelMeters / cells.lowerBound)).rounded(.up)) + 1
  var best: Double?
  for exponent in low...high {
    for mantissa in [1.0, 2, 5] {
      let spacing = mantissa * pow(10, Double(exponent))
      let count = panelMeters / spacing
      guard count >= cells.lowerBound * (1 - tolerance), count <= cells.upperBound * (1 + tolerance)
      else { continue }
      best = max(best ?? 0, spacing)
    }
  }
  return best ?? panelMeters / 12
}

/// 칸 경계 · 모눈 · 바닥선 · 가운데 선. 모눈은 가운데 선(정면 · 옆은 바닥선도)에 맞춰 깐다 — 칸 수를 셀 때 바닥과 가운데에서
/// 바로 잴 수 있게.
func designLines(view: DesignView, rect: CGRect, spacing: Double) -> [DesignGuideLine] {
  let top = DesignGuide.gridTop
  let bottom = DesignGuide.floorY
  let centerX = rect.midX
  var lines: [DesignGuideLine] = [
    DesignGuideLine(
      kind: .border, from: CGPoint(x: rect.minX, y: rect.minY),
      to: CGPoint(x: rect.minX, y: rect.maxY))
  ]
  func vertical(_ kind: DesignGuideLine.Kind, _ x: Double) -> DesignGuideLine {
    DesignGuideLine(kind: kind, from: CGPoint(x: x, y: top), to: CGPoint(x: x, y: bottom))
  }
  func horizontal(_ kind: DesignGuideLine.Kind, _ y: Double) -> DesignGuideLine {
    DesignGuideLine(
      kind: kind, from: CGPoint(x: rect.minX, y: y), to: CGPoint(x: rect.maxX, y: y))
  }
  guard spacing > 0 else { return lines }
  // 칸 경계에 겹치는 모눈은 경계선이 대신한다.
  let inset = spacing * 1e-6
  var k = 0.0
  while centerX + k * spacing < rect.maxX - inset {
    lines.append(vertical(.grid, centerX + k * spacing))
    if k > 0, centerX - k * spacing > rect.minX + inset {
      lines.append(vertical(.grid, centerX - k * spacing))
    }
    k += 1
  }
  let originY = view == .top ? DesignGuide.topCenterY : bottom
  k = 0
  while originY - k * spacing >= top - inset {
    lines.append(horizontal(.grid, originY - k * spacing))
    if view == .top, k > 0, originY + k * spacing <= bottom + inset {
      lines.append(horizontal(.grid, originY + k * spacing))
    }
    k += 1
  }
  lines.append(vertical(.center, centerX))
  if view == .top {
    lines.append(horizontal(.center, DesignGuide.topCenterY))
  } else {
    lines.append(horizontal(.floor, bottom))
  }
  return lines
}

// MARK: - 크기 비교 사람 · 손

/// 크기 비교에 쓰는 몸: 0단계 기본값(7등신 · 보통).
private var comparisonProportions: ProportionSet { .defaults(heads: Format.headsDefault) }

/// 작게 그려지는 사람은 얼굴 · 손가락 마디 같은 세부가 뭉쳐 얼룩이 된다 — 이보다 작으면 윤곽(머리 · 몸통 · 팔다리)만 남긴다(px).
let comparisonDetailHeight = 600.0

/// 칸 하나의 크기 비교 사람(차렷) 또는 펼친 손. 바닥선 위, 물건 자리(칸 가운데 `fill`) 오른쪽 옆에 같은 축척으로 세운다.
/// 칸 끝을 넘으면 칸 안으로 당긴다 — 작은 크기에서는 물건 자리에 조금 걸친다.
func comparisonFigure(
  _ comparison: SizeComparison, view: DesignView, rect: CGRect, scale: Double
) -> ([GuideStroke], CGRect?) {
  let (shape, length) =
    comparison == .person
    ? (comparisonPerson(view: view), DesignGuide.personHeight)
    : (comparisonHand(view: view), DesignGuide.handLength)
  let box = bounds(of: shape)
  guard !box.isNull, box.height > 0 else { return ([], nil) }
  let unit = length * scale / box.height
  let width = box.width * unit
  let objectRight = rect.midX + rect.width * DesignGuide.fill / 2
  let left = min(
    objectRight + rect.width * DesignGuide.gap,
    rect.maxX - rect.width * DesignGuide.edge - width)
  let detailed = comparison == .hand || length * scale >= comparisonDetailHeight
  let kept = shape.filter { stroke in
    detailed || [.head, .torso, .limb].contains(stroke.kind)
  }
  let strokes = kept.map { stroke in
    GuideStroke(
      kind: stroke.kind,
      points: stroke.points.map { p in
        CGPoint(
          x: left + (p.x - box.minX) * unit, y: DesignGuide.floorY - (p.y - box.minY) * unit)
      }, closed: stroke.closed)
  }
  let placed = CGRect(
    x: left, y: DesignGuide.floorY - box.height * unit, width: width, height: box.height * unit)
  return (strokes, placed)
}

extension DesignView {
  /// 사람 · 손을 그릴 설정화 칸 방향. 옆 칸은 설정화처럼 화면 왼쪽을 바라본다 — 오른쪽 옆에 선 사람이 물건 쪽을 본다.
  var sheetView: PanelView {
    switch self {
    case .front: .front
    case .side, .top: .side
    }
  }
}

/// 차렷 자세 마네킹(가이드 그림체). 머리카락 부피는 뺀다 — 머리 끝이 키 1.7 m에 그대로 닿게.
func comparisonPerson(view: DesignView) -> [FigureStroke] {
  let proportions = comparisonProportions
  let pose = preset(.attention)
  let forms = BodyFormsCache.shared.forms(.init(motion: .attention, proportions: proportions)) {
    BodyForms(
      Skeleton(proportions: proportions).pose(.attention), hands: pose.hands,
      toeBend: pose.toeBend)
  }
  return sheetFigure(view: view.sheetView, forms: forms).filter { $0.kind != .hair }
}

/// 펼친 손 하나를 손목을 바닥에 대고 손끝이 위로 서게 세운다. 손만 그리는 길이 따로 없어, 설정화 기초선(A자 자세, 손바닥이 앞을 본다)
/// 에서 캐릭터 왼손의 손 선만 떼어 손목 둘레로 돌린다 — 정면 칸은 손바닥, 옆 칸은 엄지 쪽 옆모습이 된다.
func comparisonHand(view: DesignView) -> [FigureStroke] {
  let proportions = comparisonProportions
  let sheetView = view.sheetView
  guard let strokes = sheetFigures(proportions: proportions)[sheetView] else { return [] }
  let arm = armLine(view: sheetView, proportions: proportions)
  let wrist = arm.wrist
  let along = CGPoint(x: wrist.x - arm.shoulder.x, y: wrist.y - arm.shoulder.y)
  let turn = Double.pi / 2 - atan2(along.y, along.x)
  let (c, s) = (cos(turn), sin(turn))
  // 정면 칸에서는 두 손이 다 보여 캐릭터 왼손(+x 쪽)만 쓴다. 옆 칸에서는 가까운 왼손만 그려져 있다.
  let hand = strokes.filter { stroke in
    stroke.kind == .hand && (sheetView != .front || stroke.points.allSatisfy { $0.x > 0 })
  }
  return hand.map { stroke in
    var turned = stroke
    turned.points = stroke.points.map { p in
      let (dx, dy) = (p.x - wrist.x, p.y - wrist.y)
      return CGPoint(x: wrist.x + dx * c - dy * s, y: wrist.y + dx * s + dy * c)
    }
    return turned
  }
}
