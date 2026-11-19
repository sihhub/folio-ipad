import CoreGraphics
import Foundation
import simd

// 명세 6단계 「포즈 라이브러리」의 공개 API: 포즈 40개의 분류·행동선·무게·대표 앵글, 카드의 6가지 앵글, 「이 자세로 시작하기」가 여는
// 시작 카메라. 포즈 자체(뼈 회전)는 분류별 파일(`PoseBasic` 등)에 있다. 수치는 그리기 보조라 약속에 들지 않는다.

/// 포즈의 분류(명세 표의 네 갈래).
public enum MotionCategory: String, CaseIterable, Sendable, Identifiable {
  case basic, fight, daily, emotion

  public var id: Self { self }

  public var label: String {
    switch self {
    case .basic: "기본"
    case .fight: "싸움"
    case .daily: "일상"
    case .emotion: "감정"
    }
  }

  /// 그 분류의 포즈(명세 표 순서).
  public var motions: [Motion] { Motion.allCases.filter { $0.category == self } }
}

/// 카드에서 넘겨 보는 6가지 앵글(명세 「포즈마다 6가지 앵글」). 로우·하이는 빠른 구도 규칙(위로 20° · 아래로 30°)을 3/4에서 쓴다.
public enum PoseAngle: String, CaseIterable, Sendable, Identifiable {
  case front, threeQuarter, side, backThreeQuarter, low, high

  public var id: Self { self }

  public var label: String {
    switch self {
    case .front: "정면"
    case .threeQuarter: "3/4"
    case .side: "옆"
    case .backThreeQuarter: "뒤 3/4"
    case .low: "로우 앵글"
    case .high: "하이 앵글"
    }
  }

  /// 몸(골반)이 카메라를 보는 방향에서 더 돈 각도(도). 빠른 구도 메뉴의 「3/4」와 같은 45°를 쓴다.
  var turn: Double {
    switch self {
    case .front: 0
    case .threeQuarter: 45
    case .side: 90
    case .backThreeQuarter: 135
    case .low, .high: 30
    }
  }

  /// 카드 카메라의 높이각(도). 로우·하이는 빠른 구도 메뉴와 같은 값이다.
  var pitch: Double {
    switch self {
    case .low: 20
    case .high: -30
    default: 0
    }
  }

  var cameraAngle: CameraAngle {
    switch self {
    case .low: .low
    case .high: .high
    default: .eye
    }
  }
}

/// 시작 카메라가 따르는 장면 용도(명세 「장면 용도별 조합」 표의 열한 줄).
public enum SceneUse: String, CaseIterable, Sendable {
  case heroEntrance, villainEntrance, punchImpact, takingHit, jump, fall, run, dialogue
  case emotionCloseUp, defeat, turmoil

  public var label: String {
    switch self {
    case .heroEntrance: "주인공 등장·승리"
    case .villainEntrance: "악역·보스 등장"
    case .punchImpact: "펀치 임팩트"
    case .takingHit: "맞는 쪽·밀려남"
    case .jump: "점프"
    case .fall: "낙하"
    case .run: "달리기"
    case .dialogue: "대화"
    case .emotionCloseUp: "감정 클로즈업"
    case .defeat: "패배·고독"
    case .turmoil: "동요·배신"
    }
  }
}

/// 포즈 카드의 시작 카메라 — 새 메뉴가 아니라 기존 샷·높이각·렌즈·더치·방향 값이다.
public struct StartCamera: Equatable, Sendable {
  public let use: SceneUse
  public let shot: ShotSize
  /// 높이각(도). + = 아래에서 올려다봄.
  public let pitch: Double
  public let lens: Lens
  /// 더치(도, 시계 방향 +).
  public let roll: Double
  /// 방향(도). 0 = 마네킹이 카메라를 봄, 90 = 화면 왼쪽을 봄.
  public let direction: Double
  /// 전신을 멀리서 — 샷 범위에 맞춘 거리보다 이만큼 멀다(1 = 맞춘 거리).
  public let distanceScale: Double

  init(
    _ use: SceneUse, _ shot: ShotSize, pitch: Double, _ lens: Lens, roll: Double = 0,
    direction: Double, far: Bool = false
  ) {
    self.use = use
    self.shot = shot
    self.pitch = pitch
    self.lens = lens
    self.roll = roll
    self.direction = direction
    distanceScale = far ? Self.farScale : 1
  }

  /// 「전신(멀리)」의 거리 배수 — 프레임 높이의 절반쯤에 몸이 들어오게.
  public static let farScale = 1.8

  /// 빠른 구도 메뉴에 남길 앵글(높이각의 부호).
  public var angle: CameraAngle { pitch > 0 ? .low : pitch < 0 ? .high : .eye }
}

extension Motion {
  public var category: MotionCategory {
    switch self {
    case .attention, .stand, .handsOnHips, .walk, .run, .runPassing, .runFlight, .jumpReady,
      .takeoff, .jump, .heroLanding:
      .basic
    case .fightingStance, .punchWindup, .straightPunch, .energyCharge, .frontKick, .sideKick,
      .roundhouseKick, .swordMiddle, .swordHigh, .swordShoulder, .headStrike, .swing, .thrust,
      .highGuard, .overheadBlock:
      .fight
    case .sit, .hugKnees, .squat, .leanOnWall, .crossArms, .wave, .lookBack, .point: .daily
    case .joy, .despair, .surprise, .think, .anger, .shy: .emotion
    }
  }

  /// 행동선(명세 「C·S·I」).
  public var lineOfAction: String {
    switch self {
    case .attention: "I"
    case .stand: "S"
    case .handsOnHips: "I"
    case .walk: "약한 C"
    case .run: "앞으로 기운 I"
    case .runPassing: "C"
    case .runFlight: "S"
    case .jumpReady: "C(찌그러짐)"
    case .takeoff: "I(늘어남)"
    case .jump: "S"
    case .heroLanding: "C(찌그러짐)"
    case .fightingStance: "약한 C"
    case .punchWindup: "강한 S(비틂)"
    case .straightPunch: "I(팔이 행동선을 이음)"
    case .energyCharge: "C"
    case .frontKick: "뒤로 C"
    case .sideKick: "Y"
    case .roundhouseKick: "수평 호"
    case .swordMiddle: "I"
    case .swordHigh: "위로 I"
    case .swordShoulder: "S"
    case .headStrike: "앞으로 I"
    case .swing: "사선 S"
    case .thrust: "I"
    case .highGuard: "I"
    case .overheadBlock: "C"
    case .sit: "C"
    case .hugKnees: "닫힌 C"
    case .squat: "C"
    case .leanOnWall: "사선 C"
    case .crossArms: "약한 S"
    case .wave: "S"
    case .lookBack: "비튼 S"
    case .point: "I(팔이 행동선을 이음)"
    case .joy: "위로 S"
    case .despair: "처진 C"
    case .surprise: "뒤로 C"
    case .think: "C"
    case .anger: "앞으로 I"
    case .shy: "닫힌 C"
    }
  }

  /// 무게가 실린 곳.
  public var weight: String {
    switch self {
    case .attention: "두 발 50/50"
    case .stand: "한 발"
    case .handsOnHips: "두 발 넓게"
    case .walk: "앞발 뒤꿈치 · 뒷발 발끝"
    case .run: "앞발"
    case .runPassing: "골반 아래 굽힌 디딤발"
    case .runFlight: "공중"
    case .jumpReady: "발볼"
    case .takeoff: "발끝"
    case .jump: "공중"
    case .heroLanding: "앞다리"
    case .fightingStance: "50/50, 발볼"
    case .punchWindup: "뒷다리"
    case .straightPunch: "앞다리"
    case .energyCharge: "넓고 낮은 스탠스"
    case .frontKick: "디딤발 살짝 굽힘"
    case .sideKick: "디딤발"
    case .roundhouseKick: "디딤발 볼"
    case .swordMiddle: "오른발 앞, 왼 뒤꿈치 듦"
    case .swordHigh: "왼발 앞"
    case .swordShoulder: "왼발 앞"
    case .headStrike: "앞발 디딤"
    case .swing: "두 발 사이"
    case .thrust: "앞다리 런지"
    case .highGuard: "50/50"
    case .overheadBlock: "넓고 낮게"
    case .sit: "한쪽 엉덩이"
    case .hugKnees: "엉덩이"
    case .squat: "발바닥"
    case .leanOnWall: "등·어깨 + 한 발"
    case .crossArms: "한 발"
    case .wave: "한 발"
    case .lookBack: "앞발"
    case .point: "앞발"
    case .joy: "두 발"
    case .despair: "무릎·손"
    case .surprise: "뒷발"
    case .think: "한 발"
    case .anger: "넓은 스탠스"
    case .shy: "한 발"
    }
  }

  /// 카드 갤러리의 첫 장으로 쓸 앵글.
  public var representativeAngle: PoseAngle {
    switch self {
    case .attention, .straightPunch, .highGuard, .crossArms, .wave, .surprise: .front
    case .walk, .runPassing, .runFlight, .frontKick, .sideKick, .headStrike, .thrust: .side
    case .handsOnHips, .takeoff, .jump, .heroLanding, .swordHigh, .overheadBlock, .joy, .anger:
      .low
    case .lookBack: .backThreeQuarter
    case .despair, .shy: .high
    default: .threeQuarter
    }
  }

  /// 몸(골반)이 카메라를 보는 방향 값(도). 뒤돌아보기만 얼굴이 방향 값을 보고 몸은 돌아서 있다 — 장면에서 방향 0°가
  /// 「어깨 너머로 카메라를 돌아보는」 구도가 되게. 앵글은 몸을 기준으로 잰다.
  var bodyDirection: Double {
    self == .lookBack ? 245 : 0
  }

  /// 「이 자세로 시작하기」가 여는 카메라(명세 「장면 용도별 조합」).
  public var startCamera: StartCamera {
    switch self {
    case .attention: StartCamera(.heroEntrance, .full, pitch: 20, .standard, direction: 30)
    case .stand: StartCamera(.heroEntrance, .full, pitch: 20, .standard, direction: 30)
    case .handsOnHips: StartCamera(.heroEntrance, .full, pitch: 20, .wide, direction: 30)
    case .walk: StartCamera(.run, .full, pitch: 0, .wide, direction: 70)
    case .run: StartCamera(.run, .full, pitch: 10, .wide, direction: 70)
    case .runPassing: StartCamera(.run, .knee, pitch: 0, .wide, direction: 90)
    case .runFlight: StartCamera(.fall, .full, pitch: -45, .wide, direction: 60, far: true)
    case .jumpReady: StartCamera(.jump, .full, pitch: 20, .wide, direction: 30)
    case .takeoff: StartCamera(.jump, .full, pitch: 20, .wide, direction: 30)
    case .jump: StartCamera(.jump, .full, pitch: 20, .wide, direction: 30)
    case .heroLanding: StartCamera(.heroEntrance, .full, pitch: 20, .wide, direction: 30)
    case .fightingStance: StartCamera(.heroEntrance, .knee, pitch: 20, .standard, direction: 30)
    case .punchWindup: StartCamera(.punchImpact, .knee, pitch: 20, .wide, direction: 0)
    case .straightPunch:
      StartCamera(.punchImpact, .waist, pitch: 20, .wide, roll: 15, direction: 0)
    case .energyCharge: StartCamera(.heroEntrance, .full, pitch: 20, .wide, direction: 30)
    case .frontKick: StartCamera(.punchImpact, .knee, pitch: 20, .wide, direction: 0)
    case .sideKick: StartCamera(.run, .full, pitch: 0, .wide, direction: 90)
    case .roundhouseKick: StartCamera(.jump, .full, pitch: 20, .wide, direction: 30)
    case .swordMiddle: StartCamera(.heroEntrance, .knee, pitch: 20, .standard, direction: 30)
    case .swordHigh:
      StartCamera(.villainEntrance, .full, pitch: 40, .wide, roll: 15, direction: 30)
    case .swordShoulder: StartCamera(.heroEntrance, .full, pitch: 20, .standard, direction: 30)
    case .headStrike: StartCamera(.punchImpact, .knee, pitch: 20, .wide, direction: 0)
    case .swing: StartCamera(.jump, .full, pitch: 20, .wide, direction: 30)
    case .thrust: StartCamera(.punchImpact, .knee, pitch: 20, .wide, direction: 0)
    case .highGuard: StartCamera(.takingHit, .knee, pitch: -30, .standard, direction: 330)
    case .overheadBlock: StartCamera(.takingHit, .full, pitch: 0, .standard, direction: 330)
    case .sit: StartCamera(.dialogue, .waist, pitch: 0, .standard, direction: 30)
    case .hugKnees: StartCamera(.defeat, .full, pitch: -45, .standard, direction: 30, far: true)
    case .squat: StartCamera(.dialogue, .waist, pitch: 0, .standard, direction: 30)
    case .leanOnWall: StartCamera(.dialogue, .waist, pitch: 0, .standard, direction: 30)
    case .crossArms: StartCamera(.dialogue, .bust, pitch: 0, .standard, direction: 30)
    case .wave: StartCamera(.dialogue, .waist, pitch: 0, .standard, direction: 30)
    case .lookBack: StartCamera(.dialogue, .bust, pitch: 0, .standard, direction: 30)
    case .point: StartCamera(.dialogue, .bust, pitch: 0, .standard, direction: 30)
    case .joy: StartCamera(.heroEntrance, .knee, pitch: 20, .standard, direction: 30)
    case .despair: StartCamera(.defeat, .full, pitch: -45, .standard, direction: 60, far: true)
    case .surprise: StartCamera(.turmoil, .bust, pitch: 0, .standard, roll: 25, direction: 20)
    case .think: StartCamera(.emotionCloseUp, .face, pitch: 0, .telephoto, direction: 20)
    case .anger: StartCamera(.villainEntrance, .full, pitch: 40, .wide, roll: 15, direction: 15)
    case .shy: StartCamera(.defeat, .full, pitch: -45, .standard, direction: 30, far: true)
    }
  }
}

extension SceneSettings {
  /// 「이 자세로 시작하기」 — 그 포즈와 시작 카메라로 여는 새 장면의 설정. 빠른 구도 메뉴에는 시작 카메라의 샷·방향과
  /// 높이각 부호에 맞는 앵글이 남는다. 카메라는 고른 캐릭터의 비율로 맞춘다.
  public static func starting(
    _ motion: Motion, aspect: FrameAspect = .wide, proportions: ProportionSet
  ) -> SceneSettings {
    let start = motion.startCamera
    var settings = SceneSettings(
      aspect: aspect, motion: motion, shot: start.shot, angle: start.angle,
      direction: start.direction, roll: start.roll)
    let (w, h) = aspect.canvasSize
    let size = CGSize(width: w, height: h)
    let body = Skeleton(proportions: proportions).pose(motion)
    var camera = SceneCameraState.quick(
      shot: start.shot, pitch: .degrees(start.pitch), direction: start.direction, lens: start.lens,
      roll: start.roll, body: body, size: size)
    camera.distance *= start.distanceScale
    // 전신이면 몸 전체가, 그보다 좁은 샷이면 머리가 프레임 안에 남게 한다 — 큰 머리(낮은 등신)나 세로 화면, 센 더치에서
    // 리드 룸 자리에 둔 몸의 머리가 옆으로 넘칠 수 있다. 바라보는 점은 그대로 두고 멀어지기만 한다.
    if start.shot == .full {
      camera = camera.fitting(
        body, size: size, margin: 0.04, centerX: false, centerY: true, tighten: false)
    } else {
      camera = camera.fitting(
        { SceneCameraState.headOutline(body, $0) }, size: size, margin: 0.01, centerX: false,
        centerY: false, tighten: false)
    }
    settings.camera = camera
    return settings
  }

  /// 포즈 라이브러리 카드의 한 앵글: 전신 빠른 구도(표준 렌즈)에서 몸 전체가 프레임 가운데 들어오게 맞춘다.
  /// 라이브러리 썸네일은 보통 체형 7등신(`ProportionSet.library`)으로 그린다.
  public static func library(
    _ motion: Motion, angle: PoseAngle, aspect: FrameAspect, proportions: ProportionSet = .library
  ) -> SceneSettings {
    var settings = SceneSettings(
      aspect: aspect, motion: motion, shot: .full, angle: angle.cameraAngle,
      direction: normalizedDegrees(motion.bodyDirection + angle.turn))
    let (w, h) = aspect.canvasSize
    let size = CGSize(width: w, height: h)
    let body = Skeleton(proportions: proportions).pose(motion)
    // 빠른 구도는 카메라 높이를 머리 끝에 묶어서, 머리가 낮은 자세(무릎 꿇기)는 하이 앵글이 몸 바로 위에서 내려다보게 된다.
    // 카드는 포즈끼리 견줘 보는 것이라 몸 가운데를 광축에 두고 앵글마다 같은 높이각으로 둘레를 돈다.
    var points = Bone.allCases.map(body.joint) + [body.headTop]
    for side in Side.allCases { points += [body.handTip(side), body.toe(side)] }
    let low = points.reduce(points[0]) { simd_min($0, $1) }
    let high = points.reduce(points[0]) { simd_max($0, $1) }
    let middle = (low + high) / 2
    let camera = SceneCameraState(
      direction: settings.direction, pitch: angle.pitch, distance: proportions.heads * 2,
      target: ScenePoint(x: middle.x, y: middle.y, z: middle.z), frame: CGPoint(x: 0.5, y: 0.5))
    var fitted = camera.fitting(
      body, size: size, margin: 0.07, centerX: true, centerY: true, tighten: true)
    // 몸이 작게 웅크린 포즈에 바짝 다가가면 원근이 너무 세져 서 있는 포즈와 견줄 수 없다 — 키에 묶은 거리보다 가까이 가지 않는다.
    fitted.distance = max(fitted.distance, proportions.heads * Self.libraryDistance)
    settings.camera = fitted
    return settings
  }
}

extension SceneSettings {
  /// 카드 카메라가 가장 가까이 가는 거리(키의 배수). 서 있는 전신이 표준 렌즈로 프레임에 꽉 차는 거리의 4/5쯤이다.
  static let libraryDistance = 1.45
}

extension ProportionSet {
  /// 포즈 라이브러리 썸네일의 마네킹(명세: 보통 체형 7등신).
  public static var library: ProportionSet { .defaults(heads: 7) }
}
