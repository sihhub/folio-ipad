import CoreGraphics
import Foundation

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

public enum Motion: String, CaseIterable, Codable, Sendable {
  case stand, walk, run, jump, sit, swing, lookBack, point

  public var label: String {
    switch self {
    case .stand: "서기"
    case .walk: "걷기"
    case .run: "달리기"
    case .jump: "점프"
    case .sit: "앉기"
    case .swing: "휘두르기"
    case .lookBack: "돌아보기"
    case .point: "가리키기"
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

public struct SceneSettings: Codable, Equatable, Sendable {
  public static let dutchRange: ClosedRange<Double> = -20...20

  public var aspect: FrameAspect
  public var motion: Motion
  public var shot: ShotSize
  public var angle: CameraAngle
  /// 화면 기울기(더치 앵글), 도. 양수면 시계 방향.
  public var dutch: Double
  /// 마네킹이 세로축으로 돈 각도, 도. 0 = 카메라를 봄, 90 = 화면 왼쪽을 봄(설정화의 옆 칸과 같은 방향).
  public var yaw: Double
  public var composition: CompositionGrid
  public var showsFloor: Bool

  public init(
    aspect: FrameAspect = .wide, motion: Motion = .stand, shot: ShotSize = .full,
    angle: CameraAngle = .eye, dutch: Double = 0, yaw: Double = 30,
    composition: CompositionGrid = .thirds, showsFloor: Bool = true
  ) {
    self.aspect = aspect
    self.motion = motion
    self.shot = shot
    self.angle = angle
    self.dutch = dutch
    self.yaw = yaw
    self.composition = composition
    self.showsFloor = showsFloor
  }
}

/// 구도 가이드 한 획. 좌표는 장면 캔버스 px(왼쪽 위가 0, 아래로 +).
public struct GuideStroke: Equatable, Sendable {
  public enum Kind: Sendable, Equatable {
    case composition, horizon, floor, actionLine, head, faceCross, torso, limb, joint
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
  let body = Skeleton(proportions: proportions).pose(settings.motion).turned(yaw: settings.yaw)
  let camera = SceneCamera.framing(body, settings: settings, size: size)
  // 프레임 밖으로 조금 넘친 선은 남겨 가장자리에서 선이 뚝 끊겨 보이지 않게 하고, 그보다 먼 것은 버린다.
  let margin = max(size.width, size.height) * 0.1
  let clip = CGRect(origin: .zero, size: size).insetBy(dx: -margin, dy: -margin)

  var strokes = compositionStrokes(settings.composition, size: size)
  strokes += horizonStrokes(camera, size: size)
  if settings.showsFloor {
    strokes += floorStrokes(body, camera: camera, clip: clip)
  }
  strokes +=
    MannequinDrawing(
      body: body, support: preset(settings.motion).support, camera: camera, clip: clip
    ).strokes
  return SceneGuide(canvasSize: size, strokes: strokes)
}

/// 지평선은 프레임 안에 걸칠 때만 긋는다(하이 앵글이면 위로 벗어나기 쉽다).
func horizonStrokes(_ camera: SceneCamera, size: CGSize) -> [GuideStroke] {
  let (a, b) = camera.horizon
  guard let (t0, t1) = rectInterval(a, b, CGRect(origin: .zero, size: size)), t1 > t0 else {
    return []
  }
  return [GuideStroke(kind: .horizon, points: [lerp2(a, b, t0), lerp2(a, b, t1)])]
}

/// 발밑 바닥 격자. 카메라 축에 맞춰 깔아서 앞뒤로 가는 선이 지평선 위 한 소실점으로 모인다.
func floorStrokes(_ body: PosedBody, camera: SceneCamera, clip: CGRect) -> [GuideStroke] {
  let feet = (body.joint(.leftFoot) + body.joint(.rightFoot)) / 2
  // 칸 크기를 키에 묶어 등신이 달라도 몸에 견준 격자 밀도가 같다.
  let cell = body.skeleton.lines.heads / 6
  let (across, back, front) = (10, 12, 6)
  var strokes: [GuideStroke] = []
  for i in -across...across {
    let x = feet.x + Double(i) * cell
    strokes += camera.strokes(
      [Vec3(x, 0, feet.z - Double(back) * cell), Vec3(x, 0, feet.z + Double(front) * cell)],
      kind: .floor, clip: clip)
  }
  for j in -back...front {
    let z = feet.z + Double(j) * cell
    strokes += camera.strokes(
      [Vec3(feet.x - Double(across) * cell, 0, z), Vec3(feet.x + Double(across) * cell, 0, z)],
      kind: .floor, clip: clip)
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
