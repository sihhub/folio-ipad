import Foundation

public struct LayerInfo: Codable, Identifiable, Equatable, Sendable {
  public var id: UUID
  public var name: String
  public var isVisible: Bool
  public var opacity: Double

  public init(id: UUID = UUID(), name: String, isVisible: Bool = true, opacity: Double = 1) {
    self.id = id
    self.name = name
    self.isVisible = isVisible
    self.opacity = opacity
  }
}

/// 앱 안에 저장하는 작업 하나(캐릭터 하나). 형식은 앱 내부용이라 약속에 들지 않는다.
public struct CharacterDocument: Codable, Equatable, Sendable {
  public var id: String
  public var heads: Double
  public var guideVisible: Bool
  public var guideOpacity: Double
  /// 아래 → 위 순서.
  public var layers: [LayerInfo]
  public var activeLayerID: UUID

  public static func new(id: String) -> CharacterDocument {
    let first = LayerInfo(name: "레이어 1")
    return CharacterDocument(
      id: id, heads: Format.headsDefault, guideVisible: true, guideOpacity: 1,
      layers: [first], activeLayerID: first.id)
  }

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
