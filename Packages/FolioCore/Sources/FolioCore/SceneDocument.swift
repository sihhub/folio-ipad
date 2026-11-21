import Foundation

/// 레이어를 쌓아 그리는 작업 문서(설정화·장면). 앱이 지금 열린 쪽이 어느 것이든 같은 조작을 쓰게 묶는다.
public protocol LayeredDocument: Sendable {
  /// 아래 → 위 순서.
  var layers: [LayerInfo] { get set }
  var activeLayerID: UUID { get set }
  var guideVisible: Bool { get set }
  var guideOpacity: Double { get set }
  /// 마지막 세 가지 보기(명세 9단계 「그림 레이어와 세 가지 보기」). nil이면 고친 그림.
  var pictureView: PictureView? { get set }

  var activeIndex: Int? { get }
  @discardableResult mutating func addLayer() -> LayerInfo
  @discardableResult mutating func removeLayer(_ id: UUID) -> Bool
  mutating func moveLayer(_ id: UUID, by offset: Int)
}

// 설정화(CharacterDocument)는 같은 조작을 이미 갖고 있어 그것을 그대로 쓰고, 장면은 아래 기본 구현을 쓴다.
extension LayeredDocument {
  public var activeIndex: Int? { layers.firstIndex { $0.id == activeLayerID } }

  @discardableResult
  public mutating func addLayer() -> LayerInfo {
    let numbers = layers.compactMap { Int($0.name.replacingOccurrences(of: "레이어 ", with: "")) }
    let layer = LayerInfo(name: "레이어 \((numbers.max() ?? 0) + 1)")
    layers.insert(layer, at: (activeIndex ?? layers.count - 1) + 1)
    activeLayerID = layer.id
    return layer
  }

  /// 마지막 한 장은 지우지 않는다 — 그릴 곳이 없어지므로.
  @discardableResult
  public mutating func removeLayer(_ id: UUID) -> Bool {
    guard layers.count > 1, let index = layers.firstIndex(where: { $0.id == id }) else {
      return false
    }
    layers.remove(at: index)
    if activeLayerID == id { activeLayerID = layers[max(0, index - 1)].id }
    return true
  }

  public mutating func moveLayer(_ id: UUID, by offset: Int) {
    guard let index = layers.firstIndex(where: { $0.id == id }) else { return }
    let target = min(max(index + offset, 0), layers.count - 1)
    guard target != index else { return }
    layers.insert(layers.remove(at: index), at: target)
  }
}

extension CharacterDocument: LayeredDocument {}

/// 장면 스케치 하나(명세 4단계 「장면」). 캐릭터와 떨어져 `Stories/<id>/`에 있고, 마네킹 비율을 스스로 지닌다.
/// 형식은 앱 내부용이라 약속에 들지 않는다.
public struct SceneDocument: Codable, Equatable, Identifiable, LayeredDocument {
  /// 앱 안 폴더 이름. 사용자가 고치는 이름(`name`)과 나눠, 이름을 바꿔도 폴더는 그대로 둔다.
  public var id: String
  public var name: String
  /// 마네킹 비율(등신·체형·과장·고친 값). 캐릭터를 고쳐도 장면이 바뀌지 않게 값으로 지닌다.
  public var proportions: ProportionSet
  public var settings: SceneSettings
  /// 구도 잡기 · 그리기.
  public var mode: SceneMode
  public var layers: [LayerInfo]
  public var activeLayerID: UUID
  public var guideVisible: Bool
  public var guideOpacity: Double
  /// 참고 그림 밑깔림 레이어(명세 6단계). 없던 문서는 nil로 읽힌다.
  public var underlay: ReferenceUnderlay?
  /// 좌우 대칭 축의 x(캔버스 px, 명세 10단계 「좌우 대칭」). 없던 문서는 nil — 캔버스 가운데다.
  public var mirrorX: Double?
  /// 「이 그림으로 그리기」로 만든 따라 그리기 문서(명세 9단계)면 true — 구도(카메라·마네킹) 없이 그리기만 한다.
  /// 없던 문서는 nil(구도가 있다).
  public var tracing: Bool?
  public var pictureView: PictureView?

  public init(
    id: String, name: String, proportions: ProportionSet = .defaults(heads: Format.headsDefault),
    settings: SceneSettings, mode: SceneMode = .framing, layers: [LayerInfo],
    activeLayerID: UUID, guideVisible: Bool = true, guideOpacity: Double = 1
  ) {
    self.id = id
    self.name = name
    self.proportions = proportions
    self.settings = settings
    self.mode = mode
    self.layers = layers
    self.activeLayerID = activeLayerID
    self.guideVisible = guideVisible
    self.guideOpacity = guideOpacity
  }

  enum CodingKeys: String, CodingKey {
    case id, name, proportions, settings, mode, layers, activeLayerID, guideVisible, guideOpacity
    case underlay, mirrorX, tracing, pictureView
  }

  /// 캐릭터에 딸려 있던 옛 장면에는 `proportions`가 없다(대신 `characterID`가 있었다) — 0단계 기본값으로 읽는다.
  /// 옛 장면은 처음 실행할 때 그 캐릭터의 비율을 넣어 옮기므로(`LibraryFolder.moveCharacterScenes`), 여기 기본값은
  /// 그 캐릭터 문서마저 읽지 못했을 때만 쓰인다.
  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    name = try c.decode(String.self, forKey: .name)
    proportions =
      try c.decodeIfPresent(ProportionSet.self, forKey: .proportions)
      ?? .defaults(heads: Format.headsDefault)
    settings = try c.decode(SceneSettings.self, forKey: .settings)
    // 상태가 들어오기 전 장면은 이미 그 구도 위에 그리던 것이라 그리기로 연다(명세 「구도 잡기와 그리기」).
    mode = try c.decodeIfPresent(SceneMode.self, forKey: .mode) ?? .drawing
    layers = try c.decode([LayerInfo].self, forKey: .layers)
    activeLayerID = try c.decode(UUID.self, forKey: .activeLayerID)
    guideVisible = try c.decode(Bool.self, forKey: .guideVisible)
    guideOpacity = try c.decode(Double.self, forKey: .guideOpacity)
    underlay = try c.decodeIfPresent(ReferenceUnderlay.self, forKey: .underlay)
    mirrorX = try c.decodeIfPresent(Double.self, forKey: .mirrorX)
    tracing = try c.decodeIfPresent(Bool.self, forKey: .tracing)
    pictureView = try? c.decodeIfPresent(PictureView.self, forKey: .pictureView)
  }

  /// 구도 없이 그리기만 하는 따라 그리기 문서인지.
  public var isTracing: Bool { tracing == true }

  /// 새 장면은 구도 잡기로 열린다. 비율은 주지 않으면 0단계 기본값이다.
  public static func new(
    name: String, aspect: FrameAspect = .wide,
    proportions: ProportionSet = .defaults(heads: Format.headsDefault)
  ) -> SceneDocument {
    let first = LayerInfo(name: "레이어 1")
    return SceneDocument(
      id: makeID(), name: name, proportions: proportions, settings: SceneSettings(aspect: aspect),
      mode: .framing, layers: [first], activeLayerID: first.id)
  }

  /// 몸(「몸 ▾」)을 바꾼다. 마네킹 크기가 바뀌므로 카메라도 따라간다: 손대지 않은 빠른 구도면 새 몸에 다시 맞추고,
  /// 손으로 잡은 카메라는 키가 바뀐 만큼 거리와 바라보는 점을 늘이고 줄인다 — 등신을 바꿔도 마네킹이 프레임에 같은
  /// 크기로 남고, 손으로 찾은 각도·프레임 안 위치·기울기는 그대로다.
  public mutating func setProportions(_ new: ProportionSet) {
    let old = proportions
    guard new != old else { return }
    let quick = settings.cameraIsQuick(proportions: old)
    proportions = new
    guard var camera = settings.camera else { return }
    if quick {
      settings.camera = settings.quickCamera(lens: camera.lens, proportions: new)
      return
    }
    let ratio = new.heads / old.heads
    camera.distance *= ratio
    camera.target = ScenePoint(
      x: camera.target.x * ratio, y: camera.target.y * ratio, z: camera.target.z * ratio)
    settings.camera = CameraControl(settings: settings, proportions: new).limitDistance(camera)
  }

  /// 카메라 값이 없으면(처음 여는 새 장면, 카메라 값이 들어오기 전 장면) 저장된 샷·앵글·방향·기울기로 빠른 구도를 만들어
  /// 넣는다. 손동작은 늘 정해진 카메라 값에서 시작해야 해서, 장면을 열 때 한 번 부른다. 바꿨으면 true.
  @discardableResult
  public mutating func fillCamera() -> Bool {
    guard settings.camera == nil else { return false }
    settings.camera = settings.resolvedCamera(proportions: proportions)
    return true
  }

  /// 화면 비율은 만들 때 정하면 바꾸지 않으므로 캔버스 크기도 문서 내내 같다.
  public var canvasSize: (width: Int, height: Int) { settings.aspect.canvasSize }

  public static func makeID() -> String { UUID().uuidString.lowercased() }

  /// 폴더 이름으로 쓰이므로 영문·숫자·`-`·`_`만 받는다 — 경로를 벗어나는 이름(`..`, `/`)을 막는다.
  public static func isValidID(_ id: String) -> Bool {
    let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
      .union(CharacterSet(charactersIn: "0123456789-_"))
    return (1...64).contains(id.count) && !id.hasPrefix("-")
      && id.unicodeScalars.allSatisfy(allowed.contains)
  }

  /// 앞뒤 공백을 뺀 이름. 비면 nil.
  public static func cleanedName(_ name: String) -> String? {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  /// 「장면 N」에서 지금 있는 가장 큰 N 다음 번호.
  public static func defaultName(existing names: [String]) -> String {
    let numbers = names.compactMap { name -> Int? in
      guard name.hasPrefix("장면 ") else { return nil }
      return Int(name.dropFirst(3))
    }
    return "장면 \((numbers.max() ?? 0) + 1)"
  }
}
