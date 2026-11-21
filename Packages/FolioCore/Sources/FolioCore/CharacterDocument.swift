import Foundation

public struct LayerInfo: Codable, Identifiable, Equatable, Sendable {
  public var id: UUID
  public var name: String
  public var isVisible: Bool
  public var opacity: Double
  /// 그림 레이어(명세 9단계 「그림 레이어와 세 가지 보기」)면 원본이 놓인 사각형. 원본·펜슬 자리는 레이어 그림 옆 파일에 둔다.
  /// 없던 레이어(이 칸이 생기기 전에 넣은 그림 포함)는 nil — 보통 레이어다.
  public var original: PictureOriginal?

  public init(
    id: UUID = UUID(), name: String, isVisible: Bool = true, opacity: Double = 1,
    original: PictureOriginal? = nil
  ) {
    self.id = id
    self.name = name
    self.isVisible = isVisible
    self.opacity = opacity
    self.original = original
  }

  public var isPicture: Bool { original != nil }
}

/// 앱 안에 저장하는 작업 하나(캐릭터 하나). 형식은 앱 내부용이라 약속에 들지 않는다.
public struct CharacterDocument: Equatable, Sendable {
  public var id: String
  /// 등신도 여기에만 둔다 — 등신과 비율을 따로 들고 있으면 둘이 어긋날 수 있다.
  public var proportions: ProportionSet
  public var guideVisible: Bool
  public var guideOpacity: Double
  /// 아래 → 위 순서.
  public var layers: [LayerInfo]
  public var activeLayerID: UUID
  /// 마지막 세 가지 보기(명세 9단계). 없던 문서는 nil — 고친 그림.
  public var pictureView: PictureView?

  public static func new(id: String) -> CharacterDocument {
    let first = LayerInfo(name: "레이어 1")
    return CharacterDocument(
      id: id, proportions: .defaults(heads: Format.headsDefault), guideVisible: true,
      guideOpacity: 1, layers: [first], activeLayerID: first.id)
  }

  public var heads: Double { proportions.heads }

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

  /// 교환 폴더의 캐릭터 폴더 이름으로 쓰이므로 파일 이름에 안전해야 한다.
  public static func isValidID(_ id: String) -> Bool {
    let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
    return !trimmed.isEmpty && trimmed == id && id.count <= 64 && !id.hasPrefix(".")
      && id.rangeOfCharacter(from: CharacterSet(charactersIn: "/:\\")) == nil
  }
}

extension CharacterDocument: Codable {
  private enum CodingKeys: String, CodingKey {
    case id, heads, proportions, guideVisible, guideOpacity, layers, activeLayerID, pictureView
  }

  /// 비율이 들어오기 전에 저장한 문서에는 `proportions`가 없다 — 그 등신의 기본값으로 열고 그림·레이어는 그대로 둔다.
  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    if let saved = try c.decodeIfPresent(ProportionSet.self, forKey: .proportions) {
      proportions = saved
    } else {
      proportions = .defaults(heads: try c.decode(Double.self, forKey: .heads))
    }
    guideVisible = try c.decode(Bool.self, forKey: .guideVisible)
    guideOpacity = try c.decode(Double.self, forKey: .guideOpacity)
    layers = try c.decode([LayerInfo].self, forKey: .layers)
    activeLayerID = try c.decode(UUID.self, forKey: .activeLayerID)
    pictureView = try? c.decodeIfPresent(PictureView.self, forKey: .pictureView)
  }

  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(id, forKey: .id)
    // `heads`만 읽는 이전 빌드로 열어도 문서를 못 읽어 빈 문서로 덮어쓰지 않게 함께 쓴다.
    // 읽을 때는 `proportions`가 있으면 그것만 본다.
    try c.encode(heads, forKey: .heads)
    try c.encode(proportions, forKey: .proportions)
    try c.encode(guideVisible, forKey: .guideVisible)
    try c.encode(guideOpacity, forKey: .guideOpacity)
    try c.encode(layers, forKey: .layers)
    try c.encode(activeLayerID, forKey: .activeLayerID)
    try c.encodeIfPresent(pictureView, forKey: .pictureView)
  }
}
