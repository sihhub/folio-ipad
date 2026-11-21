import CoreGraphics
import Foundation

/// 미술 설정(옛 이름 세계관 스케치) 하나(명세 「서재와 책」): 건물·거리·방·자연 같은 장소를 그리는 자유 캔버스. 형식은 앱 내부용이라
/// 약속에 들지 않는다. 이름만 바뀌어 타입·폴더(`Worlds/`)는 그대로다.
public struct WorldDocument: Codable, Equatable, Identifiable, LayeredDocument {
  /// 앱 안 폴더 이름. 사용자가 고치는 이름(`name`)과 나눠, 이름을 바꿔도 폴더는 그대로 둔다.
  public var id: String
  public var name: String
  /// 만들 때 고르고 바꾸지 않는다 — 레이어 크기가 여기에 묶여 있다.
  public var aspect: FrameAspect
  /// 가이드는 구도선만 깐다.
  public var composition: CompositionGrid
  public var layers: [LayerInfo]
  public var activeLayerID: UUID
  public var guideVisible: Bool
  public var guideOpacity: Double
  /// 3D 덩어리 세계와 카메라·저장한 구도(명세 5단계). nil이면 아직 3D로 구도를 잡지 않은 문서(이 칸이 생기기 전 문서,
  /// 참고 그림에서 시작한 문서)다 — 가이드에 3D 선을 깔지 않고, 구도 상태로 들어가면 빈 땅에서 시작한다.
  /// 다른 가이드(참고 구도 등)와 함께 있을 수 있게 따로 둔다.
  public var blockWorld: WorldSketchState?
  /// 구도 잡기 · 그리기. nil이면 그리기 — 이 칸이 생기기 전 문서는 이미 그 위에 그리던 것이라서.
  public var mode: SceneMode?
  /// 참고 그림에서 읽어 온 구도(명세 6단계 「이 구도로 시작하기」). 없던 문서는 nil로 읽힌다.
  public var reference: ReferenceGuide?
  /// 참고 그림 밑깔림 레이어.
  public var underlay: ReferenceUnderlay?
  /// 2D 원근 격자(명세 5단계 「원근 격자」). 3D 세계로 구도를 잡지 않은 문서에만 깐다 — nil이면 처음 격자.
  public var perspective: PerspectiveGrid?
  /// 좌우 대칭 축의 x(캔버스 px, 명세 10단계 「좌우 대칭」). 축 위쪽 손잡이로 옮긴다. 없던 문서는 nil — 캔버스 가운데다.
  public var mirrorX: Double?
  /// 「이 그림으로 그리기」로 만든 따라 그리기 문서(명세 9단계)면 true — 3D 세계·카메라·원근 격자 없이 그리기만 한다.
  /// 없던 문서는 nil(구도가 있다).
  public var tracing: Bool?
  public var pictureView: PictureView?

  public init(
    id: String, name: String, aspect: FrameAspect, composition: CompositionGrid = .thirds,
    layers: [LayerInfo], activeLayerID: UUID, guideVisible: Bool = true, guideOpacity: Double = 1,
    blockWorld: WorldSketchState? = nil, mode: SceneMode? = nil
  ) {
    self.id = id
    self.name = name
    self.aspect = aspect
    self.composition = composition
    self.layers = layers
    self.activeLayerID = activeLayerID
    self.guideVisible = guideVisible
    self.guideOpacity = guideOpacity
    self.blockWorld = blockWorld
    self.mode = mode
  }

  /// 기본 세계를 고르면 그 세계의 첫 자리에서 구도 잡기로 연다. 고르지 않으면(참고 그림에서 시작) 3D 없이 그리기로 연다.
  public static func new(name: String, aspect: FrameAspect = .wide, world: World? = nil)
    -> WorldDocument
  {
    let first = LayerInfo(name: "레이어 1")
    return WorldDocument(
      id: SceneDocument.makeID(), name: name, aspect: aspect, layers: [first],
      activeLayerID: first.id, blockWorld: world.map(WorldSketchState.new),
      mode: world == nil ? nil : .framing)
  }

  /// 구도 상태에서 쓰는 3D 상태 — 아직 없으면 빈 땅의 첫 자리.
  public var resolvedBlockWorld: WorldSketchState { blockWorld ?? .new(.empty) }

  /// 따라 그리기 문서는 구도 상태가 없다.
  public var isFraming: Bool { mode == .framing && !isTracing }

  /// 구도 없이 그리기만 하는 따라 그리기 문서인지.
  public var isTracing: Bool { tracing == true }

  public var canvasSize: (width: Int, height: Int) { aspect.canvasSize }

  /// 폴더 이름 규칙은 장면과 같다.
  public static func isValidID(_ id: String) -> Bool { SceneDocument.isValidID(id) }

  /// 「미술 N」에서 지금 있는 가장 큰 N 다음 번호. 탭 이름을 바꾸기 전에 만든 「세계관 N」도 센다 — 번호가 처음으로 돌아가 보이지 않게.
  public static func defaultName(existing names: [String]) -> String {
    let numbers = names.compactMap { name -> Int? in
      for prefix in ["미술 ", "세계관 "] where name.hasPrefix(prefix) {
        return Int(name.dropFirst(prefix.count))
      }
      return nil
    }
    return "미술 \((numbers.max() ?? 0) + 1)"
  }
}

/// 세계관 스케치의 가이드: 고른 구도선만. 장면 가이드와 같은 모양으로 돌려줘 같은 그리기 코드로 깐다.
public func worldGuide(_ world: WorldDocument) -> SceneGuide {
  let (w, h) = world.canvasSize
  let size = CGSize(width: w, height: h)
  return SceneGuide(canvasSize: size, strokes: compositionStrokes(world.composition, size: size))
}
