import Foundation

// 명세 「서재와 책 › 예전 문서」: 비율·구도 기능이 있던 시절의 문서(설정화 · 미술 설정 · 물건 설정 · 장면)를 레이어만 보이는
// 그림으로 연다. 문서 파일의 예전 값(비율 · 카메라 · 3D 세계 · 분류 · 놓이는 곳 등)은 읽은 그대로 들고 있다가 저장할 때 그대로
// 다시 쓴다 — 그 값을 쓰는 코드는 없앴지만 사용자의 데이터라서.

/// 문서 파일의 JSON 값 그대로. 모르는 키도 잃지 않고 다시 쓴다.
public enum JSONValue: Codable, Equatable, Sendable {
  case null
  case bool(Bool)
  case int(Int)
  case double(Double)
  case string(String)
  case array([JSONValue])
  case object([String: JSONValue])

  /// 정수는 정수로 읽어 다시 쓸 때 글자가 바뀌지 않게 한다. 참·거짓은 숫자로 읽지 않는다.
  public init(from decoder: Decoder) throws {
    let c = try decoder.singleValueContainer()
    if c.decodeNil() {
      self = .null
    } else if let value = try? c.decode(Bool.self) {
      self = .bool(value)
    } else if let value = try? c.decode(Int.self) {
      self = .int(value)
    } else if let value = try? c.decode(Double.self) {
      self = .double(value)
    } else if let value = try? c.decode(String.self) {
      self = .string(value)
    } else if let value = try? c.decode([JSONValue].self) {
      self = .array(value)
    } else {
      self = .object(try c.decode([String: JSONValue].self))
    }
  }

  public func encode(to encoder: Encoder) throws {
    var c = encoder.singleValueContainer()
    switch self {
    case .null: try c.encodeNil()
    case .bool(let value): try c.encode(value)
    case .int(let value): try c.encode(value)
    case .double(let value): try c.encode(value)
    case .string(let value): try c.encode(value)
    case .array(let value): try c.encode(value)
    case .object(let value): try c.encode(value)
    }
  }

  /// 값 하나를 JSON 값으로.
  public init(encoding value: some Encodable) throws {
    self = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value))
  }

  public subscript(key: String) -> JSONValue? {
    if case .object(let object) = self { return object[key] }
    return nil
  }
}

/// 예전 문서의 종류 — 저장 폴더로 가른다(`Characters/` · `Worlds/` · `Designs/` · `Stories/`).
public enum LegacyKind: String, CaseIterable, Sendable {
  case sheet, world, design, scene

  /// 그 문서가 놓이는 탭.
  public var tab: ReferenceKind {
    switch self {
    case .sheet: .character
    case .world: .world
    case .design: .object
    case .scene: .story
    }
  }

  public func isValidID(_ id: String) -> Bool {
    self == .sheet ? SketchName.isValidCharacterID(id) : SketchName.isValidID(id)
  }
}

/// 예전 미술 설정·장면의 화면 비율 — 캔버스 크기가 여기에 묶여 있다. 새 그림은 `PictureAspect`를 쓴다.
public enum FrameAspect: String, CaseIterable, Codable, Sendable {
  case wide, standard, square, tall, cinema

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

/// 예전 장면·미술 문서의 밑깔림(잠긴 참고 그림). 그대로 보이고 레이어 팝오버에서 숨긴다. 새로 만들지는 않는다.
public struct ReferenceUnderlay: Codable, Equatable, Sendable {
  /// 문서 폴더 안의 파일 — 캔버스 비율로 이미 잘라 둔 그림이라 열 때 그대로 캔버스에 깐다.
  public var fileName: String
  public var opacity: Double
  public var isVisible: Bool

  public init(fileName: String, opacity: Double = 0.35, isVisible: Bool = true) {
    self.fileName = fileName
    self.opacity = opacity
    self.isVisible = isVisible
  }
}

/// 예전 문서 하나. 편집 화면이 고치는 값(레이어 · 보기 · 대칭 축 · 밑깔림 · 이름)만 꺼내 두고, 나머지는 `raw`에 읽은 그대로 둔다.
public struct LegacyDocument: LayeredDocument, Equatable {
  /// 설정화 · 물건 설정의 캔버스(옛 정면·옆·뒤 세 칸).
  public static let panelCanvas = (width: 6000, height: 2400)

  public let kind: LegacyKind
  /// 폴더 이름. 설정화는 이것이 곧 이름이다(캐릭터 이름).
  public var id: String
  public var name: String
  public let canvasSize: (width: Int, height: Int)
  public var layers: [LayerInfo]
  public var activeLayerID: UUID
  public var pictureView: PictureView?
  public var mirrorX: Double?
  public var underlay: ReferenceUnderlay?
  /// 읽은 그대로의 문서.
  public private(set) var raw: [String: JSONValue]

  /// 편집 화면이 쓰는 키. 나머지 키는 읽기만 한다.
  private struct Fields: Decodable {
    var name: String?
    var layers: [LayerInfo]
    var activeLayerID: UUID
    var pictureView: PictureView?
    var mirrorX: Double?
    var underlay: ReferenceUnderlay?
    var aspect: FrameAspect?
    var settingsAspect: FrameAspect?

    private enum Keys: String, CodingKey {
      case name, layers, activeLayerID, pictureView, mirrorX, underlay, aspect, settings
    }

    private enum SettingsKeys: String, CodingKey { case aspect }

    /// 모르는 보기 · 밑깔림 · 비율 값이 있어도 문서는 연다 — 값 하나 때문에 그린 그림을 잃지 않게.
    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: Keys.self)
      name = try? c.decodeIfPresent(String.self, forKey: .name)
      layers = try c.decode([LayerInfo].self, forKey: .layers)
      activeLayerID = try c.decode(UUID.self, forKey: .activeLayerID)
      pictureView = try? c.decodeIfPresent(PictureView.self, forKey: .pictureView)
      mirrorX = try? c.decodeIfPresent(Double.self, forKey: .mirrorX)
      underlay = try? c.decodeIfPresent(ReferenceUnderlay.self, forKey: .underlay)
      aspect = try? c.decodeIfPresent(FrameAspect.self, forKey: .aspect)
      let settings = try? c.nestedContainer(keyedBy: SettingsKeys.self, forKey: .settings)
      settingsAspect = try? settings?.decodeIfPresent(FrameAspect.self, forKey: .aspect)
    }
  }

  /// 폴더 이름이 곧 id다 — 문서 안의 id가 달라도 저장이 다른 폴더로 가지 않게 폴더 이름을 쓴다.
  public init(kind: LegacyKind, id: String, data: Data) throws {
    let fields = try JSONDecoder().decode(Fields.self, from: data)
    raw = try JSONDecoder().decode([String: JSONValue].self, from: data)
    self.kind = kind
    self.id = id
    name = kind == .sheet ? id : fields.name ?? id
    switch kind {
    case .sheet, .design: canvasSize = Self.panelCanvas
    case .world: canvasSize = (fields.aspect ?? .wide).canvasSize
    case .scene: canvasSize = (fields.settingsAspect ?? .wide).canvasSize
    }
    layers = fields.layers
    activeLayerID = fields.activeLayerID
    pictureView = fields.pictureView
    mirrorX = fields.mirrorX
    underlay = kind == .world || kind == .scene ? fields.underlay : nil
  }

  /// 읽은 문서에 고친 값만 얹는다. 없던 값(대칭 축·보기)은 정했을 때만 새 키로 더한다.
  public func encoded() throws -> Data {
    var out = raw
    out["id"] = .string(id)
    if kind != .sheet { out["name"] = .string(name) }
    out["layers"] = try JSONValue(encoding: layers)
    out["activeLayerID"] = try JSONValue(encoding: activeLayerID)
    if let pictureView { out["pictureView"] = try JSONValue(encoding: pictureView) }
    if let mirrorX { out["mirrorX"] = try JSONValue(encoding: mirrorX) }
    if let underlay { out["underlay"] = try JSONValue(encoding: underlay) }
    return try JSONEncoder().encode(out)
  }

  public static func == (a: LegacyDocument, b: LegacyDocument) -> Bool {
    a.kind == b.kind && a.id == b.id && a.name == b.name && a.canvasSize == b.canvasSize
      && a.layers == b.layers && a.activeLayerID == b.activeLayerID
      && a.pictureView == b.pictureView && a.mirrorX == b.mirrorX && a.underlay == b.underlay
      && a.raw == b.raw
  }
}
