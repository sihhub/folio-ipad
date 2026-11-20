import CoreGraphics
import Foundation

// 명세 6단계 「그림 포즈」. 참고 그림 속 사람을 가장 가까운 포즈별로 모은다. 사람 찾기(Vision)와 카드 그림 자르기는 앱이 하고,
// 여기서는 사람 고르기 · 맞추기 · 「그 밖의 자세」 가르기 · 카드 상자 · 갤러리 순서를 계산한다. 형식은 앱 내부용이라 약속에 들지 않는다.

/// 그림 한 장에서 카드로 만드는 사람 수(큰 사람부터).
public let drawnFiguresPerPicture = 4

/// 「그 밖의 자세」로 가르는 차이(`MotionMatch.distance`, 몸 크기를 1로 둔 관절 거리 제곱의 평균).
/// 이보다 크면 맞춘 포즈가 그 사람을 설명하지 못한다고 본다.
///
/// 실제 애니·만화 그림으로 맞췄다(macOS Vision, 앱과 같은 긴 변 1024 · 관절 믿음 0.3 이상 · 사람마다 관절 8개 이상).
/// 찾은 사람마다 맞춘 마네킹을 겹쳐 보고 몸통·팔다리 줄기를 따르는지 눈으로 셌다:
/// - 차이 0.06 아래는 거의 다 따르고, 0.06~0.075는 절반쯤(32명 중 16명), 0.075~0.09는 넷 중 하나쯤(32명 중 7명),
///   0.09 위는 드물다. 무릎 꿇기·바닥에 앉기·자전거 타기·물건 나르기처럼 포즈 40개에 없는 자세와, 여러 사람(만화 칸·
///   군중)을 한 사람으로 이은 Vision 오류가 0.07 위에 몰린다.
/// - 잘못 붙은 카드가 포즈 묶음에 섞이는 쪽이 「그 밖의 자세」로 가는 것보다 해로우므로 반이 따르는 0.07에서 자른다.
/// - 그 결과: 사용자 참고 그림 423장 → 사람 287명 중 202명(70%) 포즈 · 85명 그 밖의 자세. 지브리 장면 1,228장 →
///   455명 중 310명(68%). 만화 쪽 209장 → 89명 중 67명(75%). 관절이 8개뿐인 사람은 절반쯤, 9~15개는 3분의 2 남짓이
///   포즈로 가서 관절 수마다 경계를 따로 둘 만큼 갈리지 않는다.
public let otherPoseDistance = 0.07

/// 관절 범위 상자(그림 비율). 관절이 없으면 nil.
public func jointBox(_ joints: [PoseJoint: CGPoint]) -> CGRect? {
  guard let first = joints.values.first else { return nil }
  var box = CGRect(origin: first, size: .zero)
  for p in joints.values { box = box.union(CGRect(origin: p, size: .zero)) }
  return box
}

/// 그림 속 사람의 크기 — 관절 범위의 넓이(그림 가로세로 비율을 살려 잰다). 큰 사람부터 고를 때 쓴다.
public func figureArea(_ joints: [PoseJoint: CGPoint], aspect: Double) -> Double {
  guard joints.count >= 2, let box = jointBox(joints) else { return 0 }
  return box.width * aspect * box.height
}

/// 카드로 만들 사람들: 관절이 8개(가장 가까운 모션을 견줄 수 있는 수) 이상인 사람을 큰 사람부터 최대 4명.
/// 크기가 같으면 받은 순서를 지킨다.
public func largestFigures(_ people: [[PoseJoint: CGPoint]], aspect: Double)
  -> [[PoseJoint: CGPoint]]
{
  people.enumerated()
    .filter { $0.element.count >= minimumMatchedJoints }
    .map { (offset: $0.offset, joints: $0.element, area: figureArea($0.element, aspect: aspect)) }
    .sorted { $0.area != $1.area ? $0.area > $1.area : $0.offset < $1.offset }
    .prefix(drawnFiguresPerPicture)
    .map(\.joints)
}

// MARK: - 사람 하나

/// 그림 속 사람 하나 — 그림 포즈 카드 하나.
public struct DrawnFigure: Codable, Equatable, Sendable {
  /// 맞출 때 쓴 관절(그림 비율, 위가 0). Vision이 찾은 관절이거나, 손으로 고친 사람이면 고친 관절.
  public var joints: [PoseJoint: CGPoint]
  /// 관절 범위 상자(그림 비율).
  public var box: CGRect
  public var motion: Motion
  public var direction: Double
  public var distance: Double
  /// 「캐릭터 그림 읽기」에서 손으로 고친 사람인지.
  public var isEdited: Bool

  public init(
    joints: [PoseJoint: CGPoint], box: CGRect, motion: Motion, direction: Double,
    distance: Double, isEdited: Bool = false
  ) {
    self.joints = joints
    self.box = box
    self.motion = motion
    self.direction = direction
    self.distance = distance
    self.isEdited = isEdited
  }

  /// 보기 화면과 같은 계산(`PoseReading.motionMatch`)으로 맞춘다. 견줄 관절이 모자라면 nil.
  public init?(reading: PoseReading, pitch: Double, roll: Double, isEdited: Bool) {
    let joints = reading.matchingJoints
    guard let match = reading.motionMatch(pitch: pitch, roll: roll), let box = jointBox(joints)
    else { return nil }
    self.init(
      joints: joints, box: box, motion: match.motion, direction: match.direction,
      distance: match.distance, isEdited: isEdited)
  }

  /// 맞춘 포즈가 이 사람을 설명하지 못하는지.
  public var isOther: Bool { distance > otherPoseDistance }

  public var group: DrawnPoseGroup { isOther ? .other : DrawnPoseGroup(motion.category) }
}

/// 그림 포즈 갤러리의 분류: 포즈 라이브러리의 네 분류와 「그 밖의 자세」.
public enum DrawnPoseGroup: String, CaseIterable, Sendable, Identifiable {
  case basic, fight, daily, emotion, other

  public var id: Self { self }

  public init(_ category: MotionCategory) {
    switch category {
    case .basic: self = .basic
    case .fight: self = .fight
    case .daily: self = .daily
    case .emotion: self = .emotion
    }
  }

  public var label: String {
    switch self {
    case .basic: MotionCategory.basic.label
    case .fight: MotionCategory.fight.label
    case .daily: MotionCategory.daily.label
    case .emotion: MotionCategory.emotion.label
    case .other: "그 밖의 자세"
    }
  }
}

/// 위쪽 「포즈 ▾」 거르기.
public enum DrawnPoseFilter: Hashable, Sendable {
  case all
  case motion(Motion)
  case other

  public func includes(_ figure: DrawnFigure) -> Bool {
    switch self {
    case .all: true
    case .motion(let motion): !figure.isOther && figure.motion == motion
    case .other: figure.isOther
    }
  }
}

/// 갤러리에 놓는 순서로 분류별로 나눈다: 분류는 명세 표 순서(그 밖의 자세는 끝), 분류 안에서는 포즈 순서(표 순서),
/// 같은 포즈 안에서는 가까운 것(차이가 작은 것)부터. 그것까지 같으면 받은 순서를 지킨다. 빈 분류는 뺀다.
public func drawnPoseGallery<Item>(_ items: [Item], figure: (Item) -> DrawnFigure) -> [(
  group: DrawnPoseGroup, items: [Item]
)] {
  let groups = DrawnPoseGroup.allCases
  let motions = Motion.allCases
  let ranked = items.enumerated().map {
    (offset: $0.offset, item: $0.element, figure: figure($0.element))
  }
  .sorted { a, b in
    let (ga, gb) = (groups.firstIndex(of: a.figure.group)!, groups.firstIndex(of: b.figure.group)!)
    if ga != gb { return ga < gb }
    let (ma, mb) = (
      motions.firstIndex(of: a.figure.motion)!, motions.firstIndex(of: b.figure.motion)!
    )
    if ma != mb { return ma < mb }
    if a.figure.distance != b.figure.distance { return a.figure.distance < b.figure.distance }
    return a.offset < b.offset
  }
  return groups.compactMap { group in
    let members = ranked.filter { $0.figure.group == group }.map(\.item)
    return members.isEmpty ? nil : (group, members)
  }
}

// MARK: - 카드 상자

/// 카드 그림 여백: 몸 크기(관절 범위의 긴 변)에 대한 몫. 관절은 코·손목·발목까지라 머리 위·손끝·발끝이 들어오게 둔다.
let cardPadding = 0.2
/// 머리 끝은 코보다 머리 반쯤 위라 위쪽은 몸 높이의 이만큼을 더 둔다.
let cardHeadroom = 0.08
/// 엇갈린 카드 비율(가로 ÷ 세로)의 범위. 누운 사람이나 한 줄로 선 관절에서 카드가 실처럼 가늘거나 납작해지지 않게 넓힌다.
let cardAspectRange = 0.5...1.5

/// 카드 그림으로 잘라 낼 자리(그림 비율): 관절 범위에 여백을 두고, 너무 가늘거나 납작하면 짧은 쪽을 넓힌다.
/// 그림 밖으로 나가면 안으로 밀고, 그래도 그림보다 크면 그림까지만 쓴다.
public func figureCardBox(_ box: CGRect, aspect: Double) -> CGRect {
  let a = aspect > 0 ? aspect : 1
  // 픽셀 비율이 맞는 좌표(가로 × 그림 비율)에서 잰다.
  var r = CGRect(x: box.minX * a, y: box.minY, width: box.width * a, height: box.height)
  let size = max(r.width, r.height, 1e-6)
  r = r.insetBy(dx: -size * cardPadding, dy: -size * cardPadding)
  r.origin.y -= box.height * cardHeadroom
  r.size.height += box.height * cardHeadroom
  let ratio = r.width / r.height
  if ratio < cardAspectRange.lowerBound {
    let width = r.height * cardAspectRange.lowerBound
    r = r.insetBy(dx: (r.width - width) / 2, dy: 0)
  } else if ratio > cardAspectRange.upperBound {
    let height = r.width / cardAspectRange.upperBound
    r = r.insetBy(dx: 0, dy: (r.height - height) / 2)
  }
  let picture = CGRect(x: 0, y: 0, width: a, height: 1)
  r.size.width = min(r.width, picture.width)
  r.size.height = min(r.height, picture.height)
  r.origin.x = min(max(r.minX, 0), picture.maxX - r.width)
  r.origin.y = min(max(r.minY, 0), picture.maxY - r.height)
  return CGRect(x: r.minX / a, y: r.minY, width: r.width / a, height: r.height)
}

// MARK: - 그림 한 장

/// 맞출 때 본 것. 이것이 바뀌면 Vision을 다시 돌리지 않고 다시 맞춘다.
public struct FigureMatchBasis: Codable, Equatable, Sendable {
  /// 구도 읽기가 짐작한 카메라 높이각·기울기(읽은 적이 없으면 0) — 보기 화면의 「가까운 모션」과 같게.
  public var pitch: Double
  public var roll: Double
  /// 「캐릭터 그림 읽기」에서 손으로 고친 인물(고친 적이 없으면 nil). 겹침 켜고 끄기는 맞추기와 상관없어 비워 둔다.
  public var edited: PoseReading?

  public init(pitch: Double = 0, roll: Double = 0, edited: PoseReading? = nil) {
    self.pitch = pitch
    self.roll = roll
    self.edited = edited.map {
      var pose = $0
      pose.hiddenOverlays = []
      return pose
    }
  }

  /// 그 그림의 인물 읽기(`pose.json`)와 구도 읽기(`reading.json`)에서.
  public init(pose: PoseReading?, composition: ReadComposition?) {
    let pitch = composition.flatMap { c in c.horizon.map { cameraPitch(horizon: $0, lens: c.lens) }
    }
    self.init(
      pitch: pitch ?? 0, roll: composition?.horizon?.tilt ?? 0,
      edited: pose?.isEdited == true ? pose : nil)
  }
}

/// 참고 그림 한 장의 그림 포즈(그 그림 폴더의 `figures.json`).
public struct PictureFigures: Codable, Equatable, Sendable {
  /// 읽는 규칙을 바꾸면 올린다 — 낮은 것은 다시 읽는다.
  public static let currentVersion = 1

  public var version: Int
  /// 그림 가로 ÷ 세로.
  public var aspect: Double
  /// Vision이 찾은 사람(`largestFigures`). 손으로 고쳐도 그대로 둔다 — 고친 것을 되돌리면 다시 이것으로 맞춘다.
  public var detected: [[PoseJoint: CGPoint]]
  public var basis: FigureMatchBasis
  /// 카드가 되는 사람(큰 사람부터). 손으로 고친 사람은 그 사람 자리에 고친 관절로 들어간다.
  public var figures: [DrawnFigure]

  /// Vision이 찾은 사람 모두(관절 수와 상관없이)를 받아 고르고 맞춘다.
  public init(people: [[PoseJoint: CGPoint]], aspect: Double, basis: FigureMatchBasis) {
    version = Self.currentVersion
    self.aspect = aspect
    detected = largestFigures(people, aspect: aspect)
    self.basis = basis
    figures = []
    figures = matched()
  }

  public func rematched(_ basis: FigureMatchBasis) -> PictureFigures {
    var copy = self
    copy.basis = basis
    copy.figures = copy.matched()
    return copy
  }

  private func matched() -> [DrawnFigure] {
    var result = detected.compactMap {
      DrawnFigure(
        reading: PoseReading(detected: $0, aspect: aspect), pitch: basis.pitch, roll: basis.roll,
        isEdited: false)
    }
    guard let edited = basis.edited,
      let figure = DrawnFigure(
        reading: edited, pitch: basis.pitch, roll: basis.roll, isEdited: true)
    else { return result }
    // 손으로 고친 사람은 Vision이 찾은 같은 사람(관절 범위가 가장 많이 겹치는 사람) 자리에 넣는다. 찾은 사람이 없거나
    // 겹치는 사람이 없으면(Vision이 놓친 사람을 손으로 찍었다) 사용자가 고른 사람이라 맨 앞에 둔다.
    let overlaps = result.map { overlap($0.box, figure.box) }
    if let best = overlaps.indices.max(by: { overlaps[$0] < overlaps[$1] }),
      overlaps[best] >= Self.sameFigureOverlap
    {
      result[best] = figure
    } else {
      result.insert(figure, at: 0)
      result = Array(result.prefix(drawnFiguresPerPicture))
    }
    return result
  }

  /// 두 관절 범위가 이만큼(작은 쪽 넓이에 대한 겹친 넓이) 겹치면 같은 사람으로 본다. 고친 관절은 못 찾은 팔다리까지
  /// 들어가 범위가 커지므로 IoU가 아니라 작은 쪽에 견준다.
  static let sameFigureOverlap = 0.5

  private func overlap(_ a: CGRect, _ b: CGRect) -> Double {
    // 관절이 한 줄로 늘어서면 넓이가 0이라 아주 조금 부풀려 잰다.
    let (a, b) = (a.insetBy(dx: -1e-3, dy: -1e-3), b.insetBy(dx: -1e-3, dy: -1e-3))
    let i = a.intersection(b)
    guard !i.isNull else { return 0 }
    return Double(i.width * i.height) / Double(min(a.width * a.height, b.width * b.height))
  }
}
