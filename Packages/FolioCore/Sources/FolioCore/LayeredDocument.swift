import Foundation

// 레이어를 쌓아 그리는 문서 — 새 그림 문서(`StudyDocument`)와 예전 문서(`LegacyDocument`). 형식은 앱 내부용이다.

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

  /// 넣은 그림의 레이어 이름 「그림 · <그림 이름>」(명세 9단계).
  public static func pictureName(_ picture: String) -> String { "그림 · \(picture)" }
}

/// 편집 화면이 여는 문서. 어느 문서든 같은 조작을 쓰게 묶는다.
public protocol LayeredDocument: Sendable {
  /// 아래 → 위 순서.
  var layers: [LayerInfo] { get set }
  var activeLayerID: UUID { get set }
  /// 마지막 세 가지 보기(명세 9단계 「그림 레이어와 세 가지 보기」). nil이면 고친 그림.
  var pictureView: PictureView? { get set }
  /// 좌우 대칭 축의 x(캔버스 px, 명세 10단계 「좌우 대칭」). nil이면 캔버스 가운데다.
  var mirrorX: Double? { get set }
  var canvasSize: (width: Int, height: Int) { get }

  var activeIndex: Int? { get }
  @discardableResult mutating func addLayer() -> LayerInfo
  @discardableResult mutating func removeLayer(_ id: UUID) -> Bool
  mutating func moveLayer(_ id: UUID, by offset: Int)
}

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

/// 문서·책·참고 그림 폴더의 이름 규칙.
public enum SketchName {
  public static func makeID() -> String { UUID().uuidString.lowercased() }

  /// 폴더 이름으로 쓰이므로 영문·숫자·`-`·`_`만 받는다 — 경로를 벗어나는 이름(`..`, `/`)을 막는다.
  public static func isValidID(_ id: String) -> Bool {
    let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
      .union(CharacterSet(charactersIn: "0123456789-_"))
    return (1...64).contains(id.count) && !id.hasPrefix("-")
      && id.unicodeScalars.allSatisfy(allowed.contains)
  }

  /// 예전 설정화는 캐릭터 이름이 곧 폴더 이름이다(한글 포함). 파일 이름에 안전해야 한다.
  public static func isValidCharacterID(_ id: String) -> Bool {
    let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
    return !trimmed.isEmpty && trimmed == id && id.count <= 64 && !id.hasPrefix(".")
      && id.rangeOfCharacter(from: CharacterSet(charactersIn: "/:\\")) == nil
  }

  /// 앞뒤 공백을 뺀 이름. 비면 nil.
  public static func cleanedName(_ name: String) -> String? {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}
