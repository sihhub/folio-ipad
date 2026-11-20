import CoreGraphics
import Foundation

// 명세 6단계 「참고 스케치」의 캐릭터 카드와 「캐릭터 그림 읽기」. 참고 그림 속 사람을 가장 가까운 포즈별로 모은다. 사람 찾기
// (Vision)와 카드 그림 자르기는 앱이 하고, 여기서는 사람 고르기 · 맞추기 · 「그 밖의 자세」 가르기 · 카드 상자 · 갤러리 순서를
// 계산한다. 형식은 앱 내부용이라 약속에 들지 않는다.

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
  largestFigures(people, joints: { $0 }, aspect: aspect)
}

func largestFigures<Person>(
  _ people: [Person], joints: (Person) -> [PoseJoint: CGPoint], aspect: Double
) -> [Person] {
  var ranked: [(offset: Int, person: Person, area: Double)] = []
  for (offset, person) in people.enumerated() {
    let found = joints(person)
    guard found.count >= minimumMatchedJoints else { continue }
    ranked.append((offset, person, figureArea(found, aspect: aspect)))
  }
  ranked.sort { $0.area != $1.area ? $0.area > $1.area : $0.offset < $1.offset }
  return ranked.prefix(drawnFiguresPerPicture).map(\.person)
}

/// 한 뼈대가 붙어 선 두 사람에 걸쳤는지(명세 「사람 찾기」): 이 사람의 어깨·고관절 하나가 다른 사람의 어깨·고관절과
/// 이 사람 몸통(목~골반) 길이의 `sharedJointDistance`만큼 안에 있으면, 한 몸의 관절을 두 뼈대가 나눠 가진 것이다.
/// 몸통을 잴 수 없으면(목이나 골반이 없으면) 가르지 않는다.
///
/// 한 관절을 두 뼈대가 나눠 가지면 어느 쪽이 맞는지 가릴 수 없어 둘 다 걸린다.
///
/// 실제 그림으로 정했다(macOS Vision, 사용자 참고 그림 423장 + 지브리 장면 1,228장).
/// - 이 규칙에 걸린 카드 사람 12명은 눈으로 보아 모두 이웃한 사람에 걸쳐 있었다. 423장에서 3명: 추억은 방울방울 45의
///   세일러복 두 소녀가 서로의 팔·어깨를 나눠 가진 두 뼈대와, 블랙잭 174쪽에서 칸을 넘어 이은 뼈대. 지브리에서 9명.
///   거리는 몸통의 2~10%였다.
/// - 걸리지 않은 카드 사람 중 가장 가까운 것은 13%였고 바른 사람이었다(블랙잭 5쪽 — 그 어깨에 다른 뼈대의 고관절이 걸쳤다).
///   손을 잡거나 안은 사람은 손목이 겹칠 뿐 어깨·고관절은 겹치지 않는다.
/// - 명세의 예인 「어깨 폭 ÷ 몸통」으로는 가를 수 없었다: 만화 칸을 넘어 이은 뼈대가 1.5~1.7이지만, 기어가거나 몸을 숙인 한
///   사람도 1.3~1.5가 나온다(몸통이 짧게 보인다). 세일러복 두 소녀의 뼈대는 0.53·0.76으로 보통 사람과 같다.
func straddlesTwoPeople(_ index: Int, in people: [[PoseJoint: CGPoint]], aspect: Double) -> Bool {
  let iso = { (p: CGPoint) in CGPoint(x: p.x * aspect, y: p.y) }
  let body = people[index].mapValues(iso)
  let hips = [body[.leftHip], body[.rightHip]].compactMap { $0 }
  let root =
    body[.root]
    ?? (hips.count == 2
      ? CGPoint(x: (hips[0].x + hips[1].x) / 2, y: (hips[0].y + hips[1].y) / 2) : nil)
  guard let neck = body[.neck], let root else { return false }
  let reach = hypot(root.x - neck.x, root.y - neck.y) * sharedJointDistance
  guard reach > 0 else { return false }
  let trunk: [PoseJoint] = [.leftShoulder, .rightShoulder, .leftHip, .rightHip]
  let mine = trunk.compactMap { body[$0] }
  for (other, joints) in people.enumerated() where other != index {
    for q in trunk.compactMap({ joints[$0].map(iso) }) {
      if mine.contains(where: { hypot($0.x - q.x, $0.y - q.y) < reach }) { return true }
    }
  }
  return false
}

/// `straddlesTwoPeople`에서 같은 자리로 보는 거리(몸통 길이에 대한 몫).
let sharedJointDistance = 0.12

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
  /// 다리가 맞춘 포즈보다 훨씬 굽었는지(`MotionMatch.legsBent`). 버전 4 전에 읽은 것에는 없다.
  public var legsBent: Bool?
  /// 「캐릭터 그림 읽기」에서 손으로 고친 사람인지.
  public var isEdited: Bool

  public init(
    joints: [PoseJoint: CGPoint], box: CGRect, motion: Motion, direction: Double,
    distance: Double, legsBent: Bool = false, isEdited: Bool = false
  ) {
    self.joints = joints
    self.box = box
    self.motion = motion
    self.direction = direction
    self.distance = distance
    self.legsBent = legsBent
    self.isEdited = isEdited
  }

  /// 보기 화면과 같은 계산(`PoseReading.motionMatch`)으로 맞춘다. 견줄 관절이 모자라면 nil.
  /// 카메라 높이각·기울기는 보지 않는다 — 캐릭터 참고 스케치는 구도를 읽지 않는다.
  public init?(reading: PoseReading) {
    let joints = reading.matchingJoints
    guard let match = reading.motionMatch(), let box = jointBox(joints) else { return nil }
    self.init(
      joints: joints, box: box, motion: match.motion, direction: match.direction,
      distance: match.distance, legsBent: match.legsBent, isEdited: reading.isEdited)
  }

  /// 맞춘 포즈가 이 사람을 설명하지 못하는지(`MotionMatch.isOther`와 같은 가름).
  public var isOther: Bool { distance > otherPoseDistance || legsBent == true }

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

/// 참고 그림 한 장의 사람들(그 그림 폴더의 `figures.json`) — 캐릭터 참고 스케치에서 사람 하나가 카드 하나다.
public struct PictureFigures: Codable, Equatable, Sendable {
  /// 읽는 규칙을 바꾸면 올린다 — 낮은 것은 다시 읽고, 손으로 고친 사람은 옮겨 온다(`adopt(outdated:)`).
  /// 2·3: `PoseReading` 2·3과 같다(빈 관절 채우기 · 뒷모습의 머리 자리 · 통째로 못 찾은 팔다리).
  /// 4: `PoseReading` 4(두 눈이 보이면 앞쪽 방향 · 굽은 다리)와, 두 사람에 걸친 뼈대는 카드로 만들지 않는다.
  public static let currentVersion = 4

  public var version: Int
  /// 그림 가로 ÷ 세로.
  public var aspect: Double
  /// 카드가 되는 사람(큰 사람부터 최대 4명). 손으로 고친 관절·눈금도 여기에 둔다.
  public private(set) var people: [PoseReading]
  /// 사람마다 가장 가까운 포즈(`people`과 같은 순서). 고칠 때마다 그 사람만 다시 맞춘다.
  public private(set) var figures: [DrawnFigure]

  /// Vision이 찾은 사람 모두(관절 수와 상관없이)를 받아 고르고 맞춘다. 코를 못 찾은 사람은 귀·눈으로 잡은 머리 자리도
  /// 관절로 센다 — 뒷모습도 머리를 찾은 사람이다. 두 사람에 걸친 뼈대(`straddlesTwoPeople`)는 고르지 않는다.
  public init(people: [DetectedPerson], aspect: Double) {
    version = Self.currentVersion
    self.aspect = aspect
    let bodies = people.map(\.joints)
    let read = people.indices
      .filter { !straddlesTwoPeople($0, in: bodies, aspect: aspect) }
      .map { i in
        let p = people[i]
        return (joints: p.readJoints(aspect: aspect), facingAway: p.facingAway, face: p.showsFace)
      }
    self.people = largestFigures(read, joints: \.joints, aspect: aspect).map {
      PoseReading(
        detected: $0.joints, aspect: aspect, facingAway: $0.facingAway, showsFace: $0.face)
    }
    figures = []
    figures = self.people.map(Self.figure)
  }

  /// 얼굴 점 없이 관절만.
  public init(detected people: [[PoseJoint: CGPoint]], aspect: Double) {
    self.init(people: people.map { DetectedPerson(joints: $0) }, aspect: aspect)
  }

  /// 손으로 고친 그 사람을 저장하고 다시 맞춘다.
  public mutating func update(_ index: Int, to reading: PoseReading) {
    guard people.indices.contains(index) else { return }
    people[index] = reading
    figures[index] = Self.figure(reading)
  }

  /// 「참고」 탭 시절에 손으로 고친 인물(`pose.json`, 그림에 한 사람)을 그 사람 자리에 넣는다 — Vision이 찾은 같은 사람
  /// (관절 범위가 가장 많이 겹치는 사람)이 없으면 사용자가 손으로 찍은 사람이라 맨 앞에 둔다. 고친 적이 없으면 그대로다.
  public mutating func adopt(legacy pose: PoseReading) {
    guard pose.isEdited, let box = jointBox(pose.matchingJoints) else { return }
    let overlaps = figures.map { overlap($0.box, box) }
    if let best = overlaps.indices.max(by: { overlaps[$0] < overlaps[$1] }),
      overlaps[best] >= Self.sameFigureOverlap
    {
      update(best, to: pose)
    } else {
      people.insert(pose, at: 0)
      figures.insert(Self.figure(pose), at: 0)
      people = Array(people.prefix(drawnFiguresPerPicture))
      figures = Array(figures.prefix(drawnFiguresPerPicture))
    }
  }

  /// 읽는 규칙이 바뀌어 다시 읽은 그림에, 옛 읽기의 사람을 옮긴다 — 손으로 고친 관절과 눈금을 잃지 않게.
  /// 같은 사람(Vision이 찾은 관절 범위가 가장 많이 겹치는 새 사람)이 있으면 새 읽기 위에 고친 것만 얹는다: 손으로 옮긴 관절은
  /// 그 자리, 손대지 않은 관절은 새 규칙으로 채운 자리다. 눈금은 하나라도 고쳤으면 옛 눈금을 모두 쓴다 — 한 벌로 맞춘 자라서.
  /// 켜고 끈 겹침도 옮긴다. 같은 사람이 없는데 고쳤으면 옛 사람을 그대로 맨 앞에 둔다(`adopt(legacy:)`처럼).
  public mutating func adopt(outdated old: PictureFigures) {
    var taken: Set<Int> = []
    for person in old.people {
      guard let box = Self.identityBox(person) else { continue }
      let overlaps = people.indices.map { i -> Double in
        guard !taken.contains(i), let b = Self.identityBox(people[i]) else { return 0 }
        return overlap(b, box)
      }
      if let best = overlaps.indices.max(by: { overlaps[$0] < overlaps[$1] }),
        overlaps[best] >= Self.sameFigureOverlap
      {
        taken.insert(best)
        var merged = people[best]
        for (joint, p) in person.joints where person.initialJoints[joint] != p {
          merged.joints[joint] = p
        }
        if person.marks != person.initialMarks { merged.marks = person.marks }
        merged.hiddenOverlays = person.hiddenOverlays
        if merged != people[best] { update(best, to: merged) }
      } else if person.isEdited {
        people.insert(person, at: 0)
        figures.insert(Self.figure(person), at: 0)
        taken = Set(taken.map { $0 + 1 })
        taken.insert(0)
        people = Array(people.prefix(drawnFiguresPerPicture))
        figures = Array(figures.prefix(drawnFiguresPerPicture))
      }
    }
  }

  /// 같은 사람인지 가릴 범위: Vision이 찾은 관절(손으로 찍은 사람이면 견줄 관절).
  private static func identityBox(_ person: PoseReading) -> CGRect? {
    jointBox(person.detected) ?? jointBox(person.matchingJoints)
  }

  /// 견줄 수 없어도(관절이 한 점에 몰려 크기가 0) 카드는 남기고 「그 밖의 자세」로 둔다. 차이 4는 몸 크기를 1로 둔 모양끼리
  /// 날 수 있는 가장 큰 차이다(JSON에 무한대는 쓸 수 없다).
  private static func figure(_ reading: PoseReading) -> DrawnFigure {
    DrawnFigure(reading: reading)
      ?? DrawnFigure(
        joints: reading.joints, box: jointBox(reading.joints) ?? .zero, motion: .stand,
        direction: 0, distance: 4, isEdited: reading.isEdited)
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
