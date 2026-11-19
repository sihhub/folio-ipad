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

  public init(
    aspect: Double, grid: CompositionGrid = .thirds, horizon: HorizonLine? = nil,
    vanishingPoints: [VanishingPoint] = [], subject: CGPoint? = nil
  ) {
    self.aspect = aspect
    self.grid = grid
    self.horizon = horizon
    self.vanishingPoints = vanishingPoints
    self.subject = subject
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
  case grid, horizon, perspective, subject

  public var label: String {
    switch self {
    case .grid: "구도선"
    case .horizon: "지평선"
    case .perspective: "소실점"
    case .subject: "주인공 자리"
    }
  }
}

/// 참고 그림 하나를 읽은 결과. 그림 옆에 저장한다.
public struct CompositionReading: Codable, Equatable, Sendable {
  /// 읽는 규칙을 바꾸면 올린다 — 낮은 것은 다시 읽는다.
  public static let currentVersion = 1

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

  /// 한 줄 요약. 예: 「3분할 · 로우 앵글 · 광각 · 소실점 2개 · 기울기 4°」
  public var summary: String {
    let count = countedVanishingPoints.count
    let points = count == 0 ? "소실점 없음" : "소실점 \(count)개"
    let tilt = Int((horizon?.tilt ?? 0).rounded())
    let tiltText = tilt < 0 ? "−\(-tilt)°" : "\(tilt)°"
    return [grid.label, angle.label, lens.label, points, "기울기 \(tiltText)"].joined(separator: " · ")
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
  let lens = estimateLens(points.map { ($0.centered, $0.role, $0.spread) })
  let horizon = estimateHorizon(points, visionTilt: evidence.visionTilt, lens: lens, aspect: aspect)
  // 돌출 영역을 못 찾으면 가운데에 둔다 — 끌어 고칠 손잡이는 늘 있어야 한다.
  let subject = evidence.subject ?? CGPoint(x: 0.5, y: 0.5)
  let scores = scoreGrids(
    subject: subject, segments: evidence.segments, horizon: horizon, size: size)
  let grid = scores.first?.grid ?? .thirds
  let composition = ReadComposition(
    aspect: aspect, grid: grid, horizon: horizon, vanishingPoints: points.map(\.point),
    subject: subject)
  return CompositionReading(
    detected: composition, gridScores: scores, salientBox: evidence.salientBox,
    lineCount: evidence.segments.count)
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

  var point: VanishingPoint {
    let c = centered
    return VanishingPoint(
      position: CGPoint(x: c.x / aspect + 0.5, y: c.y + 0.5), role: role, spread: spread)
  }
}

/// 한 선분이 소실점으로 향한다고 보는 각도 차(도).
let inlierAngle = 2.0
private let inlierCosine = cos(inlierAngle * .pi / 180)
/// 「긴 선」(그림 높이 배수).
let longLine = 0.15
/// 가설을 만들 때 쓰는 선분 수(긴 것부터). 쌍을 모두 시험하므로 결과가 늘 같다.
let hypothesisSegments = 80

/// 선분들이 모이는 점을 강한 것부터 최대 셋 찾는다. 먼저 긴 선분 쌍마다 교점을 가설로 세워 그 점으로 향하는 선분 길이의 합이
/// 가장 큰 것을 고르고(RANSAC을 쌍 전체로 돌린 것), 그 선분들로 최소제곱 다듬기를 한 뒤 빼고 다시 찾는다.
func findVanishingPoints(_ segments: [LineSegment], size: CGSize, maximum: Int = 3)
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
    return CenteredSegment(a, b)
  }
  guard lines.count >= 2 else { return [] }
  let total = lines.reduce(0) { $0 + $1.length }
  var remaining = Array(lines.indices)
  var fits: [VanishingFit] = []
  var hasVertical = false
  // 선분이 많으면 아무 점으로나 우연히 향하는 선분도 많다. 한 선분이 아무 점을 향할 확률은 대략 2·허용각 ÷ 180°라
  // 그 기댓값의 1.5배에 둘(가설을 세운 두 선분)을 더한 것보다 많이 모이고, 선 길이로도 전체의 8% 넘게 모여야 소실점으로 본다 —
  // 자연 풍경의 짧은 윤곽 조각이 만드는 가짜 소실점을 거르려고.
  let chance = Double(lines.count) * 2 * inlierAngle / 180
  let needed = max(4, Int((1.5 * chance + 2).rounded(.up)))
  while fits.count < maximum, remaining.count >= 3 {
    guard var fit = bestHypothesis(lines, among: remaining, aspect: aspect),
      fit.inliers.count >= needed, fit.support >= total * 0.08
    else { break }
    fit = refine(fit, lines, among: remaining)
    remaining.removeAll { fit.inliers.contains($0) }
    // 짧은 조각은 다듬기에서 아무 점으로나 끌려 모이기 쉽다. 진짜 원근선(건물 모서리·길)은 길어서, 긴 선이 둘 넘게 모인 점만 쓴다.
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
  return fits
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

  init?(_ a: CGPoint, _ b: CGPoint) {
    let length = hypot(b.x - a.x, b.y - a.y)
    guard length > 1e-9 else { return nil }
    self.a = a
    self.b = b
    self.length = length
    d = CGPoint(x: (b.x - a.x) / length, y: (b.y - a.y) / length)
    let n = (-d.y, d.x)
    line = (n.0, n.1, -(n.0 * a.x + n.1 * a.y))
  }

  var midpoint: CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }

  /// 이 선분이 점 v로 향하는지. v가 선분 위(두 끝 사이)에 있으면 그 점을 지나갈 뿐 모이는 것이 아니라 뺀다.
  func points(to v: (x: Double, y: Double, w: Double)) -> Bool {
    let direction: CGPoint
    if abs(v.w) < 1e-12 {
      direction = CGPoint(x: v.x, y: v.y)
    } else {
      let p = CGPoint(x: v.x / v.w, y: v.y / v.w)
      let t = (p.x - a.x) * d.x + (p.y - a.y) * d.y
      let off = abs((p.x - a.x) * d.y - (p.y - a.y) * d.x)
      if t > 0, t < length, off < length * 0.05 { return false }
      direction = CGPoint(x: p.x - midpoint.x, y: p.y - midpoint.y)
    }
    let norm = hypot(direction.x, direction.y)
    guard norm > 1e-12 else { return false }
    let cosine = abs(direction.x * d.x + direction.y * d.y) / norm
    return cosine >= inlierCosine
  }
}

private func cross3(_ p: (Double, Double, Double), _ q: (Double, Double, Double)) -> (
  x: Double, y: Double, w: Double
) {
  (p.1 * q.2 - p.2 * q.1, p.2 * q.0 - p.0 * q.2, p.0 * q.1 - p.1 * q.0)
}

private func bestHypothesis(_ lines: [CenteredSegment], among pool: [Int], aspect: Double)
  -> VanishingFit?
{
  let seeds = pool.sorted { lines[$0].length > lines[$1].length }.prefix(hypothesisSegments)
  var best: VanishingFit?
  let seedList = Array(seeds)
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
      guard s.points(to: v), t.points(to: v) else { continue }
      var inliers: [Int] = []
      var support = 0.0
      for k in pool where lines[k].points(to: v) {
        inliers.append(k)
        support += lines[k].length
      }
      if support > (best?.support ?? 0) {
        best = VanishingFit(
          v: v, inliers: inliers, support: support, role: .horizontal, spread: 0, aspect: aspect)
      }
    }
  }
  return best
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

/// 지평선 짐작. 가로 방향의 소실점은 모두 지평선 위에 있다.
///
/// 1. 가로 소실점이 둘 이상이면 가장 강한 둘을 지나는 직선이 지평선이다(높이·기울기 모두).
///    그 직선이 25°보다 가파르거나 Vision 지평선 기울기와 10° 넘게 어긋나면 잘못 찾은 점이 섞였다고 보고 2로 간다.
/// 2. 하나면 지평선이 그 점을 지난다. 기울기는 Vision 지평선 검출 값(30° 안일 때), 없으면 세로선이 기운 만큼(20° 안일 때),
///    그것도 없으면 0 — 더 크게 기운 값은 그림체나 잡음에서 나온 것일 때가 많다.
/// 3. 없으면 기울기는 2와 같게 정하고, 높이는 세로선이 모이는 점에서 구한다 — 카메라가 높이각 p만큼 들리면 세로 소실점은
///    광축에서 f/tan p, 지평선은 반대쪽으로 f·tan p에 놓이므로 지평선 거리 = −f² ÷ 세로 소실점 거리.
///    세로선도 없으면 가운데(눈높이)에 둔다.
func estimateHorizon(
  _ fits: [VanishingFit], visionTilt: Double?, lens: Lens, aspect: Double
) -> HorizonLine {
  let horizontals = fits.filter {
    $0.role == .horizontal && hypot($0.centered.x, $0.centered.y) <= horizonVanishingDistance
      && abs($0.centered.y) <= horizonVanishingHeight
  }
  let vertical = fits.first { $0.role == .vertical }
  let vision = visionTilt.flatMap { abs($0) <= 30 ? $0 : nil }
  if horizontals.count >= 2 {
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
  if let h = horizontals.first?.centered {
    return HorizonLine(height: h.y - h.x * tan(tilt * .pi / 180) + 0.5, tilt: tilt)
  }
  if let v = vertical?.centered, hypot(v.x, v.y) <= countedVanishingDistance {
    let f = 0.5 / tan(lens.verticalFieldOfView * .pi / 360)
    let r = tilt * .pi / 180
    // 기울기만큼 돌린 세로축(아래 +)으로 잰 거리.
    let along = -v.x * sin(r) + v.y * cos(r)
    guard abs(along) > 1e-9 else { return HorizonLine(height: 0.5, tilt: tilt) }
    let distance = -f * f / along
    return HorizonLine(height: distance / cos(r) + 0.5, tilt: tilt)
  }
  return HorizonLine(height: 0.5, tilt: tilt)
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
