import CoreGraphics
import Foundation
import simd

// 명세 5단계 「세계관 스케치」의 공개 API: 덩어리로 지은 세계, 그 안을 걷거나 도는 카메라, 저장할 상태.
// 세계 좌표는 미터다: x = 동(오른쪽), y = 위(바닥 = 0), z = 남(처음 카메라가 서는 쪽).

/// 세계 좌표의 한 점, 미터.
public struct WorldPoint: Codable, Equatable, Sendable {
  public var x: Double
  public var y: Double
  public var z: Double

  public init(x: Double, y: Double, z: Double) {
    self.x = x
    self.y = y
    self.z = z
  }

  var vector: SIMD3<Double> { SIMD3(x, y, z) }

  init(_ v: SIMD3<Double>) {
    self.init(x: v.x, y: v.y, z: v.z)
  }
}

/// 덩어리를 놓는 자리. 덩어리마다 밑면 가운데가 기준점이고, 위에서 봐서 반시계로 `yaw`만큼 돈다.
/// `tilt`는 덩어리의 가로축(x) 둘레로 앞(+z)을 드는 각도, `roll`은 앞뒤 축(z) 둘레 각도다(도).
public struct WorldPlacement: Equatable, Sendable {
  public var position: WorldPoint
  public var yaw: Double
  public var tilt: Double
  public var roll: Double

  public init(
    _ x: Double, _ y: Double, _ z: Double, yaw: Double = 0, tilt: Double = 0, roll: Double = 0
  ) {
    position = WorldPoint(x: x, y: y, z: z)
    self.yaw = yaw
    self.tilt = tilt
    self.roll = roll
  }
}

/// 덩어리 종류(명세 「기본 세계」). 크기는 미터, 덩어리 자신의 좌표(x 가로, y 위, z 앞뒤)로 적는다.
public enum WorldShapeKind: Equatable, Sendable {
  /// 바닥·언덕 판: 밑면 width × depth, 높이 height. 윗면은 가장자리에서 안으로 inset만큼 줄어든다
  /// (0이면 상자, 크면 언덕이나 처마·지붕처럼 비탈이 진다).
  case slab(width: Double, depth: Double, height: Double, insetX: Double, insetZ: Double)
  /// 상자(건물·벽).
  case box(width: Double, depth: Double, height: Double)
  /// 바닥에 깐 얇은 판(길·포석): 위에서 본 윤곽(x, z)을 thickness만큼 올린다.
  case patch(outline: [SIMD2<Double>], thickness: Double)
  /// 계단: 기준점(첫 단 앞 가운데)에서 −z 쪽으로 오른다. 계단참마다 끊어 오르고, 맨 위 단의 깊이는 top이다.
  /// 단 아래는 바닥까지 채운다.
  case stairs(
    width: Double, rise: Double, run: Double, flights: [Int], landing: Double, top: Double)
  /// 둥근 기둥.
  case pillar(radius: Double, height: Double)
  /// 원뿔·원기둥(나무·탑 층): 위 반지름이 0이면 원뿔이다.
  case cone(bottomRadius: Double, topRadius: Double, height: Double, sides: Int)
  /// 아치(문): 폭·높이·두께, 가운데 구멍의 폭과 구멍 윗부분이 둥글어지기 시작하는 높이.
  case arch(width: Double, height: Double, depth: Double, opening: Double, spring: Double)
  /// 판(지붕·벽): 얇은 판. 놓는 자리의 tilt·roll로 기울인다.
  case plate(width: Double, depth: Double, thickness: Double)
  /// 맞배지붕: 용마루가 가로(x)로 간다.
  case roof(width: Double, depth: Double, height: Double)
  /// 바위(찌그러진 다면체): 크기 안에 든 볼록한 다면체. 같은 seed면 늘 같은 모양이다.
  /// peak가 클수록 위가 뾰족해진다 — 먼 산을 같은 덩어리로 짓는다.
  case rock(width: Double, height: Double, depth: Double, seed: UInt64, peak: Double)
}

public struct WorldShape: Equatable, Sendable {
  public var kind: WorldShapeKind
  public var placement: WorldPlacement

  public init(_ kind: WorldShapeKind, at placement: WorldPlacement) {
    self.kind = kind
    self.placement = placement
  }
}

/// 카메라를 움직이는 방법(명세 「카메라」).
public enum WorldNavigation: String, CaseIterable, Codable, Sendable {
  case walk, orbit

  public var label: String {
    switch self {
    case .walk: "걷기"
    case .orbit: "돌기"
    }
  }
}

/// 세계 안의 카메라. 눈의 자리와 바라보는 방향, 렌즈를 지닌다.
public struct WorldCameraState: Codable, Equatable, Sendable {
  /// 위아래 고개 범위(명세 「걷기」).
  public static let pitchRange: ClosedRange<Double> = -80...80
  /// 화면 기울기 범위 — 돌기의 두 손가락 돌리기(4단계 손동작과 같다).
  public static let rollRange: ClosedRange<Double> = -45...45
  /// 사람 눈높이(명세 「기본 세계」).
  public static let eyeHeight = 1.6

  /// 눈의 자리, 미터.
  public var position: WorldPoint
  /// 바라보는 방향, 도. 0 = 북(−z), 90 = 서(−x)를 본다(위에서 봐서 반시계 +).
  public var yaw: Double
  /// 고개, 도. + = 올려다봄.
  public var pitch: Double
  /// 화면 기울기, 도. 시계 방향 +.
  public var roll: Double
  public var lens: Lens

  public init(
    position: WorldPoint, yaw: Double, pitch: Double = 0, roll: Double = 0, lens: Lens = .standard
  ) {
    self.position = position
    self.yaw = yaw
    self.pitch = pitch
    self.roll = roll
    self.lens = lens
  }

  /// 그릴 때 쓰는 시점(화각은 렌즈의 세로 화각).
  public var viewpoint: WorldViewpoint {
    WorldViewpoint(
      eye: position, yaw: yaw, pitch: pitch, roll: roll,
      verticalFieldOfView: lens.verticalFieldOfView)
  }
}

/// 렌더러가 그리는 시점. 렌즈를 바꾸며 옮겨 가는 동안에도 화각이 끊기지 않게 렌즈 대신 화각(도)을 지닌다.
public struct WorldViewpoint: Equatable, Sendable {
  public var eye: WorldPoint
  public var yaw: Double
  public var pitch: Double
  public var roll: Double
  public var verticalFieldOfView: Double

  public init(
    eye: WorldPoint, yaw: Double, pitch: Double, roll: Double, verticalFieldOfView: Double
  ) {
    self.eye = eye
    self.yaw = yaw
    self.pitch = pitch
    self.roll = roll
    self.verticalFieldOfView = verticalFieldOfView
  }
}

/// 이름 붙은 구도: 세계에 들어 있는 추천 구도, 또는 사용자가 「구도 저장」으로 남긴 것.
public struct WorldShot: Codable, Equatable, Identifiable, Sendable {
  public var id: String
  public var name: String
  public var camera: WorldCameraState

  public init(id: String = UUID().uuidString.lowercased(), name: String, camera: WorldCameraState) {
    self.id = id
    self.name = name
    self.camera = camera
  }
}

/// 세계관 스케치 한 장에 붙여 저장할 상태: 고른 세계, 지금 카메라, 저장한 구도. 형식은 앱 내부용이라 약속에 들지 않는다.
public struct WorldSketchState: Codable, Equatable, Sendable {
  /// 고른 기본 세계의 `World.id`. 화면에 보이는 이름은 `World.name`이다 — 이름을 고쳐도 저장한 스케치가 깨지지 않게 나눈다.
  public var world: String
  public var camera: WorldCameraState
  public var navigation: WorldNavigation
  public var savedShots: [WorldShot]

  public init(
    world: String, camera: WorldCameraState, navigation: WorldNavigation = .walk,
    savedShots: [WorldShot] = []
  ) {
    self.world = world
    self.camera = camera
    self.navigation = navigation
    self.savedShots = savedShots
  }

  /// 새 스케치는 그 세계의 첫 자리에서 걷기로 시작한다.
  public static func new(_ world: World) -> WorldSketchState {
    WorldSketchState(world: world.id, camera: world.start)
  }

  /// 저장된 세계. 앱이 그 세계를 더 이상 갖고 있지 않으면 빈 땅으로 연다.
  public var resolvedWorld: World { World.named(world) ?? World.empty }

  /// 「구도 저장」: 지금 카메라에 이름을 붙여 남긴다. 이름이 비면 「구도 N」.
  @discardableResult
  public mutating func saveShot(named name: String? = nil) -> WorldShot {
    let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let shot = WorldShot(name: trimmed.isEmpty ? defaultShotName : trimmed, camera: camera)
    savedShots.append(shot)
    return shot
  }

  public mutating func removeShot(_ id: String) {
    savedShots.removeAll { $0.id == id }
  }

  public mutating func renameShot(_ id: String, to name: String) {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, let i = savedShots.firstIndex(where: { $0.id == id }) else { return }
    savedShots[i].name = trimmed
  }

  /// 「구도 저장」에서 이름 칸에 미리 넣는 이름.
  public var defaultShotName: String {
    let numbers = savedShots.compactMap { shot -> Int? in
      guard shot.name.hasPrefix("구도 ") else { return nil }
      return Int(shot.name.dropFirst(3))
    }
    return "구도 \((numbers.max() ?? 0) + 1)"
  }
}

/// 걸어 다닐 수 있는 땅의 가장자리(위에서 본 사각형).
public struct WorldBounds: Equatable, Sendable {
  public var minX: Double
  public var maxX: Double
  public var minZ: Double
  public var maxZ: Double

  public init(minX: Double, maxX: Double, minZ: Double, maxZ: Double) {
    self.minX = minX
    self.maxX = maxX
    self.minZ = minZ
    self.maxZ = maxZ
  }

  func clamp(_ p: SIMD3<Double>) -> SIMD3<Double> {
    SIMD3(min(max(p.x, minX), maxX), p.y, min(max(p.z, minZ), maxZ))
  }
}

/// 덩어리로 지은 세계 하나. 모양 계산(면·모서리·충돌)은 만들 때 한 번 해 둔다.
public struct World: Identifiable, Sendable {
  public let id: String
  public let name: String
  public let shapes: [WorldShape]
  /// 추천 구도(명세: 세계마다 3~4개).
  public let shots: [WorldShot]
  /// 새 스케치가 여는 자리.
  public let start: WorldCameraState
  /// 눈을 올릴 수 있는 가장 높은 곳(명세 「세계 높이」), 미터.
  public let ceiling: Double
  public let bounds: WorldBounds
  /// 바닥 원근 격자의 칸, 미터(눈이 높으면 더 넓힌다).
  public let gridCell: Double
  /// 이보다 먼 선은 가장 옅다(근경·중경·원경이 읽히게), 미터.
  public let fadeDistance: Double
  /// 건물이 주로 놓인 방향(도). 소실점 원근선을 이 방향과 그에 수직인 방향으로 잡는다.
  public let principalYaw: Double
  let geometry: WorldGeometry

  public init(
    id: String, name: String, shapes: [WorldShape], shots: [WorldShot], start: WorldCameraState,
    ceiling: Double, bounds: WorldBounds, gridCell: Double, fadeDistance: Double,
    principalYaw: Double = 0
  ) {
    self.id = id
    self.name = name
    self.shapes = shapes
    self.shots = shots
    self.start = start
    self.ceiling = ceiling
    self.bounds = bounds
    self.gridCell = gridCell
    self.fadeDistance = fadeDistance
    self.principalYaw = principalYaw
    geometry = WorldGeometry(shapes)
  }

  /// 실시간 보기용 삼각형(정점마다 위치·법선·덩어리 번호).
  public var renderMesh: WorldRenderMesh { geometry.renderMesh }

  public static func named(_ id: String) -> World? { builtIn.first { $0.id == id } }
}

/// GPU에 그대로 올리는 삼각형 묶음. 정점마다 실수 8개: 위치 x y z, 덩어리 번호(1부터, 바닥이 0), 법선 x y z, 0.
public struct WorldRenderMesh: Sendable {
  public static let floatsPerVertex = 8
  public let vertices: [Float]
  public let indices: [UInt32]
}
