import CoreGraphics
import Foundation

// 명세 6단계 「구도 읽기」. 그림에서 직선·돌출 영역을 찾는 일(Vision)은 앱이 하고, 여기서는 그 결과(선분·점)만 받아
// 우리 가이드 말(구도선·지평선·소실점·앵글·렌즈)로 바꾼다 — 그림 없이 합성 선과 점으로 시험할 수 있게.
// 저장 형식은 앱 내부용이라 약속에 들지 않는다.

/// 그림 위 선분 하나. 그림 px, 왼쪽 위가 0이고 아래로 +.
public struct LineSegment: Equatable, Sendable {
  public var a: CGPoint
  public var b: CGPoint

  public init(_ a: CGPoint, _ b: CGPoint) {
    self.a = a
    self.b = b
  }

  public var length: Double { hypot(b.x - a.x, b.y - a.y) }
}

/// 소실점. 위치는 그림 폭·높이에 대한 비율(왼쪽 위 0)이고 그림 밖일 수 있다.
public struct VanishingPoint: Codable, Equatable, Sendable {
  /// 가로 방향(바닥·지붕·벽의 수평선)이 모이는 점은 지평선 위에 있고, 세로 방향(기둥·벽 모서리)이 모이는 점은 위나 아래에 있다.
  public enum Role: String, Codable, Sendable {
    case horizontal, vertical
  }

  public var position: CGPoint
  public var role: Role
  /// 이 점으로 모이는 선들이 소실점에서 보아 벌어진 각도(도). 소실점이 하나뿐일 때 렌즈를 짐작하는 데 쓴다.
  public var spread: Double

  public init(position: CGPoint, role: Role = .horizontal, spread: Double = 0) {
    self.position = position
    self.role = role
    self.spread = spread
  }
}

/// 지평선(카메라 눈높이).
public struct HorizonLine: Codable, Equatable, Sendable {
  /// 그림 가로 가운데에서의 높이. 그림 높이에 대한 비율(위 0 · 아래 1)이고 그림 밖일 수 있다.
  public var height: Double
  /// 기울기(더치), 도. 시계 방향이 + — 장면 카메라의 기울기와 같은 부호라 그대로 옮겨 쓴다.
  public var tilt: Double

  public init(height: Double, tilt: Double = 0) {
    self.height = height
    self.tilt = tilt
  }

  /// 가로 비율 `x`에서의 높이(그림 높이 비율). `aspect`는 그림 가로 ÷ 세로.
  public func height(at x: Double, aspect: Double) -> Double {
    height + (x - 0.5) * aspect * tan(tilt * .pi / 180)
  }
}

/// 읽은 구도 — 우리 가이드 말로. 자리는 모두 그림 폭·높이에 대한 비율이다.
public struct ReadComposition: Codable, Equatable, Sendable {
  /// 그림 가로 ÷ 세로.
  public var aspect: Double
  public var grid: CompositionGrid
  public var horizon: HorizonLine?
  /// 센 순서(강한 것부터). 아주 먼 점(나란한 선 묶음)도 기울기를 읽는 데 쓰려고 남긴다 — 셀 때는 뺀다.
  public var vanishingPoints: [VanishingPoint]
  /// 주인공 자리(시선이 가는 곳).
  public var subject: CGPoint?
  /// 건물 선: 소실점마다 그 점으로 모인 강한 직선(그림 비율). 없던 읽기는 nil로 읽힌다.
  public var buildingLines: [BuildingLine]?

  public init(
    aspect: Double, grid: CompositionGrid = .thirds, horizon: HorizonLine? = nil,
    vanishingPoints: [VanishingPoint] = [], subject: CGPoint? = nil,
    buildingLines: [BuildingLine]? = nil
  ) {
    self.aspect = aspect
    self.grid = grid
    self.horizon = horizon
    self.vanishingPoints = vanishingPoints
    self.subject = subject
    self.buildingLines = buildingLines
  }
}

/// 그림에서 찾은 강한 직선 하나(건물 모서리·창틀·길 가장자리). 끝점은 그림 비율.
public struct BuildingLine: Codable, Equatable, Sendable {
  public var a: CGPoint
  public var b: CGPoint
  /// 이 선이 모이는 소실점(`ReadComposition.vanishingPoints`의 자리). 소실점을 지우면 nil.
  public var vanishingPoint: Int?

  public init(a: CGPoint, b: CGPoint, vanishingPoint: Int?) {
    self.a = a
    self.b = b
    self.vanishingPoint = vanishingPoint
  }
}

extension ReadComposition {
  /// 건물 선을 그 소실점 쪽으로 늘인 것(그림 비율): 소실점에서 먼 끝에서 시작해 소실점까지. 소실점이 그림 크기의 3배보다
  /// 멀면 거기까지 가지 않고 선 길이의 4배만큼만 늘인다 — 그림 밖 멀리까지 뻗는 선은 겹쳐 볼 때 쓸모가 없다.
  public var extendedBuildingLines: [(CGPoint, CGPoint)] {
    (buildingLines ?? []).map(extended)
  }

  public func extended(_ line: BuildingLine) -> (CGPoint, CGPoint) {
    guard let i = line.vanishingPoint, vanishingPoints.indices.contains(i) else {
      return (line.a, line.b)
    }
    let v = vanishingPoints[i].position
    func d(_ p: CGPoint) -> Double { hypot((p.x - v.x) * aspect, p.y - v.y) }
    let (far, near) = d(line.a) >= d(line.b) ? (line.a, line.b) : (line.b, line.a)
    if hypot((v.x - 0.5) * aspect, v.y - 0.5) <= 3 * max(aspect, 1) { return (far, v) }
    let (dx, dy) = (near.x - far.x, near.y - far.y)
    return (far, CGPoint(x: near.x + dx * 3, y: near.y + dy * 3))
  }
}

/// 구도선 하나가 그림에 맞는 정도(0~1).
public struct GridScore: Codable, Equatable, Sendable {
  public var grid: CompositionGrid
  public var score: Double

  public init(grid: CompositionGrid, score: Double) {
    self.grid = grid
    self.score = score
  }
}

/// 참고 그림 겹침 — 각각 켜고 끈다.
public enum ReferenceOverlay: String, CaseIterable, Codable, Sendable {
  /// 사람 뼈대는 장면 참고 스케치에서만 겹친다(새 스케치의 참고 구도에는 긋지 않는다).
  case grid, horizon, perspective, buildings, subject, people

  public var label: String {
    switch self {
    case .grid: "구도선"
    case .horizon: "지평선"
    case .perspective: "소실점"
    case .buildings: "건물 선"
    case .subject: "주인공 자리"
    case .people: "사람 뼈대"
    }
  }

  /// 그 탭의 참고 스케치에 겹치는 선(명세 「참고 스케치」 표).
  public static func shown(in kind: ReferenceKind) -> [ReferenceOverlay] {
    switch kind {
    case .character, .mecha, .prop: []
    case .world: [.horizon, .perspective, .buildings]
    case .story: [.grid, .horizon, .subject, .people]
    }
  }
}

/// 참고 그림 하나를 읽은 결과. 그림 옆에 저장한다.
public struct CompositionReading: Codable, Equatable, Sendable {
  /// 읽는 규칙을 바꾸면 올린다 — 낮은 것은 다시 읽는다.
  /// 2: 선분을 LSD식으로 찾고 소실점을 맨해튼 가정 단계로 찾게 바꿨다. 1로 읽은 것은 대부분 틀려서 다시 읽는다.
  public static let currentVersion = 2

  public var version: Int
  /// 자동으로 읽은 값. 「자동으로 되돌리기」가 여기로 돌아간다.
  public var detected: ReadComposition
  /// 보이고 쓰는 값. 처음에는 `detected`와 같고, 끌어 고치거나 구도선 종류를 바꾸면 여기만 바뀐다.
  public var current: ReadComposition
  public var gridScores: [GridScore]
  /// 돌출 영역(그림 비율).
  public var salientBox: CGRect?
  /// 찾은 직선 수.
  public var lineCount: Int
  public var hiddenOverlays: Set<ReferenceOverlay>

  public init(
    detected: ReadComposition, gridScores: [GridScore] = [], salientBox: CGRect? = nil,
    lineCount: Int = 0
  ) {
    version = Self.currentVersion
    self.detected = detected
    current = detected
    self.gridScores = gridScores
    self.salientBox = salientBox
    self.lineCount = lineCount
    hiddenOverlays = []
  }

  public var isEdited: Bool { current != detected }

  public func shows(_ overlay: ReferenceOverlay) -> Bool { !hiddenOverlays.contains(overlay) }
}

// MARK: - 짐작 규칙 (앵글·렌즈)

/// 이 거리(그림 높이 배수, 그림 가운데에서) 안의 소실점만 센다. 그보다 먼 점은 선들이 거의 나란하다는 뜻이다.
public let countedVanishingDistance = 6.0

extension ReadComposition {
  /// 그림 가운데를 0으로 둔 높이 단위 좌표 — 가로·세로 같은 축척이라 각도를 그대로 잴 수 있다.
  func centered(_ p: CGPoint) -> CGPoint {
    CGPoint(x: (p.x - 0.5) * aspect, y: p.y - 0.5)
  }

  /// 「소실점 N개」로 세는 점.
  public var countedVanishingPoints: [VanishingPoint] {
    vanishingPoints.filter {
      hypot(centered($0.position).x, centered($0.position).y) <= countedVanishingDistance
    }
  }

  public var lens: Lens {
    estimateLens(vanishingPoints.map { (centered($0.position), $0.role, $0.spread) })
  }

  public var angle: CameraAngle {
    estimateAngle(
      horizon: horizon, aspect: aspect, lens: lens,
      verticalPoint: vanishingPoints.first { $0.role == .vertical }.map { centered($0.position) })
  }

  /// 읽은 앵글. 근거(지평선이나, 셀 만큼 가까운 세로 소실점 — `estimateAngle`이 보는 것)가 없으면 nil이다.
  /// 그때 `angle`은 눈높이로 떨어질 뿐 읽은 값이 아니어서 요약 줄에 쓰지 않는다 — 원근이 없는 정면도에 「눈높이」가 붙던 것.
  public var readAngle: CameraAngle? {
    let vertical = vanishingPoints.first { $0.role == .vertical }.map { centered($0.position) }
    let hasVertical = vertical.map { hypot($0.x, $0.y) <= countedVanishingDistance } ?? false
    return horizon != nil || hasVertical ? angle : nil
  }

  /// 한 줄 요약. 예: 「3분할 · 로우 앵글 · 광각 · 소실점 2개 · 기울기 4°」
  public var summary: String {
    let count = countedVanishingPoints.count
    let points = count == 0 ? "소실점 못 찾음" : "소실점 \(count)개"
    let tilt: String
    if let horizon {
      let degrees = Int(horizon.tilt.rounded())
      tilt = "기울기 " + (degrees < 0 ? "−\(-degrees)°" : "\(degrees)°")
    } else {
      tilt = "지평선 못 찾음"
    }
    return [grid.label, readAngle?.label, lens.label, points, tilt].compactMap { $0 }
      .joined(separator: " · ")
  }
}

/// 렌즈 짐작. 소실점은 그림 가운데를 0으로 둔 높이 단위 좌표.
///
/// - 서로 직각인 두 방향(가로 두 방향, 또는 가로와 세로)의 소실점 v₁·v₂가 있으면 초점 거리는 f² = −(v₁·v₂)다
///   (그림 가운데가 광축이라고 본다). 그 f로 세로 화각을 구해 46° 이상은 광각, 23° 이상은 표준, 그보다 좁으면 망원 —
///   경계는 우리 렌즈(60°·35°·15°) 사이의 가운데쯤이다.
/// - 소실점이 하나뿐이면 초점 거리를 풀 수 없다. 그 점으로 모이는 선이 90° 넘게 벌어져 있으면 원근이 센 광각, 아니면 표준으로 본다.
/// - 센 소실점이 없고 먼 점(나란한 선 묶음)이 둘 이상이면 원근이 납작한 망원이다. 나란한 묶음이 하나뿐이거나 선이 없으면
///   말해 주는 것이 없어 표준으로 본다.
func estimateLens(_ points: [(position: CGPoint, role: VanishingPoint.Role, spread: Double)])
  -> Lens
{
  let counted = points.filter { hypot($0.position.x, $0.position.y) <= countedVanishingDistance }
  var focal: Double?
  for i in counted.indices {
    for j in counted.indices where j > i {
      let (a, b) = (counted[i], counted[j])
      // 세로 소실점끼리는 같은 방향이라 직각이 아니다.
      guard !(a.role == .vertical && b.role == .vertical) else { continue }
      let f2 = -(a.position.x * b.position.x + a.position.y * b.position.y)
      if f2 > 1e-6 {
        focal = f2.squareRoot()
        break
      }
    }
    if focal != nil { break }
  }
  if let focal {
    return lens(verticalFieldOfView: 2 * atan(0.5 / focal) * 180 / .pi)
  }
  if counted.count == 1 { return counted[0].spread > 90 ? .wide : .standard }
  if counted.isEmpty, points.count >= 2 { return .telephoto }
  return .standard
}

/// 세로 화각(도)에 가장 가까운 우리 렌즈.
public func lens(verticalFieldOfView degrees: Double) -> Lens {
  if degrees >= 46 { return .wide }
  if degrees >= 23 { return .standard }
  return .telephoto
}

/// 이보다 작은 카메라 높이각(도)은 눈높이로 본다.
public let eyeLevelPitch = 8.0

/// 앵글 짐작. 지평선은 카메라 눈높이에 걸린다 — 그림 가운데(광축)보다 아래에 있으면 카메라가 위를 올려다보고(로우),
/// 위에 있으면 내려다본다(하이). 그 거리를 렌즈 화각으로 카메라 높이각으로 바꿔 `eyeLevelPitch`(8°) 안이면 눈높이다.
/// 지평선이 없으면 세로선이 모이는 쪽으로 본다 — 위로 모이면 로우, 아래로 모이면 하이.
func estimateAngle(horizon: HorizonLine?, aspect: Double, lens: Lens, verticalPoint: CGPoint?)
  -> CameraAngle
{
  if let horizon {
    let pitch = cameraPitch(horizon: horizon, lens: lens)
    if pitch > eyeLevelPitch { return .low }
    if pitch < -eyeLevelPitch { return .high }
    return .eye
  }
  if let v = verticalPoint, hypot(v.x, v.y) <= countedVanishingDistance {
    return v.y < 0 ? .low : .high
  }
  return .eye
}

/// 지평선 자리가 뜻하는 카메라 높이각(도, 올려다보면 +). 지평선이 광축에서 수직으로 떨어진 거리 d와 초점 거리 f로
/// tan(높이각) = d / f.
public func cameraPitch(horizon: HorizonLine, lens: Lens) -> Double {
  let f = 0.5 / tan(lens.verticalFieldOfView * .pi / 360)
  let d = (horizon.height - 0.5) * cos(horizon.tilt * .pi / 180)
  return atan(d / f) * 180 / .pi
}

// MARK: - 읽기

/// 앱이 그림에서 찾아 넘기는 것.
public struct CompositionEvidence: Sendable {
  /// 선분을 잰 그림 크기(px).
  public var size: CGSize
  public var segments: [LineSegment]
  /// Vision 지평선 검출의 기울기(도, 시계 방향 +). 못 찾았으면 nil.
  public var visionTilt: Double?
  /// 돌출 영역의 가운데(그림 비율).
  public var subject: CGPoint?
  public var salientBox: CGRect?

  public init(
    size: CGSize, segments: [LineSegment], visionTilt: Double? = nil, subject: CGPoint? = nil,
    salientBox: CGRect? = nil
  ) {
    self.size = size
    self.segments = segments
    self.visionTilt = visionTilt
    self.subject = subject
    self.salientBox = salientBox
  }
}

/// 직선 → 소실점 → 지평선, 돌출 영역 → 주인공 자리 → 구도선.
public func readComposition(_ evidence: CompositionEvidence) -> CompositionReading {
  let size = evidence.size
  let aspect = size.height > 0 ? size.width / size.height : 1
  let points = findVanishingPoints(evidence.segments, size: size)
  let buildings = buildingLines(points, segments: evidence.segments, size: size)
  let lens = estimateLens(points.map { ($0.centered, $0.role, $0.spread) })
  let horizon = estimateHorizon(points, visionTilt: evidence.visionTilt, lens: lens, aspect: aspect)
  // 돌출 영역을 못 찾으면 가운데에 둔다 — 끌어 고칠 손잡이는 늘 있어야 한다.
  let subject = evidence.subject ?? CGPoint(x: 0.5, y: 0.5)
  let scores = scoreGrids(
    subject: subject, segments: evidence.segments, horizon: horizon, size: size)
  let grid = scores.first?.grid ?? .thirds
  let composition = ReadComposition(
    aspect: aspect, grid: grid, horizon: horizon, vanishingPoints: points.map(\.point),
    subject: subject, buildingLines: buildings)
  return CompositionReading(
    detected: composition, gridScores: scores, salientBox: evidence.salientBox,
    lineCount: evidence.segments.count)
}

/// 건물 선으로 남기는 선 수: 소실점마다 가장 긴 것 `buildingLinesPerPoint`개.
let buildingLinesPerPoint = 14

/// 셀 수 있는 소실점마다 그 점으로 모인 선 가운데 긴 것을 건물 선으로 남긴다. 나란한 선 묶음(아주 먼 점)은 정면의 가로·세로선이라
/// 늘여도 새로 알려 주는 것이 없어 뺀다.
func buildingLines(_ fits: [VanishingFit], segments: [LineSegment], size: CGSize) -> [BuildingLine]
{
  guard size.width > 0, size.height > 0 else { return [] }
  var result: [BuildingLine] = []
  for (index, fit) in fits.enumerated() where fit.isCounted {
    let strongest = fit.inliers.sorted { segments[$0].length > segments[$1].length }
      .prefix(buildingLinesPerPoint)
    for k in strongest {
      let s = segments[k]
      result.append(
        BuildingLine(
          a: CGPoint(x: s.a.x / size.width, y: s.a.y / size.height),
          b: CGPoint(x: s.b.x / size.width, y: s.b.y / size.height), vanishingPoint: index))
    }
  }
  return result
}

// MARK: - 그림에서 바로 읽기

/// 구도를 읽을 때 그림을 줄이는 긴 변(px). 768에서는 프레스코의 원근선(바닥 무늬·궁륭 띠)이 너무 짧아 거의 잡히지 않는다.
public let compositionAnalysisSide = 1024

/// 회색조 그림에서 구도를 읽는다: 직선 찾기(LSD식) → 테두리·곡선 조각·짧은 선 거르기 → 소실점·지평선·구도선.
/// Vision이 찾는 지평선 기울기와 돌출 영역은 앱이 넘긴다(맥 시험에서는 없다).
public func readComposition(
  _ gray: GrayImage, visionTilt: Double? = nil, subject: CGPoint? = nil, salientBox: CGRect? = nil
) -> CompositionReading {
  readComposition(
    CompositionEvidence(
      size: CGSize(width: gray.width, height: gray.height), segments: straightSegments(gray),
      visionTilt: visionTilt, subject: subject, salientBox: salientBox))
}

/// 구도 읽기에 쓰는 선분: 긴 변의 2%보다 긴 것, 그림 테두리를 따라가는 것(액자·화면 끝)과 곡선 조각을 뺀 것, 긴 것부터 최대 900개.
public func straightSegments(_ gray: GrayImage) -> [LineSegment] {
  let (w, h) = (Double(gray.width), Double(gray.height))
  let minimum = 0.02 * max(w, h)
  let m = 3.0
  func border(_ s: LineSegment) -> Bool {
    (s.a.x < m && s.b.x < m) || (s.a.x > w - m && s.b.x > w - m) || (s.a.y < m && s.b.y < m)
      || (s.a.y > h - m && s.b.y > h - m)
  }
  return Array(
    removingCurvePieces(detectLineSegments(gray)).filter { $0.length >= minimum && !border($0) }
      .prefix(900))
}

// MARK: - 소실점 (RANSAC)

/// 찾은 소실점 하나와 그 점으로 모인 선.
struct VanishingFit {
  /// 동차 좌표(높이 단위, 그림 가운데 0). w가 0에 가까우면 무한히 먼 점(나란한 선).
  var v: (x: Double, y: Double, w: Double)
  var inliers: [Int]
  var support: Double
  var role: VanishingPoint.Role
  var spread: Double
  let aspect: Double
  /// 모인 선분들 방향의 가운데값(도, 시계 방향 +, −90~90). 먼 가로 묶음이 정면 수평선인지 볼 때 쓴다.
  var lineAngle = 0.0

  /// 아주 먼 점은 이 거리(높이 배수)에 둔다 — 비율 좌표로 저장해야 해서.
  static let farLimit = 1000.0

  var centered: CGPoint {
    let (x, y, w) = v
    let norm = hypot(x, y)
    guard norm > 1e-12 else { return .zero }
    if abs(w) * Self.farLimit <= norm {
      // 반대쪽 끝도 같은 점이라 방향의 부호는 아무래도 좋다 — 늘 같은 쪽(위·오른쪽)으로 맞춰 둔다.
      let s = (y < 0 || (y == 0 && x > 0)) ? 1.0 : -1.0
      return CGPoint(x: s * x / norm * Self.farLimit, y: s * y / norm * Self.farLimit)
    }
    return CGPoint(x: x / w, y: y / w)
  }

  /// 「소실점 N개」로 세는 거리 안인지.
  var isCounted: Bool { hypot(centered.x, centered.y) <= countedVanishingDistance }

  var point: VanishingPoint {
    let c = centered
    return VanishingPoint(
      position: CGPoint(x: c.x / aspect + 0.5, y: c.y + 0.5), role: role, spread: spread)
  }
}

/// 한 선분이 소실점으로 향한다고 보는 각도 차(도)의 범위. 선분 끝은 1 px쯤 흔들리므로 짧은 선일수록 방향을 덜 믿는다 —
/// 허용각은 끝 두 점이 2 px 어긋날 때의 각도(atan(2 px ÷ 길이))를 이 범위로 자른 것이다.
let inlierAngleRange = 1.5...5.0
/// 시험·옛 계산과 맞추려고 남겨 둔 대표 허용각(선분 길이를 모를 때).
let inlierAngle = 2.5
/// 1점 투시에서 깊이 소실점을 찾는 반지름(그림 가운데에서, 그림 높이 배수).
let frontalRadius = 0.4
/// 2점 투시에서 나머지 가로 소실점을 찾는 지평선 띠의 반폭(그림 높이 배수). 먼 점일수록 위치가 흔들려 거리에 비례해 넓힌다.
let horizonBand = 0.06
/// 정면 그림으로 보는 가로·세로선 묶음의 최소 선분 수.
let frontalGroup = 15
/// 소실점 곁으로 보는 거리(그림 높이 배수).
let nearField = 0.15
/// 「긴 선」(그림 높이 배수). 줄인 그림(긴 변 768)에서 40 px 남짓.
let longLine = 0.07
/// 가설을 만들 때 쓰는 선분 수(긴 것부터). 쌍을 모두 시험하므로 결과가 늘 같다.
let hypothesisSegments = 160

/// 선분들이 모이는 점을 강한 것부터 찾는다(나란한 선 묶음 = 아주 먼 점도 포함, 최대 `maximum`개).
/// 남은 선분의 긴 것끼리 쌍마다 교점을 가설로 세워 그 점으로 향하는 선분 길이의 합이 가장 큰 것을 고르고
/// (RANSAC을 쌍 전체로 돌린 것), 그 선분들로 최소제곱 다듬기를 한 뒤 빼고 다시 찾는다.
///
/// 받아들이는 기준은 「남은 선분 n개 가운데 k개가 우연히 한 점으로 향할 확률 × 시험한 가설 수」(NFA)가 1보다 작을 것이다 —
/// 한 선분이 아무 점을 향할 확률은 2·허용각 ÷ 180°다. 정면 건물의 가로·세로선 묶음이 먼저 빠지면 남은 선분이 적어져,
/// 그 안에서 모이는 원근선(바닥 무늬·처마·건물 옆면)이 기준을 넘는다. 전체 선분 수로 재면 이 원근선이 묻힌다.
func findVanishingPoints(_ segments: [LineSegment], size: CGSize, maximum: Int = 5)
  -> [VanishingFit]
{
  guard size.width > 0, size.height > 0 else { return [] }
  let aspect = size.width / size.height
  // 높이 단위·가운데 0 좌표. 가로·세로 축척이 같아야 각도가 맞는다.
  let lines = segments.compactMap { s -> CenteredSegment? in
    let a = CGPoint(
      x: (s.a.x - size.width / 2) / size.height, y: (s.a.y - size.height / 2) / size.height)
    let b = CGPoint(
      x: (s.b.x - size.width / 2) / size.height, y: (s.b.y - size.height / 2) / size.height)
    return CenteredSegment(a, b, pixel: 1 / size.height)
  }
  guard lines.count >= 2 else { return [] }
  var remaining = Array(lines.indices)
  var fits: [VanishingFit] = []
  var hasVertical = false
  // 맨해튼 가정(건물·방은 서로 직각인 세 방향으로 지어진다)을 단계로 쓴다. 먼저 일반 탐색으로 세로 방향과 가로 소실점 하나를
  // 찾고, 그다음은 그 둘이 정하는 자리에서만 찾는다 — 좁은 곳만 보면 우산살·물결·옷 주름이 만드는 가짜 점이 끼어들 틈이 준다.
  while fits.count < maximum, remaining.count >= 4 {
    // 정면을 보는 그림(강한 가로선 묶음과 세로선 묶음이 모두 아주 먼 점)이면 1점 투시다 — 깊이 소실점 하나만 따로 찾고 끝낸다.
    if isFrontal(fits) {
      if let depth = depthPoint(lines, among: &remaining, aspect: aspect, frontal: fits) {
        fits.append(depth)
      }
      break
    }
    // 세로 방향과 셀 수 있는 가로 소실점이 있으면 2점 투시다 — 나머지 가로 소실점은 그 지평선 위에서만 찾는다.
    if let vertical = fits.first(where: { $0.role == .vertical }),
      let first = fits.first(where: { $0.role == .horizontal && $0.isCounted })
    {
      fits += horizonPoints(
        lines, among: &remaining, aspect: aspect, through: first, vertical: vertical,
        found: fits, maximum: maximum - fits.count)
      break
    }
    // 한 선분이 아무 점을 향할 확률 = 2·허용각 ÷ 180°. 남은 선분의 허용각 평균으로 잰다.
    let p = remaining.reduce(0) { $0 + 2 * lines[$1].tolerance / .pi } / Double(remaining.count)
    let seeds = min(remaining.count, hypothesisSegments)
    let tests = max(1, Double(seeds * (seeds - 1) / 2))
    // 긴 선(그림 높이의 15% 넘게)이 넷 넘게 그림 여러 칸에서 모인 점도 받는다 — 길·건물 모서리처럼 긴 선은 드물어서, 짧은 붓 자국이
    // 많은 그림에서도 우연히 그렇게 모이기 어렵다. 수만 세는 NFA는 이런 점을 짧은 잡음 속에 묻는다.
    guard var fit = bestHypothesis(lines, among: remaining, aspect: aspect),
      fit.inliers.count >= 4,
      log10(tests) + logBinomialTail(n: remaining.count, k: fit.inliers.count, p: p) < 0
        || (fit.inliers.filter { lines[$0].length >= 0.15 }.count >= 4
          && cellCount(fit, lines, aspect: aspect) >= 4)
    else { break }
    fit = take(fit, lines, from: &remaining)
    // 짧은 조각(붓 자국·자갈)만 모인 점은 버린다 — 진짜 원근선(건물 모서리·길·처마)은 길다.
    guard fit.inliers.filter({ lines[$0].length >= longLine }).count >= 2 else { continue }
    // 같은 점을 두 번 찾은 것(남은 선분이 앞의 점 둘레에 모인 것)은 버린다.
    let found = fit.centered
    if fits.contains(where: { isSamePoint($0.centered, found) }) { continue }
    fit.role = role(of: fit, lines)
    if fit.role == .vertical {
      // 세로 방향은 하나뿐이다. 둘째로 찾은 세로 묶음은 잡음으로 보고 버린다.
      if hasVertical { continue }
      hasVertical = true
    }
    fit.spread = spread(of: fit, lines)
    fits.append(fit)
  }
  // 세로선 묶음이 약한 그림(풍경·바다)은 직각으로 지은 것이 거의 없다. 물결·산 결·나뭇결이 우연히 모인 점을 소실점이라 하지
  // 않도록, 그런 그림에서는 아주 강하게 모인 점(선분 25개 넘게, 그림 8칸 넘게)만 센다. 선분이 적은 그림(합성 선)에서는
  // 기준을 전체 선분 수에 맞춰 줄인다.
  let total = Double(lines.count)
  let built = fits.contains {
    $0.role == .vertical && Double($0.inliers.count) >= min(Double(frontalGroup), total * 0.15)
  }
  if !built {
    // 길처럼 긴 선(그림 높이의 15% 넘게)이 여섯 넘게 모인 점은 풍경에서도 진짜 소실점이다.
    fits.removeAll { fit in
      let weak =
        Double(fit.inliers.count) < min(25, total * 0.3)
        || cellCount(fit, lines, aspect: aspect) < min(8, fit.inliers.count / 2)
      let long = fit.inliers.filter { lines[$0].length >= 0.15 }.count
      return fit.isCounted && weak && long < 6
    }
  }
  for i in fits.indices { fits[i].lineAngle = lineDirection(fits[i].inliers.map { lines[$0] }) }
  return fits
}

/// 선분들 방향의 가운데값(도, 시계 방향 +, −90~90). 평균이 아니라 가운데값이라, 거의 다 수평인 서랍 선 사이에 비스듬한 선
/// 몇이 섞여도 끌려가지 않는다. 방향은 180°마다 같으므로 먼저 평균 방향 둘레(±90°)로 펴 놓고 고른다.
private func lineDirection(_ segments: [CenteredSegment]) -> Double {
  var (c, s) = (0.0, 0.0)
  for segment in segments {
    let a = 2 * atan2(segment.d.y, segment.d.x)
    c += cos(a)
    s += sin(a)
  }
  guard c != 0 || s != 0, !segments.isEmpty else { return 0 }
  let center = atan2(s, c) / 2
  let angles = segments.map { segment -> Double in
    var a = atan2(segment.d.y, segment.d.x) - center
    while a > .pi / 2 { a -= .pi }
    while a < -.pi / 2 { a += .pi }
    return a
  }.sorted()
  let mid = angles.count / 2
  let median = angles.count % 2 == 1 ? angles[mid] : (angles[mid - 1] + angles[mid]) / 2
  var degrees = (center + median) * 180 / .pi
  if degrees > 90 { degrees -= 180 }
  if degrees < -90 { degrees += 180 }
  return degrees
}

/// 모인 선분이 놓인 그림 칸 수(칸 크기 `evidenceCell`).
func cellCount(_ fit: VanishingFit, _ lines: [CenteredSegment], aspect: Double) -> Int {
  Set(
    fit.inliers.map { k -> Int in
      let m = lines[k].midpoint
      return Int(((m.x + aspect) / evidenceCell).rounded(.down)) * 1000
        + Int(((m.y + 1) / evidenceCell).rounded(.down))
    }
  ).count
}

/// 2점(또는 그 이상) 투시의 나머지 가로 소실점. 가로 방향의 소실점은 모두 지평선 위에 있고, 지평선은 처음 찾은 가로 소실점을
/// 지나며 세로 방향과 직각이다. 그 띠(그림 높이 `horizonBand` 안) 위의 가설만 보고, 선분 8개 넘게 그림 5칸 넘게에서 모이면 쓴다
/// (선분이 적으면 그만큼 줄인다).
private func horizonPoints(
  _ lines: [CenteredSegment], among remaining: inout [Int], aspect: Double,
  through first: VanishingFit, vertical: VanishingFit, found: [VanishingFit], maximum: Int
) -> [VanishingFit] {
  let anchor = first.centered
  let r = verticalTilt(vertical.centered) * .pi / 180
  // 지평선에서 잰 거리의 방향(법선).
  let normal = CGPoint(x: -sin(r), y: cos(r))
  var result: [VanishingFit] = []
  // 띠 안의 점수 높은 후보부터 시험한다 — 가장 높은 것이 기준을 못 넘어도 그다음 후보(멀리서 덜 모인 진짜 점)는 넘을 수 있다.
  while result.count < maximum, remaining.count >= 4 {
    let known = found + result
    let candidates = rankedHypotheses(
      lines, among: remaining, aspect: aspect,
      where: { v in
        if abs(v.w) < 1e-12 {
          // 아주 먼 점은 방향이 지평선과 나란해야 한다.
          let n = hypot(v.x, v.y)
          return n > 0 && abs(v.x * normal.x + v.y * normal.y) / n < sin(3 * .pi / 180)
        }
        let p = CGPoint(x: v.x / v.w, y: v.y / v.w)
        let offset = (p.x - anchor.x) * normal.x + (p.y - anchor.y) * normal.y
        let distance = hypot(p.x - anchor.x, p.y - anchor.y)
        return abs(offset) <= horizonBand * max(1, distance / 3)
          && !known.contains { isSamePoint($0.centered, p) }
      }, limit: 20)
    // 띠가 자리를 이미 좁게 묶으므로 긴 선은 하나면 된다 — 건물 옆면의 창틀처럼 짧은 선이 고루 모이는 점을 놓치지 않게.
    // 선분이 적은 그림(합성 선)에서는 근거 수 기준을 전체 선분 수에 맞춰 줄인다.
    let needed = min(8, max(4, lines.count / 20))
    let passing = candidates.first { fit in
      fit.inliers.count >= needed && fit.inliers.contains(where: { lines[$0].length >= longLine })
        && cellCount(fit, lines, aspect: aspect) >= min(5, (needed + 1) / 2)
    }
    guard var fit = passing else { break }
    fit = take(fit, lines, from: &remaining)
    if known.contains(where: { isSamePoint($0.centered, fit.centered) }) { continue }
    fit.role = .horizontal
    fit.spread = spread(of: fit, lines)
    result.append(fit)
  }
  return result
}

/// 다듬고, 그 점의 선분을 남은 것에서 뺀다. 그 점 쪽으로 거의 향하는 선(허용각의 2.5배 안)도 함께 걷는다 — 손으로 그은 기둥이
/// 조금씩 기울어 세로 묶음에 다 들지 않고 남으면, 저희끼리 먼 위쪽 한 점으로 모이는 것처럼 보여 다음 점을 가린다.
private func take(_ fit: VanishingFit, _ lines: [CenteredSegment], from remaining: inout [Int])
  -> VanishingFit
{
  let refined = refine(fit, lines, among: remaining)
  remaining.removeAll { refined.inliers.contains($0) }
  let v = refined.v
  remaining.removeAll { lines[$0].points(to: v, widened: 2.5) }
  return refined
}

/// 정면 그림인지: 가로선 묶음과 세로선 묶음이 모두 셀 수 없이 먼 점이고, 둘 다 선분 `frontalGroup`개 넘게 모였다.
private func isFrontal(_ fits: [VanishingFit]) -> Bool {
  func strong(_ role: VanishingPoint.Role) -> Bool {
    fits.contains { $0.role == role && !$0.isCounted && $0.inliers.count >= frontalGroup }
  }
  return strong(.horizontal) && strong(.vertical)
}

/// 1점 투시의 깊이 소실점. 맨해튼 가정(세 방향이 서로 직각)에서 깊이 방향은 먼 가로·세로 두 방향 모두와 직각이라 광축 —
/// 그림 가운데 — 근처에 놓인다. 그래서 가운데에서 그림 높이 `frontalRadius` 안만 본다. 손으로 그어 조금씩 기운 기둥들이
/// 위쪽 먼 곳에 만드는 가짜 점은 여기서 걸러진다.
///
/// 받아들이는 기준은 기하로 둔다: 선분 6개 넘게, 그림의 서로 다른 칸 5곳 넘게에서, 120° 넘게 둘러싼 방향에서 모여야 한다
/// (바닥·벽·천장에서 사방으로). 정면 그림이라는 것이 이미 깊이 방향이 있다는 강한 근거라, 수가 적어도 이렇게 고루 모이면 쓴다.
///
/// 가운데에 모이는 선이 모자라면 바닥 타일을 45°로 깐 그림(거리점 작도)으로 본다: 그 대각선들은 지평선 위 좌우 두 거리점으로
/// 모이고, 깊이 소실점은 두 거리점의 가운데다. 좌우 한 점씩이 비슷한 높이(그림 높이 0.15 안)에 있을 때만 쓴다.
/// 한쪽 거리점만 있으면 그 점이 아주 강할 때 그것을 알린다(아래).
private func depthPoint(
  _ lines: [CenteredSegment], among remaining: inout [Int], aspect: Double,
  frontal fits: [VanishingFit]
) -> VanishingFit? {
  // 정면 가로·세로선과 20° 안으로 닮은 선은 어느 쪽인지 모호하다(옷자락·다리처럼 거의 수직인 선이 바로 위 한 점으로 모이는 것처럼
  // 보인다). 깊이 소실점은 그보다 비스듬한 선으로만 찾는다 — 진짜 원근선은 바닥·벽·천장에서 대각선으로 온다.
  let axes = fits.filter { !$0.isCounted }.map { fit -> Double in
    let c = fit.centered
    return atan2(c.y, c.x)
  }
  let oblique = remaining.filter { k in
    let a = atan2(lines[k].d.y, lines[k].d.x)
    return axes.allSatisfy { axis in
      var d = abs(a - axis).truncatingRemainder(dividingBy: .pi)
      if d > .pi / 2 { d = .pi - d }
      return d >= 20 * .pi / 180
    }
  }
  if var fit = bestHypothesis(lines, among: oblique, aspect: aspect, within: frontalRadius),
    fit.inliers.count >= 6
  {
    fit = refine(fit, lines, among: oblique)
    let cells = Set(
      fit.inliers.map { k -> Int in
        let m = lines[k].midpoint
        return Int(((m.x + aspect) / evidenceCell).rounded(.down)) * 1000
          + Int(((m.y + 1) / evidenceCell).rounded(.down))
      })
    let around = spread(of: fit, lines)
    if cells.count >= 5, around >= 120 {
      remaining.removeAll { fit.inliers.contains($0) }
      fit.role = .horizontal
      fit.spread = around
      return fit
    }
  }
  // 거리점: 가운데 밖에서 가로 소실점을 둘까지 찾는다. 타일 대각선은 가로에 가까울 수 있어 남은 선분 전부에서 찾는다.
  var pool = remaining
  var sides: [VanishingFit] = []
  for _ in 0..<3 where pool.count >= 4 {
    guard let fit = bestHypothesis(lines, among: pool, aspect: aspect), fit.inliers.count >= 6
    else { break }
    let refined = refine(fit, lines, among: pool)
    pool.removeAll { refined.inliers.contains($0) }
    let c = refined.centered
    guard refined.isCounted, abs(c.y) <= horizonVanishingHeight else { continue }
    sides.append(refined)
  }
  guard let left = sides.first(where: { $0.centered.x < 0 }),
    let right = sides.first(where: { $0.centered.x > 0 }),
    abs(left.centered.y - right.centered.y) <= 0.15
  else {
    // 거리점이 한쪽에만 있으면(다른 쪽 대각선이 거의 나란하면) 깊이 소실점의 가로 자리는 알 수 없다. 그래도 그 점은 그림 속 바닥
    // 대각선이 실제로 모이는 곳이고 지평선을 정해 주므로, 아주 강하게 모였으면(선분 20개·그림 10칸 넘게) 그 점 하나를 알린다.
    guard var strong = sides.first, strong.inliers.count >= 20,
      cellCount(strong, lines, aspect: aspect) >= 10
    else { return nil }
    remaining.removeAll { strong.inliers.contains($0) }
    strong.role = .horizontal
    strong.spread = spread(of: strong, lines)
    return strong
  }
  let (l, r) = (left.centered, right.centered)
  let mid = CGPoint(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2)
  guard hypot(mid.x, mid.y) <= frontalRadius * 1.5 else { return nil }
  remaining.removeAll { left.inliers.contains($0) || right.inliers.contains($0) }
  let norm = (mid.x * mid.x + mid.y * mid.y + 1).squareRoot()
  return VanishingFit(
    v: (mid.x / norm, mid.y / norm, 1 / norm), inliers: left.inliers + right.inliers,
    support: left.support + right.support, role: .horizontal, spread: 180, aspect: aspect)
}

/// 그림 가운데에서 잰 거리의 8% 안이면 같은 점으로 본다 — 먼 점일수록 위치가 흔들려도 방향은 같다.
private func isSamePoint(_ a: CGPoint, _ b: CGPoint) -> Bool {
  hypot(a.x - b.x, a.y - b.y) < 0.08 * max(1, hypot(a.x, a.y), hypot(b.x, b.y))
}

struct CenteredSegment {
  let a: CGPoint
  let b: CGPoint
  let length: Double
  /// 단위 방향.
  let d: CGPoint
  /// 정규화한 직선(a·x + b·y + c = 0, a² + b² = 1).
  let line: (Double, Double, Double)
  /// 소실점으로 향한다고 보는 허용각(라디안)과 그 cos.
  let tolerance: Double
  let cosine: Double

  /// `pixel`은 그림 1 px의 길이(높이 배수).
  init?(_ a: CGPoint, _ b: CGPoint, pixel: Double = 1.0 / 768) {
    let length = hypot(b.x - a.x, b.y - a.y)
    guard length > 1e-9 else { return nil }
    self.a = a
    self.b = b
    self.length = length
    let degrees = atan(2 * pixel / length) * 180 / .pi
    tolerance =
      min(max(degrees, inlierAngleRange.lowerBound), inlierAngleRange.upperBound) * .pi / 180
    cosine = cos(tolerance)
    d = CGPoint(x: (b.x - a.x) / length, y: (b.y - a.y) / length)
    let n = (-d.y, d.x)
    line = (n.0, n.1, -(n.0 * a.x + n.1 * a.y))
  }

  var midpoint: CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }

  /// 이 선분이 점 v로 향하는지. v가 선분 위(두 끝 사이)에 있으면 그 점을 지나갈 뿐 모이는 것이 아니라 뺀다.
  /// `widened`배 넓힌 허용각(8°까지)으로 볼 수 있다.
  func points(to v: (x: Double, y: Double, w: Double), widened: Double = 1) -> Bool {
    let direction: CGPoint
    if abs(v.w) < 1e-12 {
      direction = CGPoint(x: v.x, y: v.y)
    } else {
      let p = CGPoint(x: v.x / v.w, y: v.y / v.w)
      let t = (p.x - a.x) * d.x + (p.y - a.y) * d.y
      let off = abs((p.x - a.x) * d.y - (p.y - a.y) * d.x)
      if t > 0, t < length, off < length * 0.05 { return false }
      direction = CGPoint(x: p.x - midpoint.x, y: p.y - midpoint.y)
      // 곡선(아치 장식·물결)의 접선 조각은 그 곡선 위 점 둘레로 모여 가짜 소실점을 만든다. 점 바로 곁(그림 높이의 15% 안,
      // 제 길이의 3배 안)의 짧은 선은 근거로 세지 않는다 — 진짜 원근선은 멀리서도 그 점을 향한다.
      let distance = hypot(direction.x, direction.y)
      if distance < nearField, distance < length * 3 { return false }
    }
    let norm = hypot(direction.x, direction.y)
    guard norm > 1e-12 else { return false }
    let threshold = widened == 1 ? cosine : cos(min(tolerance * widened, 8 * .pi / 180))
    return abs(direction.x * d.x + direction.y * d.y) / norm >= threshold
  }
}

private func cross3(_ p: (Double, Double, Double), _ q: (Double, Double, Double)) -> (
  x: Double, y: Double, w: Double
) {
  (p.1 * q.2 - p.2 * q.1, p.2 * q.0 - p.0 * q.2, p.0 * q.1 - p.1 * q.0)
}

/// 가설 고르기의 칸 크기(그림 높이 배수).
let evidenceCell = 0.1

/// 가설마다 「그 점으로 향하는 선분이 그림 곳곳에서 오는 정도」로 점수를 매겨 가장 큰 것을 고른다: 그림을 칸으로 나눠
/// 칸마다 그 점으로 향하는 가장 긴 선분 하나만 센다. 한 곳에 몰린 조각(아치 장식 띠, 커튼 자락, 물결)은 서로 닮은 방향이라
/// 먼 점 하나로 모이는 것처럼 보이지만 칸 몇 개만 채운다. 진짜 원근선은 바닥·벽·천장 여기저기서 온다.
private func bestHypothesis(
  _ lines: [CenteredSegment], among pool: [Int], aspect: Double, within radius: Double? = nil,
  where allowed: ((_ v: (x: Double, y: Double, w: Double)) -> Bool)? = nil
) -> VanishingFit? {
  rankedHypotheses(
    lines, among: pool, aspect: aspect, within: radius, where: allowed, limit: 1
  ).first
}

/// 점수가 높은 가설부터 서로 다른 점(`isSamePoint`가 아닌 것) `limit`개.
func rankedHypotheses(
  _ lines: [CenteredSegment], among pool: [Int], aspect: Double, within radius: Double? = nil,
  where allowed: ((_ v: (x: Double, y: Double, w: Double)) -> Bool)? = nil, limit: Int
) -> [VanishingFit] {
  var ranked: [(score: Double, fit: VanishingFit)] = []
  let seeds = pool.sorted { lines[$0].length > lines[$1].length }.prefix(hypothesisSegments)
  let seedList = Array(seeds)
  // 칸 번호: 가운데 0 좌표를 왼쪽 위 0으로 옮겨 나눈다.
  let columns = Int((aspect / evidenceCell).rounded(.up)) + 1
  let rows = Int((1 / evidenceCell).rounded(.up)) + 1
  func cell(_ p: CGPoint) -> Int {
    let c = min(max(Int(((p.x + aspect / 2) / evidenceCell).rounded(.down)), 0), columns - 1)
    let r = min(max(Int(((p.y + 0.5) / evidenceCell).rounded(.down)), 0), rows - 1)
    return r * columns + c
  }
  let cells = lines.map { cell($0.midpoint) }
  var longest = [Double](repeating: 0, count: columns * rows)
  var touched: [Int] = []
  for i in seedList.indices {
    for j in seedList.indices where j > i {
      let (s, t) = (lines[seedList[i]], lines[seedList[j]])
      // 거의 한 직선 위에 놓인 두 선분은 교점이 어디든 될 수 있어 가설로 쓰지 않는다.
      let parallel = abs(s.d.x * t.d.y - s.d.y * t.d.x) < sin(1.5 * .pi / 180)
      let offset = abs(s.line.0 * t.midpoint.x + s.line.1 * t.midpoint.y + s.line.2)
      if parallel, offset < 0.01 { continue }
      var v = cross3(s.line, t.line)
      let norm = (v.x * v.x + v.y * v.y + v.w * v.w).squareRoot()
      guard norm > 1e-15 else { continue }
      v = (v.x / norm, v.y / norm, v.w / norm)
      if let radius {
        guard abs(v.w) > 1e-12, hypot(v.x / v.w, v.y / v.w) <= radius else { continue }
      }
      if let allowed, !allowed(v) { continue }
      guard s.points(to: v), t.points(to: v) else { continue }
      var inliers: [Int] = []
      var support = 0.0
      for k in pool where lines[k].points(to: v) {
        inliers.append(k)
        support += lines[k].length
        let c = cells[k]
        if longest[c] == 0 { touched.append(c) }
        longest[c] = max(longest[c], lines[k].length)
      }
      var score = 0.0
      for c in touched {
        score += longest[c]
        longest[c] = 0
      }
      touched.removeAll(keepingCapacity: true)
      guard score > (ranked.count < limit ? 0 : ranked[ranked.count - 1].score) else { continue }
      let fit = VanishingFit(
        v: v, inliers: inliers, support: support, role: .horizontal, spread: 0, aspect: aspect)
      if let same = ranked.firstIndex(where: { isSamePoint($0.fit.centered, fit.centered) }) {
        guard score > ranked[same].score else { continue }
        ranked.remove(at: same)
      }
      let at = ranked.firstIndex { $0.score < score } ?? ranked.count
      ranked.insert((score, fit), at: at)
      if ranked.count > limit { ranked.removeLast() }
    }
  }
  return ranked.map(\.fit)
}

/// 모인 선분 모두에 가장 가까운 점(선분 길이로 무게를 둔 최소제곱, 동차 좌표라 먼 점도 된다). 다듬은 점으로 다시 모으고,
/// 모인 선이 줄면 다듬기 전 것을 쓴다.
private func refine(_ fit: VanishingFit, _ lines: [CenteredSegment], among pool: [Int])
  -> VanishingFit
{
  var m = [[Double]](repeating: [0, 0, 0], count: 3)
  for k in fit.inliers {
    let l = lines[k].line
    let w = lines[k].length
    let v = [l.0, l.1, l.2]
    for r in 0..<3 { for c in 0..<3 { m[r][c] += w * v[r] * v[c] } }
  }
  let e = smallestEigenvector(m)
  var v = (x: e[0], y: e[1], w: e[2])
  // 부호를 첫 가설과 맞춘다 — 같은 점이지만 먼 점을 비율 좌표로 옮길 때 방향이 뒤집히지 않게.
  if v.x * fit.v.x + v.y * fit.v.y + v.w * fit.v.w < 0 { v = (-v.x, -v.y, -v.w) }
  var inliers: [Int] = []
  var support = 0.0
  for k in pool where lines[k].points(to: v) {
    inliers.append(k)
    support += lines[k].length
  }
  guard inliers.count >= fit.inliers.count else { return fit }
  var refined = fit
  refined.v = v
  refined.inliers = inliers
  refined.support = support
  return refined
}

/// 모인 선분의 평균 방향이 세로에서 25° 안이면 세로 소실점이다(기둥·벽 모서리).
private func role(of fit: VanishingFit, _ lines: [CenteredSegment]) -> VanishingPoint.Role {
  // 방향에는 앞뒤가 없어서 각도를 두 배로 해 평균한다.
  var (c, s) = (0.0, 0.0)
  for k in fit.inliers {
    let angle = atan2(lines[k].d.y, lines[k].d.x)
    c += lines[k].length * cos(2 * angle)
    s += lines[k].length * sin(2 * angle)
  }
  let mean = atan2(s, c) / 2
  let fromVertical = abs(abs(mean) - .pi / 2) * 180 / .pi
  return fromVertical < 25 ? .vertical : .horizontal
}

/// 소실점에서 보아 모인 선분들이 벌어진 각도(도). 먼 점은 0.
private func spread(of fit: VanishingFit, _ lines: [CenteredSegment]) -> Double {
  let c = fit.centered
  guard hypot(c.x, c.y) <= countedVanishingDistance else { return 0 }
  let angles = fit.inliers.map { k -> Double in
    let m = lines[k].midpoint
    return atan2(m.y - c.y, m.x - c.x) * 180 / .pi
  }.sorted()
  guard angles.count >= 2 else { return 0 }
  var largestGap = angles[0] + 360 - angles[angles.count - 1]
  for i in 1..<angles.count { largestGap = max(largestGap, angles[i] - angles[i - 1]) }
  return 360 - largestGap
}

/// 3×3 대칭 행렬의 가장 작은 고윳값에 딸린 단위 고유벡터(야코비 회전).
func smallestEigenvector(_ matrix: [[Double]]) -> [Double] {
  var a = matrix
  var v: [[Double]] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
  for _ in 0..<60 {
    var (p, q) = (0, 1)
    var largest = abs(a[0][1])
    if abs(a[0][2]) > largest { (p, q, largest) = (0, 2, abs(a[0][2])) }
    if abs(a[1][2]) > largest { (p, q, largest) = (1, 2, abs(a[1][2])) }
    let scale = abs(a[0][0]) + abs(a[1][1]) + abs(a[2][2])
    if largest <= 1e-15 * max(scale, 1e-300) { break }
    let theta = (a[q][q] - a[p][p]) / (2 * a[p][q])
    let t = (theta >= 0 ? 1.0 : -1.0) / (abs(theta) + (theta * theta + 1).squareRoot())
    let c = 1 / (t * t + 1).squareRoot()
    let s = t * c
    for k in 0..<3 {
      let (kp, kq) = (a[k][p], a[k][q])
      a[k][p] = c * kp - s * kq
      a[k][q] = s * kp + c * kq
    }
    for k in 0..<3 {
      let (pk, qk) = (a[p][k], a[q][k])
      a[p][k] = c * pk - s * qk
      a[q][k] = s * pk + c * qk
    }
    for k in 0..<3 {
      let (kp, kq) = (v[k][p], v[k][q])
      v[k][p] = c * kp - s * kq
      v[k][q] = s * kp + c * kq
    }
  }
  let i = (0..<3).min { a[$0][$0] < a[$1][$1] } ?? 0
  return [v[0][i], v[1][i], v[2][i]]
}

// MARK: - 지평선

/// 이보다 먼(그림 높이 배수) 가로 소실점은 지평선 높이를 정하는 데 쓰지 않는다 — 나란한 선이라 높이를 말해 주지 않는다.
let horizonVanishingDistance = 30.0
/// 카메라 높이각이 우리 범위 끝(60°)이어도 표준 렌즈의 지평선은 가운데에서 그림 높이 3배 안에 놓인다. 그보다 위아래로 먼
/// 「가로」 소실점은 잘못 찾은 것으로 보고 지평선을 정하는 데 쓰지 않는다.
let horizonVanishingHeight = 3.0

/// 정면 수평선으로 보는 먼 가로 묶음이 세로선과 직각에서 벗어나도 되는 각(도). 화면과 나란한 서랍·창틀·벽 띠는 세로선과
/// 직각으로 그린다(세로선이 없으면 수평과 견준다).
let frontalSquareAngle = 2.0

/// 지평선 짐작. 가로 방향의 소실점은 모두 지평선 위에 있다.
///
/// 1. 가로 소실점이 둘 이상이면 가장 강한 둘을 지나는 직선이 지평선이다(높이·기울기 모두).
///    그 직선이 25°보다 가파르거나 Vision 지평선 기울기와 10° 넘게 어긋나면 잘못 찾은 점이 섞였다고 보고 2로 간다.
///    둘 중 하나가 정면 수평선 묶음(셀 수 없이 먼 점, 선분 `frontalGroup`개 넘게, 세로선과 직각)이고 다른 하나가 셀 수 있는
///    점(1점 투시의 깊이 소실점)이면, 지평선은 그 점을 지나고 정면 수평선과 나란하다. 손으로 그은 서랍·창틀 선은 그림 밖
///    아주 먼 한 점으로 조금 모이는데, 그 점을 둘째 가로 소실점으로 이으면 1점 투시 실내의 지평선이 기운다.
/// 2. 하나면 지평선이 그 점을 지난다. 기울기는 Vision 지평선 검출 값(30° 안일 때), 없으면 세로선이 기운 만큼(20° 안일 때),
///    그것도 없으면 0 — 더 크게 기운 값은 그림체나 잡음에서 나온 것일 때가 많다.
/// 3. 없으면 기울기는 2와 같게 정하고, 높이는 세로선이 모이는 점에서 구한다 — 카메라가 높이각 p만큼 들리면 세로 소실점은
///    광축에서 f/tan p, 지평선은 반대쪽으로 f·tan p에 놓이므로 지평선 거리 = −f² ÷ 세로 소실점 거리.
///    세로선도 없으면 찾지 못한 것이다(nil) — 가운데 같은 기본값으로 조용히 채우지 않는다. 화면이 「찾지 못함」을 알리고 손으로 찍게 한다.
func estimateHorizon(
  _ fits: [VanishingFit], visionTilt: Double?, lens: Lens, aspect: Double
) -> HorizonLine? {
  let horizontals = fits.filter {
    $0.role == .horizontal && hypot($0.centered.x, $0.centered.y) <= horizonVanishingDistance
      && abs($0.centered.y) <= horizonVanishingHeight
  }
  let vertical = fits.first { $0.role == .vertical }
  let vision = visionTilt.flatMap { abs($0) <= 30 ? $0 : nil }
  let level = vertical.map { verticalTilt($0.centered) } ?? 0
  func isFrontal(_ fit: VanishingFit) -> Bool {
    !fit.isCounted && fit.inliers.count >= frontalGroup
      && abs(fit.lineAngle - level) <= frontalSquareAngle
  }
  if horizontals.count >= 2 {
    let pair = [horizontals[0], horizontals[1]]
    if let frontal = pair.first(where: isFrontal),
      let depth = pair.first(where: { $0.isCounted })?.centered
    {
      let tilt = frontal.lineAngle
      return HorizonLine(height: depth.y - depth.x * tan(tilt * .pi / 180) + 0.5, tilt: tilt)
    }
    let (p, q) = (horizontals[0].centered, horizontals[1].centered)
    let (left, right) = p.x <= q.x ? (p, q) : (q, p)
    let tilt = atan2(right.y - left.y, right.x - left.x) * 180 / .pi
    let agrees = vision.map { abs($0 - tilt) <= 10 } ?? true
    if abs(tilt) <= 25, agrees {
      let heightAtCenter = left.y + (0 - left.x) * tan(tilt * .pi / 180)
      return HorizonLine(height: heightAtCenter + 0.5, tilt: tilt)
    }
  }
  let upright = vertical.map { verticalTilt($0.centered) }.flatMap { abs($0) <= 20 ? $0 : nil }
  let tilt = vision ?? upright ?? 0
  // 하나뿐인 가로 소실점이 아주 멀면 기울기를 조금만 틀려도 그 거리만큼 높이가 크게 틀린다 — 셀 수 있는 거리 안의 점만 쓴다.
  if let h = horizontals.first(where: { $0.isCounted })?.centered {
    return HorizonLine(height: h.y - h.x * tan(tilt * .pi / 180) + 0.5, tilt: tilt)
  }
  if let v = vertical?.centered, hypot(v.x, v.y) <= countedVanishingDistance {
    let f = 0.5 / tan(lens.verticalFieldOfView * .pi / 360)
    let r = tilt * .pi / 180
    // 기울기만큼 돌린 세로축(아래 +)으로 잰 거리.
    let along = -v.x * sin(r) + v.y * cos(r)
    guard abs(along) > 1e-9 else { return nil }
    let distance = -f * f / along
    return HorizonLine(height: distance / cos(r) + 0.5, tilt: tilt)
  }
  return nil
}

/// 세로선이 모이는 방향이 수직에서 기운 각도(도, 시계 방향 +). 화면을 시계 방향으로 r만큼 돌리면 위쪽은 (sin r, −cos r)로 간다.
func verticalTilt(_ v: CGPoint) -> Double {
  let up = v.y <= 0 ? CGPoint(x: v.x, y: v.y) : CGPoint(x: -v.x, y: -v.y)
  var degrees = atan2(up.x, -up.y) * 180 / .pi
  if degrees > 90 { degrees -= 180 }
  if degrees < -90 { degrees += 180 }
  return degrees
}

// MARK: - 구도선 고르기

/// 구도선의 분할선(높이 단위: x 0~aspect, y 0~1, 왼쪽 위 0).
func gridLines(_ grid: CompositionGrid, aspect: Double) -> [(CGPoint, CGPoint)] {
  func vertical(_ t: Double) -> (CGPoint, CGPoint) {
    (CGPoint(x: t * aspect, y: 0), CGPoint(x: t * aspect, y: 1))
  }
  func horizontal(_ t: Double) -> (CGPoint, CGPoint) {
    (CGPoint(x: 0, y: t), CGPoint(x: aspect, y: t))
  }
  let g = 1 / 1.618_033_988_75
  switch grid {
  case .thirds: return [vertical(1 / 3), vertical(2 / 3), horizontal(1 / 3), horizontal(2 / 3)]
  case .golden: return [vertical(1 - g), vertical(g), horizontal(1 - g), horizontal(g)]
  case .center: return [vertical(0.5), horizontal(0.5)]
  case .diagonal:
    return [
      (CGPoint(x: 0, y: 0), CGPoint(x: aspect, y: 1)),
      (CGPoint(x: aspect, y: 0), CGPoint(x: 0, y: 1)),
    ]
  }
}

/// 주인공을 두기 좋은 자리 가운데 `subject`(그림 비율)에서 가장 가까운 것(그림 비율): 3분할·황금비는 분할선 교차점 넷,
/// 가운데는 한가운데, 대각선은 가까운 대각선 위의 가장 가까운 점.
public func subjectTarget(_ subject: CGPoint, grid: CompositionGrid, aspect: Double) -> CGPoint {
  let g = 1 / 1.618_033_988_75
  let stops: [Double]
  switch grid {
  case .thirds: stops = [1 / 3, 2 / 3]
  case .golden: stops = [1 - g, g]
  case .center: return CGPoint(x: 0.5, y: 0.5)
  case .diagonal:
    let p = CGPoint(x: subject.x * aspect, y: subject.y)
    let candidates = gridLines(.diagonal, aspect: aspect).map { project(p, onto: $0) }
    let nearest = candidates.min { distance2($0, p) < distance2($1, p) } ?? p
    return CGPoint(x: nearest.x / aspect, y: nearest.y)
  }
  let points = stops.flatMap { x in stops.map { y in CGPoint(x: x, y: y) } }
  return points.min {
    distance2(scaled($0, aspect), scaled(subject, aspect))
      < distance2(scaled($1, aspect), scaled(subject, aspect))
  } ?? subject
}

private func scaled(_ p: CGPoint, _ aspect: Double) -> CGPoint { CGPoint(x: p.x * aspect, y: p.y) }

private func distance2(_ a: CGPoint, _ b: CGPoint) -> Double {
  (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)
}

/// 선분 위로 내린 수선의 발(선분 밖이면 가까운 끝).
private func project(_ p: CGPoint, onto line: (CGPoint, CGPoint)) -> CGPoint {
  let (a, b) = line
  let (dx, dy) = (b.x - a.x, b.y - a.y)
  let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / max(dx * dx + dy * dy, 1e-12)))
  return CGPoint(x: a.x + dx * t, y: a.y + dy * t)
}

/// 구도선마다 점수(0~1)를 매겨 높은 것부터 돌려준다. 주인공 자리와 강한 선(긴 선분과 지평선)을 반씩 본다.
///
/// - 주인공: 가장 가까운 좋은 자리(`subjectTarget`)까지의 거리 d(그림 높이 배수)로 exp(−(d/0.06)²).
///   3분할 교차점은 대각선 위에도 있으므로 대각선은 이 점수를 절반만 받는다 — 대각선 구도는 선으로 고른다.
/// - 선: 긴 선분(그림 테두리에 붙은 것은 뺀다)과 지평선 각각이 가장 잘 맞는 분할선과 이루는 각도 차 Δ, 거리 d로
///   exp(−(Δ/8°)²)·exp(−(d/0.035)²)를 길이로 무게를 둔 평균.
/// - 같은 점수면 3분할 · 황금비 · 대각선 · 가운데 순으로 고른다.
public func scoreGrids(
  subject: CGPoint?, segments: [LineSegment], horizon: HorizonLine?, size: CGSize
) -> [GridScore] {
  guard size.width > 0, size.height > 0 else {
    return CompositionGrid.allCases.map { GridScore(grid: $0, score: $0 == .thirds ? 1 : 0) }
  }
  let aspect = size.width / size.height
  var strong = segments.compactMap { s -> StrongLine? in
    let a = CGPoint(x: s.a.x / size.height, y: s.a.y / size.height)
    let b = CGPoint(x: s.b.x / size.height, y: s.b.y / size.height)
    let length = Double(hypot(b.x - a.x, b.y - a.y))
    guard length >= 0.08, !hugsBorder(a, b, aspect: aspect) else { return nil }
    return StrongLine(a: a, b: b, weight: length)
  }
  strong.sort { $0.weight > $1.weight }
  strong = Array(strong.prefix(24))
  if let horizon {
    let a = CGPoint(x: 0, y: horizon.height(at: 0, aspect: aspect))
    let b = CGPoint(x: aspect, y: horizon.height(at: 1, aspect: aspect))
    // 지평선은 그림을 가로지르는 가장 강한 선으로 친다.
    if (0...1).contains((a.y + b.y) / 2) { strong.append(StrongLine(a: a, b: b, weight: aspect)) }
  }
  let order: [CompositionGrid] = [.thirds, .golden, .diagonal, .center]
  let scores = order.map { grid in
    GridScore(
      grid: grid, score: gridScore(grid, subject: subject, strong: strong, aspect: aspect))
  }
  // 점수가 높은 것부터. 같으면 위 순서를 지킨다.
  return scores.enumerated().sorted { x, y in
    x.element.score != y.element.score ? x.element.score > y.element.score : x.offset < y.offset
  }
  .map(\.element)
}

private struct StrongLine {
  var a: CGPoint
  var b: CGPoint
  var weight: Double
}

private func gridScore(
  _ grid: CompositionGrid, subject: CGPoint?, strong: [StrongLine], aspect: Double
) -> Double {
  let lines = gridLines(grid, aspect: aspect)
  var subjectScore: Double?
  if let subject {
    let target = subjectTarget(subject, grid: grid, aspect: aspect)
    let d = Double(hypot((target.x - subject.x) * aspect, target.y - subject.y))
    let weight = grid == .diagonal ? 0.5 : 1
    subjectScore = exp(-pow(d / 0.06, 2)) * weight
  }
  var lineScore: Double?
  if !strong.isEmpty {
    var total = 0.0
    var matched = 0.0
    for s in strong {
      total += s.weight
      matched += s.weight * (lines.map { match(s.a, s.b, $0) }.max() ?? 0)
    }
    lineScore = matched / total
  }
  switch (subjectScore, lineScore) {
  case (let s?, let l?): return 0.5 * s + 0.5 * l
  case (let s?, nil): return s
  case (nil, let l?): return l
  case (nil, nil): return grid == .thirds ? 1 : 0
  }
}

private func hugsBorder(_ a: CGPoint, _ b: CGPoint, aspect: Double) -> Bool {
  let m = 0.02
  return (a.x < m && b.x < m) || (a.x > aspect - m && b.x > aspect - m) || (a.y < m && b.y < m)
    || (a.y > 1 - m && b.y > 1 - m)
}

/// 선분 a–b가 분할선 하나와 맞는 정도.
private func match(_ a: CGPoint, _ b: CGPoint, _ line: (CGPoint, CGPoint)) -> Double {
  let (p, q) = line
  let (dx, dy) = (q.x - p.x, q.y - p.y)
  let length = hypot(dx, dy)
  guard length > 1e-12 else { return 0 }
  let (sx, sy) = (b.x - a.x, b.y - a.y)
  let sl = hypot(sx, sy)
  guard sl > 1e-12 else { return 0 }
  let cosine = min(1, abs(dx * sx + dy * sy) / (length * sl))
  let angle = acos(cosine) * 180 / .pi
  func offset(_ r: CGPoint) -> Double { abs((r.x - p.x) * dy - (r.y - p.y) * dx) / length }
  let d = (offset(a) + offset(b)) / 2
  return exp(-pow(angle / 8, 2)) * exp(-pow(d / 0.035, 2))
}

// MARK: - 돌출 영역

/// 주의 기반 돌출 지도(행 순서는 위에서 아래)에서 가장 밝은 곳의 가운데(그림 비율). 가장 밝은 값의 절반 넘는 칸만
/// 무게를 둔 평균이라, 옅게 퍼진 배경이 주인공 자리를 가운데로 끌어당기지 않는다.
public func salientCenter(heatmap: [Float], width: Int, height: Int) -> CGPoint? {
  guard width > 0, height > 0, heatmap.count >= width * height,
    let peak = heatmap.prefix(width * height).max(), peak > 0
  else { return nil }
  let floor = peak * 0.5
  var (sx, sy, sw) = (0.0, 0.0, 0.0)
  for y in 0..<height {
    for x in 0..<width {
      let v = heatmap[y * width + x]
      guard v >= floor else { continue }
      let w = Double(v - floor)
      sx += w * (Double(x) + 0.5)
      sy += w * (Double(y) + 0.5)
      sw += w
    }
  }
  guard sw > 0 else { return nil }
  return CGPoint(x: sx / sw / Double(width), y: sy / sw / Double(height))
}
