import CoreGraphics
import Foundation

// 명세 6단계 「담기」의 자동으로 나누기 — 「가져오기」 맨 위에 넣거나 「Folio로 열기」로 온 그림을 캐릭터·미술·장면으로 나눈다.
// 앱이 그림에서 사람·장소를 찾는 것은 이때뿐이다. 사람 자세와 그림 분류는 앱이 Vision으로 찾고, 여기서는 나누기만 한다.

/// 그림 속 사람의 관절(Vision 사람 자세와 같은 점). 왼쪽·오른쪽은 그림 속 사람 몸의 왼쪽·오른쪽이다.
public enum PoseJoint: String, CaseIterable, Codable, Sendable {
  case nose, neck
  case leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist
  case root, leftHip, rightHip, leftKnee, rightKnee, leftAnkle, rightAnkle
}

/// Vision이 찾은 얼굴 점(그림 비율, 위가 0). 코를 못 찾은 사람(뒷모습)의 머리 자리를 잡는 데만 쓴다.
public struct FacePoints: Equatable, Sendable {
  public var leftEye: CGPoint?
  public var rightEye: CGPoint?
  public var leftEar: CGPoint?
  public var rightEar: CGPoint?

  public init(
    leftEye: CGPoint? = nil, rightEye: CGPoint? = nil, leftEar: CGPoint? = nil,
    rightEar: CGPoint? = nil
  ) {
    self.leftEye = leftEye
    self.rightEye = rightEye
    self.leftEar = leftEar
    self.rightEar = rightEar
  }
}

/// Vision이 찾은 사람 하나: 관절과 얼굴 점.
public struct DetectedPerson: Equatable, Sendable {
  public var joints: [PoseJoint: CGPoint]
  public var face: FacePoints

  public init(joints: [PoseJoint: CGPoint], face: FacePoints = FacePoints()) {
    self.joints = joints
    self.face = face
  }

  /// 읽을 관절: 코를 못 찾았으면 귀나 눈으로 잡은 머리 자리를 `.nose`에 둔다(`headPoint`) — 뒷모습도 머리를 찾은 사람이라
  /// 관절 수와 키에 넣는다.
  public func readJoints(aspect: Double) -> [PoseJoint: CGPoint] {
    guard joints[.nose] == nil, let head = headPoint(joints, face: face, aspect: aspect) else {
      return joints
    }
    return joints.merging([.nose: head]) { a, _ in a }
  }
}

/// 귀 가운데에서 코까지를 목 → 귀 가운데 방향으로 잰 거리 ÷ 목 → 귀 가운데 길이. 음수라 코는 귀보다 조금 목 쪽(아래)이다.
/// 실제 그림으로 쟀다(macOS Vision, 긴 변 1024, 코·두 귀·목 모두 믿음 0.5 이상인 사람): 사용자 참고 그림 423장의 66명은
/// 중앙값 −0.074(가운데 절반 −0.137 ~ −0.019), 지브리 장면 1,228장을 더한 172명은 −0.063.
let earToNoseRatio = -0.07
/// 눈 가운데에서 코까지, 같은 식. 코·두 눈·목을 찾은 626명(같은 두 묶음)의 중앙값 −0.155(가운데 절반 −0.197 ~ −0.124).
let eyeToNoseRatio = -0.155

/// 코를 못 찾은 사람의 머리 자리.
/// - 두 눈이 있으면 눈 가운데, 두 귀가 있으면 귀 가운데에서 목 반대쪽으로 잰 비(`eyeToNoseRatio`·`earToNoseRatio`)만큼 옮긴다.
/// - 한쪽 귀(없으면 한쪽 눈)만 있으면 그 점을 몸 축(골반 → 목, 없으면 세로)으로 내려 놓고 같은 비로 옮긴다 — 두 귀를 찾은
///   사람의 귀 가운데는 몸 축에서 거의 비키지 않는다(같은 172명 중 몸통까지 찾은 62명, 중앙값 −0.02).
/// - 목이 없으면 두 어깨 가운데를 목으로 본다. 그것도 없으면 얼굴 점을 그대로 쓴다.
/// 코가 있거나 얼굴 점이 하나도 없으면 nil.
public func headPoint(_ joints: [PoseJoint: CGPoint], face: FacePoints, aspect: Double) -> CGPoint?
{
  guard joints[.nose] == nil else { return nil }
  let iso = { (p: CGPoint) in CGPoint(x: p.x * aspect, y: p.y) }
  func mid(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? {
    guard let a, let b else { return nil }
    return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
  }
  let neck = joints[.neck].map(iso) ?? mid(joints[.leftShoulder], joints[.rightShoulder]).map(iso)
  let both: (CGPoint, Double)? =
    mid(face.leftEye, face.rightEye).map { (iso($0), eyeToNoseRatio) }
    ?? mid(face.leftEar, face.rightEar).map { (iso($0), earToNoseRatio) }
  let one: (CGPoint, Double)? =
    (face.leftEar ?? face.rightEar).map { (iso($0), earToNoseRatio) }
    ?? (face.leftEye ?? face.rightEye).map { (iso($0), eyeToNoseRatio) }
  guard let cue = both ?? one else { return nil }
  var point = cue.0
  let ratio = cue.1
  guard let neck else { return CGPoint(x: point.x / aspect, y: point.y) }
  if both == nil {
    let root =
      joints[.root].map(iso) ?? mid(joints[.leftHip], joints[.rightHip]).map(iso)
    var up = CGPoint(x: 0, y: -1)
    if let root, hypot(neck.x - root.x, neck.y - root.y) > 1e-9 {
      let l = hypot(neck.x - root.x, neck.y - root.y)
      up = CGPoint(x: (neck.x - root.x) / l, y: (neck.y - root.y) / l)
    }
    let h = (point.x - neck.x) * up.x + (point.y - neck.y) * up.y
    point = CGPoint(x: neck.x + up.x * h, y: neck.y + up.y * h)
  }
  let head = CGPoint(
    x: point.x + (point.x - neck.x) * ratio, y: point.y + (point.y - neck.y) * ratio)
  return CGPoint(x: head.x / aspect, y: head.y)
}

/// 관절 범위 상자(그림 비율). 관절이 없으면 nil.
public func jointBox(_ joints: [PoseJoint: CGPoint]) -> CGRect? {
  guard let first = joints.values.first else { return nil }
  var box = CGRect(origin: first, size: .zero)
  for p in joints.values { box = box.union(CGRect(origin: p, size: .zero)) }
  return box
}

/// 사람으로 치는 관절 수.
let minimumSortJoints = 8
/// 키를 견줄 사람 수(큰 사람부터).
let sortedPeople = 4

/// 관절이 8개 이상인 사람을 큰 사람(관절 범위의 넓이, 그림 가로세로 비율을 살려 잰다)부터 최대 4명. 크기가 같으면 받은 순서.
public func largestFigures(_ people: [[PoseJoint: CGPoint]], aspect: Double)
  -> [[PoseJoint: CGPoint]]
{
  let ranked = people.enumerated().compactMap {
    offset, joints -> (offset: Int, joints: [PoseJoint: CGPoint], area: Double)? in
    guard joints.count >= minimumSortJoints, let box = jointBox(joints) else { return nil }
    return (offset, joints, box.width * aspect * box.height)
  }
  .sorted { $0.area != $1.area ? $0.area > $1.area : $0.offset < $1.offset }
  return ranked.prefix(sortedPeople).map(\.joints)
}

/// 「가져오기」 맨 위·「Folio로 열기」로 들어온 그림과 「참고」 탭 시절의 그림을 나누는 규칙(명세 「담기」):
/// 관절 8개 이상인 사람이 그림 높이의 1/3 넘게 서 있으면 캐릭터, 사람이 없거나 작고(1/4 아래) 장소로 읽히면 미술(`world`),
/// 나머지는 장면. 물건으로는 보내지 않는다 — 그 탭에서 담거나 옮겨 온 그림만 놓인다.
///
/// 장소는 Vision 그림 분류 표지(`placeLabels`) 가운데 하나가 믿음 0.3 이상이면 장소로 본다. 소실점은 쓰지 않는다 — 만화 한
/// 쪽은 칸 테두리가 소실점처럼 모여 거의 다 장소가 되어 버린다(시험한 만화 쪽 197장 중 140장). 사람 크기는 관절 범위의 높이다.
/// 실제 참고 그림 423장(사람이 붙인 이름 앞말은 규칙에 쓰지 않고 맞는지 보는 데만 썼다)에서: 인물 그림 113장 → 캐릭터 83 ·
/// 세계관 11 · 장면 19, 배경 그림 113장 → 9 · 89 · 15, 만화 쪽 197장 → 5 · 6 · 186.
public func sortedKind(people: [[PoseJoint: CGPoint]], aspect: Double, labels: [String: Double])
  -> ReferenceKind
{
  let tallest =
    largestFigures(people, aspect: aspect).compactMap { jointBox($0)?.height }.max() ?? 0
  if tallest > characterFigureHeight { return .character }
  let place = labels.contains { placeLabels.contains($0.key) && $0.value >= placeConfidence }
  return tallest < smallFigureHeight && place ? .world : .story
}

/// 캐릭터로 보는 사람 높이(그림 높이에 대한 몫, 관절 범위).
let characterFigureHeight = 1.0 / 3
/// 미술로 볼 때 「작은」 사람 높이.
let smallFigureHeight = 0.25
let placeConfidence = 0.3
/// 장소(풍경·건물·실내)를 뜻하는 Vision 그림 분류 표지.
let placeLabels: Set<String> = [
  "outdoor", "land", "sky", "blue_sky", "night_sky", "structure", "building", "cityscape",
  "skyscraper", "house_single", "castle", "ruins", "tower", "belltower", "clock_tower",
  "lighthouse",
  "bridge", "arch", "roof", "fence", "stairs", "alley", "street", "road", "dirt_road", "railroad",
  "train_station", "storefront", "interior_room", "interior_shop", "living_room", "dining_room",
  "bedroom", "kitchen_room", "bathroom_room", "classroom", "airport", "parking_lot", "park",
  "garden", "greenhouse", "farm", "rice_field", "forest", "foliage", "grass", "tree", "hill",
  "mountain", "canyon", "cliff", "cave", "desert", "rocks", "island", "beach", "shore", "ocean",
  "lake", "river", "waterfall", "wetland", "waterways", "water_body", "snow", "window", "portal",
]
