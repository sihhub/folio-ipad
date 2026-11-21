import CoreGraphics
import Foundation
import simd

// 명세 4단계 「장면 구도 가이드」의 공개 API. 마네킹은 캐릭터의 비율(명세 3단계 「비율 고치기」 — 높이선·폭·팔·손·발)을
// 따른다. 앱과 계산 쪽이 이 모양을 같이 보고 만든다 — 바꿀 때는 명세부터 고친다.

/// 장면의 화면 비율. 캔버스는 긴 변 3840 px이고, 장면을 만들 때 정하면 바꾸지 않는다.
public enum FrameAspect: String, CaseIterable, Codable, Sendable {
  case wide, standard, square, tall, cinema

  public var label: String {
    switch self {
    case .wide: "16:9"
    case .standard: "4:3"
    case .square: "1:1"
    case .tall: "9:16"
    case .cinema: "2.39:1"
    }
  }

  public var canvasSize: (width: Int, height: Int) {
    switch self {
    case .wide: (3840, 2160)
    case .standard: (3840, 2880)
    case .square: (3840, 3840)
    case .tall: (2160, 3840)
    case .cinema: (3840, 1608)
    }
  }
}

/// 장면의 모션 — 포즈 라이브러리(명세 6단계)의 포즈 40개. 분류(`category`)별로 명세 표의 순서대로 둔다.
/// 저장된 장면은 rawValue로 읽으므로, 포즈 라이브러리 전에 있던 모션 아홉(stand·walk·run·jumpReady·jump·sit·swing·
/// lookBack·point)은 그 이름 그대로 해당 포즈에 쓴다.
public enum Motion: String, CaseIterable, Codable, Sendable {
  // 기본
  case attention, stand, handsOnHips, walk, run, runPassing, runFlight, jumpReady, takeoff, jump
  case heroLanding
  // 싸움
  case fightingStance, punchWindup, straightPunch, energyCharge, frontKick, sideKick
  case roundhouseKick, swordMiddle, swordHigh, swordShoulder, headStrike, swing, thrust
  case highGuard, overheadBlock
  // 일상
  case sit, hugKnees, squat, leanOnWall, crossArms, wave, lookBack, point
  // 감정
  case joy, despair, surprise, think, anger, shy

  public var label: String {
    switch self {
    case .attention: "차렷"
    case .stand: "콘트라포스토 서기"
    case .handsOnHips: "허리에 손"
    case .walk: "걷기 접지"
    case .run: "달리기 접지"
    case .runPassing: "달리기 패싱"
    case .runFlight: "달리기 체공"
    case .jumpReady: "점프 준비"
    case .takeoff: "도약"
    case .jump: "점프 정점"
    case .heroLanding: "히어로 착지"
    case .fightingStance: "파이팅 준비"
    case .punchWindup: "펀치 예비동작"
    case .straightPunch: "스트레이트"
    case .energyCharge: "두 손 기 모으기"
    case .frontKick: "앞차기"
    case .sideKick: "옆차기"
    case .roundhouseKick: "돌려차기"
    case .swordMiddle: "칼 중단 겨눔"
    case .swordHigh: "칼 상단"
    case .swordShoulder: "칼 팔상"
    case .headStrike: "머리치기"
    case .swing: "사선베기"
    case .thrust: "찌르기"
    case .highGuard: "하이 가드"
    case .overheadBlock: "칼 머리 위 막기"
    case .sit: "다리 꼬고 앉기"
    case .hugKnees: "무릎 안고 앉기"
    case .squat: "쪼그려 앉기"
    case .leanOnWall: "벽에 기대기"
    case .crossArms: "팔짱"
    case .wave: "손 흔들기"
    case .lookBack: "뒤돌아보기"
    case .point: "가리키기"
    case .joy: "기쁨"
    case .despair: "좌절"
    case .surprise: "놀람"
    case .think: "생각"
    case .anger: "분노"
    case .shy: "수줍음"
    }
  }
}

/// 프레임에 담을 몸 범위.
public enum ShotSize: String, CaseIterable, Codable, Sendable {
  case full, knee, waist, bust, face

  public var label: String {
    switch self {
    case .full: "전신"
    case .knee: "무릎 위"
    case .waist: "허리 위"
    case .bust: "가슴 위"
    case .face: "얼굴"
    }
  }
}

public enum CameraAngle: String, CaseIterable, Codable, Sendable {
  case eye, low, high

  public var label: String {
    switch self {
    case .eye: "눈높이"
    case .low: "로우 앵글"
    case .high: "하이 앵글"
    }
  }
}

/// 렌즈는 세로 화각으로 정한다.
public enum Lens: String, CaseIterable, Codable, Sendable {
  case wide, standard, telephoto

  public var label: String {
    switch self {
    case .wide: "광각"
    case .standard: "표준"
    case .telephoto: "망원"
    }
  }

  /// 세로 화각, 도.
  public var verticalFieldOfView: Double {
    switch self {
    case .wide: 60
    case .standard: 35
    case .telephoto: 15
    }
  }
}

public enum CompositionGrid: String, CaseIterable, Codable, Sendable {
  case thirds, diagonal, golden, center

  public var label: String {
    switch self {
    case .thirds: "3분할"
    case .diagonal: "대각선"
    case .golden: "황금비"
    case .center: "가운데"
    }
  }
}

/// 장면의 두 상태. 구도 잡기에서는 캔버스 위 손동작이 카메라를 움직이고, 그리기에서는 카메라가 고정된다.
public enum SceneMode: String, CaseIterable, Codable, Sendable {
  case framing, drawing

  public var label: String {
    switch self {
    case .framing: "구도 잡기"
    case .drawing: "그리기"
    }
  }
}

/// 마네킹 좌표의 한 점(머리 높이 배수): x = 캐릭터의 왼쪽, y = 위(발바닥 = 0), z = 캐릭터의 앞.
public struct ScenePoint: Codable, Equatable, Sendable {
  public var x: Double
  public var y: Double
  public var z: Double

  public init(x: Double, y: Double, z: Double) {
    self.x = x
    self.y = y
    self.z = z
  }
}

/// 손으로 잡는 자유 카메라. 바라보는 점(`target`, 마네킹 중심)을 화면의 한 자리(`frame`)에 둔 채 그 둘레를 돈다.
public struct SceneCameraState: Codable, Equatable, Sendable {
  public static let pitchRange: ClosedRange<Double> = -60...60
  public static let rollRange: ClosedRange<Double> = -45...45

  /// 방향, 도(0 ≤ 값 < 360). 카메라가 마네킹 둘레 어디에 있는지를 마네킹이 화면에서 향하는 쪽으로 적는다:
  /// 0 = 마네킹이 카메라를 봄, 90 = 화면 왼쪽을 봄(설정화의 옆 칸과 같은 방향).
  public var direction: Double
  /// 높이각, 도. 카메라를 위로 든 각도라 + = 아래에서 올려다봄, − = 위에서 내려다봄.
  public var pitch: Double
  /// 바라보는 점에서 카메라까지, 머리 배수.
  public var distance: Double
  /// 바라보며 도는 점 — 빠른 구도가 정한 샷 범위의 가운데.
  public var target: ScenePoint
  /// 프레임 안 위치: 바라보는 점이 놓이는 자리. 프레임 폭·높이에 대한 비율(0.5, 0.5 = 가운데).
  public var frame: CGPoint
  /// 화면 기울기(더치), 도. 양수면 시계 방향. 바라보는 점을 축으로 돈다.
  public var roll: Double
  public var lens: Lens
  /// 바라보는 점이 광축에서 벗어난 정도(카메라에서 본 기울기 tan, 오른쪽·위 +). 빠른 구도는 높이각을 규칙대로 둔 채
  /// 몸 범위를 프레임에 맞추려고 렌즈 시프트를 쓰는데, 그 시프트를 이 값으로 지닌다. 손동작은 이 값을 바꾸지 않는다.
  public var axisOffset: CGPoint

  public init(
    direction: Double, pitch: Double, distance: Double, target: ScenePoint, frame: CGPoint,
    roll: Double = 0, lens: Lens = .standard, axisOffset: CGPoint = .zero
  ) {
    self.direction = direction
    self.pitch = pitch
    self.distance = distance
    self.target = target
    self.frame = frame
    self.roll = roll
    self.lens = lens
    self.axisOffset = axisOffset
  }
}

public struct SceneSettings: Codable, Equatable, Sendable {
  public var aspect: FrameAspect
  public var motion: Motion
  /// 빠른 구도에서 마지막으로 고른 샷·앵글·방향(도).
  public var shot: ShotSize
  public var angle: CameraAngle
  public var direction: Double
  /// 카메라 값이 없을 때 빠른 구도에 넣는 기울기(도). 카메라 값이 들어오기 전 장면이 저장한 기울기를 이어받는다.
  public var roll: Double
  /// 손으로 잡은 카메라. nil이면 아직 정하지 않았다(처음 여는 새 장면, 카메라 값이 들어오기 전 장면) — 빠른 구도로 만든다.
  public var camera: SceneCameraState?
  public var composition: CompositionGrid
  public var showsFloor: Bool
  /// 참고 그림에서 읽어 온 구도(명세 6단계). 마네킹·카메라와 함께 구도 가이드에 깔려 이 설정에 둔다. 없던 장면은 nil로 읽힌다.
  public var reference: ReferenceGuide?

  // 카메라 값이 들어오기 전 장면과 같은 이름으로 읽고 쓴다(그때는 방향이 yaw, 기울기가 dutch였다).
  enum CodingKeys: String, CodingKey {
    case aspect, motion, shot, angle, direction = "yaw", roll = "dutch", camera, composition
    case showsFloor, reference
  }

  public init(
    aspect: FrameAspect = .wide, motion: Motion = .stand, shot: ShotSize = .full,
    angle: CameraAngle = .eye, direction: Double = 30, roll: Double = 0,
    camera: SceneCameraState? = nil, composition: CompositionGrid = .thirds,
    showsFloor: Bool = true
  ) {
    self.aspect = aspect
    self.motion = motion
    self.shot = shot
    self.angle = angle
    self.direction = direction
    self.roll = roll
    self.camera = camera
    self.composition = composition
    self.showsFloor = showsFloor
  }
}

extension SceneSettings {
  /// 빠른 구도(명세 「빠른 구도 규칙」)로 만든 카메라 — 이 설정의 샷·앵글·방향·기울기에 렌즈를 더한다.
  public func quickCamera(lens: Lens, proportions: ProportionSet) -> SceneCameraState {
    SceneCameraState.quick(
      shot: shot, angle: angle, direction: direction, lens: lens, roll: roll, motion: motion,
      aspect: aspect, proportions: proportions)
  }

  /// 가이드를 그릴 카메라: 손으로 잡은 값, 없으면 표준 렌즈 빠른 구도.
  public func resolvedCamera(proportions: ProportionSet) -> SceneCameraState {
    camera ?? quickCamera(lens: .standard, proportions: proportions)
  }

  /// 빠른 구도로 카메라를 옮긴다. 렌즈는 지금 것을 그대로 쓰고, 기울기는 0에서 다시 시작한다.
  public mutating func applyQuick(
    shot: ShotSize, angle: CameraAngle, direction: Double, proportions: ProportionSet
  ) {
    let lens = camera?.lens ?? .standard
    self.shot = shot
    self.angle = angle
    self.direction = normalizedDegrees(direction)
    roll = 0
    camera = quickCamera(lens: lens, proportions: proportions)
  }

  /// 손대지 않은 빠른 구도인지 — 그렇다면 모션·렌즈를 바꿀 때 새 값으로 빠른 구도를 다시 맞춘다.
  /// 같은 입력으로 같은 계산을 하므로 손대지 않았으면 값이 비트까지 같다.
  public func cameraIsQuick(proportions: ProportionSet) -> Bool {
    guard let camera else { return true }
    return camera == quickCamera(lens: camera.lens, proportions: proportions)
  }

  /// 모션을 바꾼다. 손대지 않은 빠른 구도면 새 자세에 다시 맞추고, 손으로 잡은 카메라는 그 자리에 둔다.
  public mutating func setMotion(_ motion: Motion, proportions: ProportionSet) {
    let quick = cameraIsQuick(proportions: proportions)
    let lens = camera?.lens ?? .standard
    self.motion = motion
    if quick, camera != nil { camera = quickCamera(lens: lens, proportions: proportions) }
  }

  /// 렌즈를 바꾼다. 손대지 않은 빠른 구도면 새 렌즈로 다시 맞추고, 손으로 잡은 카메라는 바라보는 점 둘레의 크기가
  /// 그대로 보이게 거리를 함께 옮긴다 — 광각으로 바꾸면 가까이 가서 원근이 세지고, 망원이면 멀어져 납작해진다.
  public mutating func setLens(_ lens: Lens, proportions: ProportionSet) {
    let current = resolvedCamera(proportions: proportions)
    guard current.lens != lens else { return }
    if cameraIsQuick(proportions: proportions) {
      camera = quickCamera(lens: lens, proportions: proportions)
    } else {
      camera = CameraControl(settings: self, proportions: proportions).changeLens(current, to: lens)
    }
  }
}

/// 각도를 0 ≤ 값 < 360으로 접는다.
public func normalizedDegrees(_ degrees: Double) -> Double {
  guard degrees.isFinite else { return 0 }
  let a = degrees.truncatingRemainder(dividingBy: 360)
  return a < 0 ? a + 360 : a
}

/// 구도 가이드 한 획. 좌표는 장면 캔버스 px(왼쪽 위가 0, 아래로 +).
public struct GuideStroke: Equatable, Sendable {
  public enum Kind: Sendable, Equatable {
    case composition, horizon, floor, actionLine, head, faceCross, torso, limb, joint
    /// 명세 「깔리는 선」 5·6·7: 머리 세부(귀·눈·코·입·목 근육선), 손, 발.
    case headDetail, hand, foot
    /// 명세 「가이드 그림체」: 머리카락 부피(늘 점선)와 몸 안쪽 보조선(척추·가운데선·골반 테두리·빗장뼈, 윤곽보다 옅게).
    case hair, construction
  }

  public var kind: Kind
  public var points: [CGPoint]
  public var closed: Bool
  /// 카메라에서 가려지는 몸 뒤쪽 선 — 앱은 점선으로 옅게 그린다.
  public var isBehind: Bool

  public init(kind: Kind, points: [CGPoint], closed: Bool = false, isBehind: Bool = false) {
    self.kind = kind
    self.points = points
    self.closed = closed
    self.isBehind = isBehind
  }
}

public struct SceneGuide: Equatable, Sendable {
  public var canvasSize: CGSize
  public var strokes: [GuideStroke]

  public init(canvasSize: CGSize, strokes: [GuideStroke]) {
    self.canvasSize = canvasSize
    self.strokes = strokes
  }
}

/// 장면 설정과 캐릭터 비율로 구도 가이드(구도선·지평선·바닥·마네킹)를 만든다.
public func sceneGuide(_ settings: SceneSettings, proportions: ProportionSet) -> SceneGuide {
  let (w, h) = settings.aspect.canvasSize
  let size = CGSize(width: w, height: h)
  let body = Skeleton(proportions: proportions).pose(settings.motion)
  let state =
    settings.camera
    ?? SceneCameraState.quick(
      shot: settings.shot, angle: settings.angle, direction: settings.direction, lens: .standard,
      roll: settings.roll, body: body, size: size)
  let camera = SceneCamera(state, size: size)
  // 프레임 밖으로 조금 넘친 선은 남겨 가장자리에서 선이 뚝 끊겨 보이지 않게 하고, 그보다 먼 것은 버린다.
  let margin = max(size.width, size.height) * 0.1
  let clip = CGRect(origin: .zero, size: size).insetBy(dx: -margin, dy: -margin)

  var strokes = compositionStrokes(settings.composition, size: size)
  strokes += horizonStrokes(camera, size: size)
  if settings.showsFloor {
    strokes += floorStrokes(body, facing: settings.direction, camera: camera, clip: clip)
  }
  let pose = preset(settings.motion)
  let forms = BodyFormsCache.shared.forms(.init(motion: settings.motion, proportions: proportions))
  {
    BodyForms(body, hands: pose.hands, toeBend: pose.toeBend)
  }
  strokes +=
    MannequinDrawing(
      body: body, support: pose.support, camera: camera, clip: clip, hands: pose.hands,
      toeBend: pose.toeBend, forms: forms
    ).strokes
  return SceneGuide(canvasSize: size, strokes: strokes)
}

/// 따라 그리기 장면(명세 9단계 「이 그림으로 그리기」)의 가이드: 고른 구도선뿐이다. 카메라가 없으므로 지평선·바닥 원근선·마네킹을
/// 두지 않는다 — 따라 그릴 그림이 구도다.
public func tracingSceneGuide(_ settings: SceneSettings) -> SceneGuide {
  let (w, h) = settings.aspect.canvasSize
  let size = CGSize(width: w, height: h)
  return SceneGuide(canvasSize: size, strokes: compositionStrokes(settings.composition, size: size))
}

/// 지평선은 프레임 안에 걸칠 때만 긋는다(하이 앵글이면 위로 벗어나기 쉽다).
func horizonStrokes(_ camera: SceneCamera, size: CGSize) -> [GuideStroke] {
  let (a, b) = camera.horizon
  guard let (t0, t1) = rectInterval(a, b, CGRect(origin: .zero, size: size)), t1 > t0 else {
    return []
  }
  return [GuideStroke(kind: .horizon, points: [lerp2(a, b, t0), lerp2(a, b, t1)])]
}

/// 발밑 바닥 격자. 마지막 빠른 구도의 카메라 축(`facing` 방향)에 맞춰 깔아서, 빠른 구도로 옮긴 직후에는 앞뒤로 가는 선이
/// 지평선 위 한 소실점으로 모인다. 격자는 마네킹 바닥에 붙어 있으므로 손으로 카메라를 돌리면 마네킹과 함께 돌아 보인다.
func floorStrokes(_ body: PosedBody, facing: Double, camera: SceneCamera, clip: CGRect)
  -> [GuideStroke]
{
  let feet = (body.joint(.leftFoot) + body.joint(.rightFoot)) / 2
  let turn = rotationY(facing * .pi / 180)
  let across = turn * Vec3(1, 0, 0)
  // 빠른 구도의 카메라가 있는 쪽. 카메라 쪽보다 먼 쪽에 칸을 더 깐다 — 먼 바닥이 소실점 가까이까지 이어져 보이게.
  let toward = turn * Vec3(0, 0, 1)
  // 칸 크기를 키에 묶어 등신이 달라도 몸에 견준 격자 밀도가 같다.
  let cell = body.skeleton.lines.heads / 6
  let (side, back, front) = (10.0, 12.0, 6.0)
  func point(_ a: Double, _ b: Double) -> Vec3 { feet + across * (a * cell) + toward * (b * cell) }
  var strokes: [GuideStroke] = []
  for i in -Int(side)...Int(side) {
    let a = Double(i)
    strokes += camera.strokes([point(a, -back), point(a, front)], kind: .floor, clip: clip)
  }
  for j in -Int(back)...Int(front) {
    let b = Double(j)
    strokes += camera.strokes([point(-side, b), point(side, b)], kind: .floor, clip: clip)
  }
  return strokes
}

func compositionStrokes(_ grid: CompositionGrid, size: CGSize) -> [GuideStroke] {
  let (w, h) = (size.width, size.height)
  func vertical(_ x: Double) -> GuideStroke {
    GuideStroke(kind: .composition, points: [CGPoint(x: x, y: 0), CGPoint(x: x, y: h)])
  }
  func horizontal(_ y: Double) -> GuideStroke {
    GuideStroke(kind: .composition, points: [CGPoint(x: 0, y: y), CGPoint(x: w, y: y)])
  }
  switch grid {
  case .thirds:
    return [vertical(w / 3), vertical(w * 2 / 3), horizontal(h / 3), horizontal(h * 2 / 3)]
  case .golden:
    let g = 1 / 1.618_033_988_75
    return [vertical(w * (1 - g)), vertical(w * g), horizontal(h * (1 - g)), horizontal(h * g)]
  case .center:
    return [vertical(w / 2), horizontal(h / 2)]
  case .diagonal:
    return [
      GuideStroke(kind: .composition, points: [CGPoint(x: 0, y: 0), CGPoint(x: w, y: h)]),
      GuideStroke(kind: .composition, points: [CGPoint(x: w, y: 0), CGPoint(x: 0, y: h)]),
    ]
  }
}
