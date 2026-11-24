import Foundation

// 명세 11단계 「모작」: 참고 그림 하나를 원본으로 두고 따라 그리는 문서. 형식은 앱 내부용이라 약속에 들지 않는다.

/// 모작 문서의 상태(명세 「화면 구성」 「트레이싱 | 모작」). 둘 다 그리는 상태다.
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

/// 모작 문서 하나(`Studies/<id>/`). 원본은 레이어가 아니다 — 문서 폴더에 담은 파일 그대로 두고 화면에만 보인다.
public struct StudyDocument: Codable, Equatable, Identifiable, LayeredDocument {
  /// 캔버스 긴 변(px).
  public static let longSide = 2400
  /// 트레이싱의 원본 불투명도 처음 값.
  public static let defaultOriginalOpacity = 0.4

  /// 앱 안 폴더 이름. 사용자가 고치는 이름(`name`)과 나눠, 이름을 바꿔도 폴더는 그대로 둔다.
  public var id: String
  public var name: String
  /// 어느 탭의 「내 스케치」에 놓이는지. 탭마다 같은 문서를 쓰려고 문서에 적는다.
  public var kind: ReferenceKind
  /// 만들 때 원본 비율로 정하고 바꾸지 않는다 — 레이어 크기가 여기에 묶여 있다.
  public var width: Int
  public var height: Int
  /// 문서 폴더 안의 원본 파일 이름(`original.<확장자>`).
  public var originalFileName: String
  public var mode: StudyMode
  /// 트레이싱에서 원본을 까는지와 그 불투명도. 문서마다 기억한다.
  public var originalVisible: Bool
  public var originalOpacity: Double
  public var layers: [LayerInfo]
  public var activeLayerID: UUID
  /// 가이드가 없는 문서지만 레이어 문서의 자리라서 둔다.
  public var guideVisible: Bool
  public var guideOpacity: Double
  /// 좌우 대칭 축의 x(캔버스 px). nil이면 캔버스 가운데다.
  public var mirrorX: Double?
  public var pictureView: PictureView?

  public init(
    id: String, name: String, kind: ReferenceKind, width: Int, height: Int,
    originalFileName: String, mode: StudyMode = .trace, originalVisible: Bool = true,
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
    guideVisible = true
    guideOpacity = 1
  }

  /// 원본 비율(가로 ÷ 세로)로 캔버스를 잡고 「레이어 1」 하나로 시작한다.
  public static func new(
    name: String, kind: ReferenceKind, aspect: Double, originalFileName: String,
    mode: StudyMode = .trace
  ) -> StudyDocument {
    let first = LayerInfo(name: "레이어 1")
    let size = canvasSize(aspect: aspect)
    return StudyDocument(
      id: SceneDocument.makeID(), name: name, kind: kind, width: size.width, height: size.height,
      originalFileName: originalFileName, mode: mode, layers: [first], activeLayerID: first.id)
  }

  /// 긴 변 2400 px에 원본 비율을 맞춘 캔버스. 비율을 모르면 정사각형이다.
  public static func canvasSize(aspect: Double) -> (width: Int, height: Int) {
    guard aspect.isFinite, aspect > 0 else { return (longSide, longSide) }
    let long = Double(longSide)
    if aspect >= 1 { return (longSide, max(1, Int((long / aspect).rounded()))) }
    return (max(1, Int((long * aspect).rounded())), longSide)
  }

  public var canvasSize: (width: Int, height: Int) { (width, height) }

  /// 원본이 캔버스 밑에 깔리는지 — 트레이싱에서 「원본」을 켰을 때만. 모작에서는 왼쪽 판에만 보인다.
  public var showsOriginalUnderCanvas: Bool { mode == .trace && originalVisible }

  /// 폴더 이름 규칙은 장면과 같다.
  public static func isValidID(_ id: String) -> Bool { SceneDocument.isValidID(id) }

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

  private enum CodingKeys: String, CodingKey {
    case id, name, kind, width, height, originalFileName, mode, originalVisible, originalOpacity
    case layers, activeLayerID, guideVisible, guideOpacity, mirrorX, pictureView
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
    originalFileName = try c.decode(String.self, forKey: .originalFileName)
    mode = (try? c.decode(StudyMode.self, forKey: .mode)) ?? .trace
    originalVisible = try c.decodeIfPresent(Bool.self, forKey: .originalVisible) ?? true
    originalOpacity =
      try c.decodeIfPresent(Double.self, forKey: .originalOpacity) ?? Self.defaultOriginalOpacity
    layers = try c.decode([LayerInfo].self, forKey: .layers)
    activeLayerID = try c.decode(UUID.self, forKey: .activeLayerID)
    guideVisible = try c.decodeIfPresent(Bool.self, forKey: .guideVisible) ?? true
    guideOpacity = try c.decodeIfPresent(Double.self, forKey: .guideOpacity) ?? 1
    mirrorX = try c.decodeIfPresent(Double.self, forKey: .mirrorX)
    pictureView = try? c.decodeIfPresent(PictureView.self, forKey: .pictureView)
  }
}
