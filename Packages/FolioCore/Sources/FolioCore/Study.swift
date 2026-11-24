import Foundation

// 명세 11단계 「그림 문서」: 새로 만드는 문서는 모두 이것 하나다. 원본이 있는 것(모작)과 없는 것(빈 그림)이 있다.
// 형식은 앱 내부용이다.

/// 원본이 있는 그림의 상태(명세 「트레이싱 | 모작」). 둘 다 그리는 상태다.
public enum StudyMode: String, Codable, CaseIterable, Sendable {
  /// 원본을 캔버스 밑에 같은 자리·크기로 옅게 깔고 그린다.
  case trace
  /// 화면을 좌우로 나눠 왼쪽 원본을 보며 오른쪽 캔버스에 그린다.
  case copy

  public var label: String {
    switch self {
    case .trace: "트레이싱"
    case .copy: "모작"
    }
  }
}

/// 빈 그림의 화면 비율(명세 「빈 그림」 표).
public enum PictureAspect: String, CaseIterable, Codable, Sendable {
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
    case .wide: (2400, 1350)
    case .standard: (2400, 1800)
    case .square: (2400, 2400)
    case .tall: (1350, 2400)
    case .cinema: (2400, 1004)
    }
  }

  /// 탭마다 처음 골라 둔 비율.
  public static func preferred(for kind: ReferenceKind) -> PictureAspect {
    switch kind {
    case .character: .tall
    case .world, .story: .wide
    case .object: .square
    }
  }
}

/// 그림 문서 하나(`Studies/<id>/`). 원본은 레이어가 아니다 — 문서 폴더에 담은 파일 그대로 두고 화면에만 보인다.
public struct StudyDocument: Codable, Equatable, Identifiable, LayeredDocument {
  /// 원본이 있는 그림의 캔버스 긴 변(px).
  public static let longSide = 2400
  /// 트레이싱의 원본 불투명도 처음 값.
  public static let defaultOriginalOpacity = 0.4

  /// 앱 안 폴더 이름. 사용자가 고치는 이름(`name`)과 나눠, 이름을 바꿔도 폴더는 그대로 둔다.
  public var id: String
  public var name: String
  /// 어느 탭의 그림인지(장면은 저장된 값과 맞추려고 옛 이름 `story`).
  public var kind: ReferenceKind
  /// 만들 때 정하고 바꾸지 않는다 — 레이어 크기가 여기에 묶여 있다.
  public var width: Int
  public var height: Int
  /// 문서 폴더 안의 원본 파일 이름(`original.<확장자>`). 빈 그림은 nil.
  public var originalFileName: String?
  /// 원본이 있는 그림의 상태 · 트레이싱의 원본 켜기와 불투명도. 문서마다 기억한다.
  public var mode: StudyMode
  public var originalVisible: Bool
  public var originalOpacity: Double
  public var layers: [LayerInfo]
  public var activeLayerID: UUID
  public var mirrorX: Double?
  public var pictureView: PictureView?
  /// 이 형식이 모르는 키(처음 그림 문서의 기초선 값 등). 읽은 그대로 두었다가 다시 쓴다.
  public private(set) var otherKeys: [String: JSONValue] = [:]

  public init(
    id: String, name: String, kind: ReferenceKind, width: Int, height: Int,
    originalFileName: String?, mode: StudyMode = .trace, originalVisible: Bool = true,
    originalOpacity: Double = StudyDocument.defaultOriginalOpacity, layers: [LayerInfo],
    activeLayerID: UUID
  ) {
    self.id = id
    self.name = name
    self.kind = kind
    self.width = width
    self.height = height
    self.originalFileName = originalFileName
    self.mode = mode
    self.originalVisible = originalVisible
    self.originalOpacity = originalOpacity
    self.layers = layers
    self.activeLayerID = activeLayerID
  }

  /// 원본이 있는 그림: 원본 비율(가로 ÷ 세로)로 캔버스를 잡고 「레이어 1」 하나로 시작한다.
  public static func new(
    name: String, kind: ReferenceKind, aspect: Double, originalFileName: String,
    mode: StudyMode = .trace
  ) -> StudyDocument {
    let first = LayerInfo(name: "레이어 1")
    let size = canvasSize(aspect: aspect)
    return StudyDocument(
      id: SketchName.makeID(), name: name, kind: kind, width: size.width, height: size.height,
      originalFileName: originalFileName, mode: mode, layers: [first], activeLayerID: first.id)
  }

  /// 「이 그림 고치기」(명세 9단계): 그림 비율(가로 ÷ 세로)의 캔버스에 그림 레이어 「그림 · <그림 이름>」 하나를 골라 둔다.
  /// 그림은 캔버스를 꼭 채운다. `original`은 구운 그림에서 비지 않은 사각형이고, 없거나 캔버스를 벗어나면 캔버스 전체다.
  /// 레이어 밖에는 원본을 두지 않는다.
  public static func picture(
    name: String, pictureName: String, kind: ReferenceKind, aspect: Double,
    original: PictureOriginal? = nil
  ) -> StudyDocument {
    let size = canvasSize(aspect: aspect)
    let rect =
      original.flatMap { $0.fits(canvasWidth: size.width, canvasHeight: size.height) ? $0 : nil }
      ?? PictureOriginal(x: 0, y: 0, width: size.width, height: size.height)
    let layer = LayerInfo(name: LayerInfo.pictureName(pictureName), original: rect)
    return StudyDocument(
      id: SketchName.makeID(), name: name, kind: kind, width: size.width, height: size.height,
      originalFileName: nil, layers: [layer], activeLayerID: layer.id)
  }

  /// 빈 그림: 고른 화면 비율의 캔버스에 「레이어 1」 하나.
  public static func blank(name: String, kind: ReferenceKind, aspect: PictureAspect)
    -> StudyDocument
  {
    let first = LayerInfo(name: "레이어 1")
    let size = aspect.canvasSize
    return StudyDocument(
      id: SketchName.makeID(), name: name, kind: kind, width: size.width, height: size.height,
      originalFileName: nil, layers: [first], activeLayerID: first.id)
  }

  /// 긴 변 2400 px에 원본 비율을 맞춘 캔버스. 비율을 모르면 정사각형이다.
  public static func canvasSize(aspect: Double) -> (width: Int, height: Int) {
    guard aspect.isFinite, aspect > 0 else { return (longSide, longSide) }
    let long = Double(longSide)
    if aspect >= 1 { return (longSide, max(1, Int((long / aspect).rounded()))) }
    return (max(1, Int((long * aspect).rounded())), longSide)
  }

  public var canvasSize: (width: Int, height: Int) { (width, height) }

  /// 원본이 있는 그림인지 — 「트레이싱 | 모작」이 있다.
  public var hasOriginal: Bool { originalFileName != nil }

  /// 원본이 캔버스 밑에 깔리는지 — 트레이싱에서 「원본」을 켰을 때만. 모작에서는 왼쪽 판에만 보인다.
  public var showsOriginalUnderCanvas: Bool { hasOriginal && mode == .trace && originalVisible }

  /// 모작 상태인지(화면을 좌우로 나눈다).
  public var isCopying: Bool { hasOriginal && mode == .copy }

  public static func isValidID(_ id: String) -> Bool { SketchName.isValidID(id) }

  /// 원본 파일 이름으로 받는 한 겹짜리 이름인지 — 문서에 적힌 이름이 폴더 밖을 가리키지 않게.
  public static func isValidOriginalFileName(_ name: String) -> Bool {
    !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\\")
  }

  /// 같은 이름이 있으면 「이름 2」 · 「이름 3」처럼 비어 있는 가장 작은 번호를 붙인다.
  public static func uniqueName(_ name: String, existing: [String]) -> String {
    let taken = Set(existing)
    guard taken.contains(name) else { return name }
    var number = 2
    while taken.contains("\(name) \(number)") { number += 1 }
    return "\(name) \(number)"
  }

  /// 빈 그림의 이름 「캐릭터 N」 · 「미술 N」 · 「물건 N」 · 「장면 N」: 그 탭에 있는 가장 큰 N 다음 번호. 미술은 탭 이름을 바꾸기
  /// 전의 「세계관 N」도 센다 — 번호가 처음으로 돌아가 보이지 않게.
  public static func defaultName(kind: ReferenceKind, existing names: [String]) -> String {
    let prefix = "\(kind.label) "
    let counted = kind == .world ? [prefix, "세계관 "] : [prefix]
    let numbers = names.compactMap { name -> Int? in
      for start in counted where name.hasPrefix(start) { return Int(name.dropFirst(start.count)) }
      return nil
    }
    return "\(prefix)\((numbers.max() ?? 0) + 1)"
  }

  private enum CodingKeys: String, CodingKey {
    case id, name, kind, width, height, originalFileName, mode, originalVisible, originalOpacity
    case layers, activeLayerID, mirrorX, pictureView
  }

  /// 나중에 들어온 값이 빠진 문서도 읽는다. 탭 종류를 모르면(앞으로 생길 값) 캐릭터로 읽는다 — 종류 하나 때문에 그린 그림이
  /// 갤러리에서 사라지지 않게.
  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    name = try c.decode(String.self, forKey: .name)
    kind = (try? c.decode(ReferenceKind.self, forKey: .kind)) ?? .character
    width = try c.decode(Int.self, forKey: .width)
    height = try c.decode(Int.self, forKey: .height)
    originalFileName = try c.decodeIfPresent(String.self, forKey: .originalFileName)
    mode = (try? c.decode(StudyMode.self, forKey: .mode)) ?? .trace
    originalVisible = try c.decodeIfPresent(Bool.self, forKey: .originalVisible) ?? true
    originalOpacity =
      try c.decodeIfPresent(Double.self, forKey: .originalOpacity) ?? Self.defaultOriginalOpacity
    layers = try c.decode([LayerInfo].self, forKey: .layers)
    activeLayerID = try c.decode(UUID.self, forKey: .activeLayerID)
    mirrorX = try c.decodeIfPresent(Double.self, forKey: .mirrorX)
    pictureView = try? c.decodeIfPresent(PictureView.self, forKey: .pictureView)
    let all = try decoder.container(keyedBy: JSONKey.self)
    for key in all.allKeys where CodingKeys(stringValue: key.stringValue) == nil {
      otherKeys[key.stringValue] = try? all.decode(JSONValue.self, forKey: key)
    }
  }

  public func encode(to encoder: Encoder) throws {
    // 모르는 키와 아는 키를 한 그릇에 쓴다 — 같은 인코더에서 그릇을 두 번 열지 않게.
    var c = encoder.container(keyedBy: JSONKey.self)
    for (key, value) in otherKeys { try c.encode(value, forKey: JSONKey(key)) }
    func put(_ value: (some Encodable)?, _ key: CodingKeys) throws {
      if let value { try c.encode(value, forKey: JSONKey(key.stringValue)) }
    }
    try put(id, .id)
    try put(name, .name)
    try put(kind, .kind)
    try put(width, .width)
    try put(height, .height)
    try put(originalFileName, .originalFileName)
    try put(mode, .mode)
    try put(originalVisible, .originalVisible)
    try put(originalOpacity, .originalOpacity)
    try put(layers, .layers)
    try put(activeLayerID, .activeLayerID)
    try put(mirrorX, .mirrorX)
    try put(pictureView, .pictureView)
  }
}

/// 이름을 미리 정하지 않은 JSON 키.
private struct JSONKey: CodingKey {
  let stringValue: String
  var intValue: Int? { nil }

  init(_ string: String) { stringValue = string }
  init?(stringValue: String) { self.init(stringValue) }
  init?(intValue: Int) { nil }
}
