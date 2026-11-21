import CoreGraphics
import Foundation

// 명세 6단계 「참고 스케치」 · 「담기」 · 「이 구도로 시작하기」. 형식은 앱 내부용이라 약속에 들지 않는다.

/// 참고 그림의 종류 — 어느 탭(캐릭터·미술·물건 설정, 스토리의 장면)의 참고 스케치에 놓이는지. 저장된 파일과 맞추려고
/// 탭 이름이 바뀌기 전의 값을 그대로 둔다: `world`는 미술 설정(옛 세계관 스케치), `story`는 장면(옛 장면 스케치)이다.
/// 물건(`object`)은 옛 메카·소품 두 탭을 합친 것이라, 저장된 `mecha` · `prop`도 물건으로 읽는다(`init(stored:)`).
public enum ReferenceKind: String, Codable, CaseIterable, Sendable, Identifiable {
  case character, world, object, story

  /// 옛 메카·소품 참고 그림의 저장 값. 파일은 고치지 않고 읽을 때 물건으로 본다.
  public static let legacyObjectValues: Set<String> = ["mecha", "prop"]

  /// 저장된 값(지금 값과 옛 메카·소품 값). 모르는 값이면 nil.
  public init?(stored value: String) {
    if let kind = ReferenceKind(rawValue: value) {
      self = kind
    } else if Self.legacyObjectValues.contains(value) {
      self = .object
    } else {
      return nil
    }
  }

  /// 모르는 값은 그대로 오류로 둔다 — 종류를 지어내 쓰면(자동 나누기가 덮어써) 다른 빌드가 정한 종류를 잃는다.
  public init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    let value = try container.decode(String.self)
    guard let kind = ReferenceKind(stored: value) else {
      throw DecodingError.dataCorruptedError(
        in: container, debugDescription: "모르는 참고 그림 종류: \(value)")
    }
    self = kind
  }

  public var id: Self { self }

  public var label: String {
    switch self {
    case .character: "캐릭터"
    case .world: "미술"
    case .object: "물건"
    case .story: "장면"
    }
  }

  /// 그림을 읽어 카드에 선을 긋는지. 미술·물건은 읽지 않는다(명세 6단계 표) — 설정화는 정면도·입면도처럼 원근이 없는
  /// 것이 많아 읽은 원근선이 맞지 않는다. 카드는 그림 그대로고 큰 그림은 보기만 한다.
  public var isRead: Bool {
    switch self {
    case .character, .story: true
    case .world, .object: false
    }
  }

  /// 「가져오기」 안의 하위 폴더 — 거기 넣은 그림은 이 탭으로 들어온다.
  public var importFolderName: String { label }

  /// 탭 이름을 바꾸기 전의 하위 폴더. 이것도 읽어 이 탭으로 넣는다.
  public var legacyImportFolderNames: [String] {
    switch self {
    case .world: ["세계관"]
    case .object: ["메카", "소품"]
    case .story: ["스토리"]
    case .character: []
    }
  }

  /// 「가져오기」 안에서 읽는 하위 폴더(지금 이름과 옛 이름)와 그 폴더의 그림이 들어갈 탭.
  public static var importFolders: [(name: String, kind: ReferenceKind)] {
    allCases.flatMap { kind in
      ([kind.importFolderName] + kind.legacyImportFolderNames).map { ($0, kind) }
    }
  }

  /// 옛 하위 폴더를 처음 열 때 지금 이름으로 바꾸는지(이미 둘 다 있으면 둘 다 읽는다). 옛 「세계관」은 바꾸지 않고 그대로 읽는다(명세 「담기」).
  public var renamesLegacyImportFolder: Bool { self == .story }
}

/// 담은 그림 하나. 그 책 폴더 안에만 둔다:
///
///     <root>/Books/<책 id>/References/<그림 id>/reference.json · original.<확장자> · thumbnail.jpg
///         · reading.json(구도) · figures.json(사람들) · pose.json(「참고」 탭 시절에 고친 인물) · 카드 그림
public struct ReferenceImage: Codable, Equatable, Identifiable, Sendable {
  public static let metadataFileName = "reference.json"
  public static let readingFileName = "reading.json"
  /// 「참고」 탭 시절의 인물 읽기(그림에 한 사람). 손으로 고쳤으면 `figures.json`의 그 사람 자리로 옮겨 쓴다.
  public static let poseFileName = "pose.json"
  /// 사람 여럿 읽기(명세 「캐릭터 그림 읽기」).
  public static let figuresFileName = "figures.json"
  public static let thumbnailFileName = "thumbnail.jpg"
  /// 파일 앱의 「Folio › 가져오기」 폴더.
  public static let importFolderName = "가져오기"

  /// 세계관·장면 카드 그림(선을 그려 둔 것). 선 그리는 법을 바꾸면 판을 올려 이미 그린 카드를 다시 그리게 한다
  /// (세계관 2판: 근거가 있는 소실점만 성긴 부채).
  public static func cardFileName(_ kind: ReferenceKind) -> String {
    kind == .world ? "card-world-2.jpg" : "card-\(kind.rawValue).jpg"
  }
  /// 판이 바뀌어 더 쓰지 않는 카드 그림.
  public static let staleCardFileNames = ["card-world.jpg"]
  /// 캐릭터 카드 그림 — 그림 속 사람 하나(`figures.json`의 순서).
  public static func figureCardFileName(_ index: Int) -> String { "card-figure-\(index).jpg" }

  /// 폴더 이름. 이름(`name`)을 바꿔도 그대로다.
  public var id: String
  public var name: String
  public var addedAt: Date
  /// 담은 그대로의 파일(`original.jpg` 등).
  public var fileName: String
  /// 방향(EXIF)을 바로 세운 픽셀 크기.
  public var width: Int
  public var height: Int
  /// 담은 파일 바이트의 SHA-256 — 같은 그림을 두 번 담지 않으려고.
  public var contentHash: String
  /// 어느 탭의 참고인지. 「참고」 탭 시절에 담은 그림은 없다(nil) — 처음 읽을 때 자동으로 나눈다.
  public var kind: ReferenceKind?

  public init(
    id: String = Book.makeID(), name: String, addedAt: Date, fileName: String, width: Int,
    height: Int, contentHash: String, kind: ReferenceKind? = nil
  ) {
    self.id = id
    self.name = name
    self.addedAt = addedAt
    self.fileName = fileName
    self.width = width
    self.height = height
    self.contentHash = contentHash
    self.kind = kind
  }

  /// 가로 ÷ 세로.
  public var aspect: Double { height > 0 ? Double(width) / Double(height) : 1 }

  /// 「참고 N」에서 지금 있는 가장 큰 N 다음 번호.
  public static func defaultName(existing names: [String]) -> String {
    let numbers = names.compactMap { name -> Int? in
      guard name.hasPrefix("참고 ") else { return nil }
      return Int(name.dropFirst(3))
    }
    return "참고 \((numbers.max() ?? 0) + 1)"
  }

  /// 파일 이름에서 확장자를 뗀 이름. 비면 nil.
  public static func name(fromFileName fileName: String) -> String? {
    let stem = (fileName as NSString).deletingPathExtension
    return SceneDocument.cleanedName(stem)
  }

  /// 담을 수 있는 그림 파일 확장자. 숨은 파일(`.`으로 시작)은 받지 않는다 — 파일 앱이 쓰다 만 파일이나 시스템 파일이라서.
  public static let imageExtensions: Set<String> = [
    "jpg", "jpeg", "png", "heic", "heif", "gif", "tif", "tiff", "bmp", "webp",
  ]

  public static func isImportCandidate(fileName: String) -> Bool {
    guard !fileName.hasPrefix(".") else { return false }
    return imageExtensions.contains((fileName as NSString).pathExtension.lowercased())
  }

  /// 원본을 저장할 이름. 확장자는 들어온 형식을 따른다(모르면 `bin`이 아니라 읽을 수 있는 jpg로 다시 쓴 쪽을 쓴다 — 앱이 정한다).
  public static func originalFileName(extension ext: String) -> String {
    let clean = ext.lowercased().filter { $0.isLetter || $0.isNumber }
    return "original.\(clean.isEmpty ? "jpg" : clean)"
  }
}

// MARK: - 자동으로 나누기

/// 「가져오기」 맨 위·「Folio로 열기」로 들어온 그림과 「참고」 탭 시절의 그림을 나누는 규칙(명세 「담기」):
/// 관절 8개 이상인 사람이 그림 높이의 1/3 넘게 서 있으면 캐릭터, 사람이 없거나 작고(1/4 아래) 장소로 읽히면 미술(`world`),
/// 나머지는 장면. 물건으로는 보내지 않는다 — 그 탭에서 담거나 옮겨 온 그림만 놓인다.
///
/// 장소는 Vision 그림 분류 표지(`placeLabels`) 가운데 하나가 믿음 0.3 이상이면 장소로 본다. 소실점은 쓰지 않는다 — 만화 한
/// 쪽은 칸 테두리가 소실점처럼 모여 거의 다 장소가 되어 버린다(시험한 만화 쪽 197장 중 140장). 사람 크기는 관절 범위의 높이다.
/// 실제 참고 그림 423장(사람이 붙인 이름 앞말은 규칙에 쓰지 않고 맞는지 보는 데만 썼다)에서: 인물 그림 113장 → 캐릭터 83 ·
/// 세계관 11 · 장면 19, 배경 그림 113장 → 9 · 89 · 15, 만화 쪽 197장 → 5 · 6 · 186.
public func sortedKind(people: [[PoseJoint: CGPoint]], aspect: Double, labels: [String: Double])
  -> ReferenceKind
{
  let tallest =
    largestFigures(people, aspect: aspect).compactMap { jointBox($0)?.height }.max() ?? 0
  if tallest > characterFigureHeight { return .character }
  let place = labels.contains { placeLabels.contains($0.key) && $0.value >= placeConfidence }
  return tallest < smallFigureHeight && place ? .world : .story
}

/// 캐릭터로 보는 사람 높이(그림 높이에 대한 몫, 관절 범위).
let characterFigureHeight = 1.0 / 3
/// 세계관으로 볼 때 「작은」 사람 높이.
let smallFigureHeight = 0.25
let placeConfidence = 0.3
/// 장소(풍경·건물·실내)를 뜻하는 Vision 그림 분류 표지.
let placeLabels: Set<String> = [
  "outdoor", "land", "sky", "blue_sky", "night_sky", "structure", "building", "cityscape",
  "skyscraper", "house_single", "castle", "ruins", "tower", "belltower", "clock_tower",
  "lighthouse",
  "bridge", "arch", "roof", "fence", "stairs", "alley", "street", "road", "dirt_road", "railroad",
  "train_station", "storefront", "interior_room", "interior_shop", "living_room", "dining_room",
  "bedroom", "kitchen_room", "bathroom_room", "classroom", "airport", "parking_lot", "park",
  "garden", "greenhouse", "farm", "rice_field", "forest", "foliage", "grass", "tree", "hill",
  "mountain", "canyon", "cliff", "cave", "desert", "rocks", "island", "beach", "shore", "ocean",
  "lake", "river", "waterfall", "wetland", "waterways", "water_body", "snow", "window", "portal",
]

// MARK: - 카드 아래 한 줄

extension ReadComposition {
  /// 장면 참고 카드 아래 한 줄. 예: 「3분할 · 로우 앵글 · 인물 2」
  public func sceneSummary(people: Int) -> String {
    var parts = [grid.label]
    if let readAngle { parts.append(readAngle.label) }
    if people > 0 { parts.append("인물 \(people)") }
    return parts.joined(separator: " · ")
  }
}

extension LibraryFolder {
  /// 책마다의 폴더(참고 그림). 캐릭터·세계관 문서는 책과 상관없이 따로 둔다(명세 「서재와 책」).
  public var booksDir: URL { root.appending(path: "Books", directoryHint: .isDirectory) }

  /// 파일 앱에 보이는 「가져오기」 폴더.
  public var importDir: URL {
    root.appending(path: ReferenceImage.importFolderName, directoryHint: .isDirectory)
  }

  /// 책 id는 앱이 만든 값이지만 폴더 이름으로 쓰이므로 경로를 벗어나지 않는지 먼저 본다.
  public func bookDir(_ bookID: String) -> URL? {
    guard SceneDocument.isValidID(bookID) else { return nil }
    return booksDir.appending(path: bookID, directoryHint: .isDirectory)
  }

  public func referencesDir(bookID: String) -> URL? {
    bookDir(bookID)?.appending(path: "References", directoryHint: .isDirectory)
  }

  public func referenceDir(bookID: String, id: String) -> URL? {
    guard SceneDocument.isValidID(id) else { return nil }
    return referencesDir(bookID: bookID)?.appending(path: id, directoryHint: .isDirectory)
  }
}

extension LibraryFolder {
  /// 「가져오기」의 한 폴더에서 담을 그림 파일, 경로 이름 순(사람이 보는 순서). `nested`면 하위 폴더 안까지 본다 — 탭 폴더
  /// (「미술」 등) 안에 묶어 넣은 그림도 그 탭으로 들인다(명세 「담기」). 숨은 파일·숨은 폴더는 보지 않는다.
  public static func importCandidates(in dir: URL, nested: Bool) -> [URL] {
    let fm = FileManager.default
    var found: [URL] = []
    if nested {
      let keys: [URLResourceKey] = [.isRegularFileKey]
      guard
        let walker = fm.enumerator(
          at: dir, includingPropertiesForKeys: keys,
          options: [.skipsHiddenFiles, .skipsPackageDescendants])
      else { return [] }
      for case let url as URL in walker
      where (try? url.resourceValues(forKeys: Set(keys)))?.isRegularFile == true
        && ReferenceImage.isImportCandidate(fileName: url.lastPathComponent)
      {
        found.append(url)
      }
    } else {
      for name in (try? fm.contentsOfDirectory(atPath: fsPath(dir))) ?? []
      where ReferenceImage.isImportCandidate(fileName: name) {
        let url = dir.appending(path: name)
        var isDirectory: ObjCBool = false
        if fm.fileExists(atPath: fsPath(url), isDirectory: &isDirectory), !isDirectory.boolValue {
          found.append(url)
        }
      }
    }
    let base = fsPath(dir.standardizedFileURL)
    func relative(_ url: URL) -> String {
      let path = fsPath(url.standardizedFileURL)
      return path.hasPrefix(base) ? String(path.dropFirst(base.count)) : path
    }
    return found.sorted {
      relative($0).localizedStandardCompare(relative($1)) == .orderedAscending
    }
  }
}

extension Library {
  /// 「가져오기」 폴더·「Folio로 열기」로 들어온 그림을 담을 책: 마지막으로 연 책, 없으면 「첫 번째 책」.
  /// 둘 다 없으면 nil — 부른 쪽이 「첫 번째 책」을 만든다.
  public func referenceImportBook(lastOpenedID: String?) -> Book? {
    if let lastOpenedID, let book = book(lastOpenedID) { return book }
    return books.first { $0.title == Self.firstBookTitle }
  }
}

// MARK: - 참고 구도 · 밑깔림

/// 새 스케치에 깔리는 「참고 구도」(명세 「이 구도로 시작하기」). 구도선은 스케치 자신의 구도선 설정으로 깔고,
/// 여기서는 지평선·소실점 원근선·주인공 자리만 긋는다.
public struct ReferenceGuide: Codable, Equatable, Sendable {
  /// 참고 그림 이름(가이드 줄에 적는다).
  public var name: String
  /// 참고 그림 좌표(비율)로 읽은 구도. 캔버스에는 그림이 캔버스를 덮게 놓은 자리(`ReferenceFrame`)로 옮겨 긋는다.
  public var composition: ReadComposition
  /// 보기 화면에서 켜 두었던 겹침만 가져온다.
  public var shows: Set<ReferenceOverlay>
  public var isVisible: Bool

  public init(
    name: String, composition: ReadComposition,
    shows: Set<ReferenceOverlay> = Set(ReferenceOverlay.allCases), isVisible: Bool = true
  ) {
    self.name = name
    self.composition = composition
    self.shows = shows
    self.isVisible = isVisible
  }
}

/// 참고 그림을 맨 아래에 잠가 까는 밑깔림 레이어. 추출과 썸네일에는 넣지 않는다.
public struct ReferenceUnderlay: Codable, Equatable, Sendable {
  public static let defaultOpacity = 0.35
  /// 저장할 그림의 긴 변(px). 옅게 비쳐 보는 그림이라 캔버스(3840)만큼 크지 않아도 되고, 텍스처 메모리를 아낀다.
  public static let longSide = 2560

  /// 문서 폴더 안의 파일 — 캔버스 비율로 이미 잘라 둔 그림이라 열 때 그대로 캔버스에 깐다.
  public var fileName: String
  public var opacity: Double
  public var isVisible: Bool

  public init(fileName: String, opacity: Double = Self.defaultOpacity, isVisible: Bool = true) {
    self.fileName = fileName
    self.opacity = opacity
    self.isVisible = isVisible
  }

  /// 캔버스 비율 그대로 긴 변을 `longSide`에 맞춘 크기.
  public static func pixelSize(canvas: (width: Int, height: Int)) -> (width: Int, height: Int) {
    let scale = Double(longSide) / Double(max(canvas.width, canvas.height, 1))
    return (
      max(1, Int((Double(canvas.width) * scale).rounded())),
      max(1, Int((Double(canvas.height) * scale).rounded()))
    )
  }
}

/// 참고 그림을 캔버스 위에 놓는 자리: 비율을 지킨 채 캔버스를 빈틈없이 덮고 가운데를 맞춘다(넘치는 쪽은 잘린다).
/// 밑깔림 그림과 참고 구도가 같은 자리를 써야 선이 그림에 맞는다.
public struct ReferenceFrame: Equatable, Sendable {
  /// 그림이 놓이는 사각형(캔버스 px). 캔버스보다 크거나 같다.
  public let rect: CGRect

  public init(aspect: Double, canvas: CGSize) {
    let a = aspect > 0 ? aspect : 1
    let height = max(canvas.height, canvas.width / a)
    let width = height * a
    rect = CGRect(
      x: (canvas.width - width) / 2, y: (canvas.height - height) / 2, width: width, height: height)
  }

  /// 그림 비율 → 캔버스 px.
  public func point(_ p: CGPoint) -> CGPoint {
    CGPoint(x: rect.minX + p.x * rect.width, y: rect.minY + p.y * rect.height)
  }
}

extension FrameAspect {
  /// 그림 비율(가로 ÷ 세로)에 가장 가까운 화면 비율 — 비율을 로그로 견줘 넓은 쪽·좁은 쪽을 같게 본다.
  public static func nearest(to ratio: Double) -> FrameAspect {
    guard ratio > 0, ratio.isFinite else { return .wide }
    return allCases.min { a, b in
      abs(log(a.ratio / ratio)) < abs(log(b.ratio / ratio))
    } ?? .wide
  }

  public var ratio: Double {
    let (w, h) = canvasSize
    return Double(w) / Double(h)
  }
}

/// 참고 구도 한 획. 좌표는 캔버스 px.
public struct ReferenceStroke: Equatable, Sendable {
  public enum Kind: Sendable, Equatable {
    case horizon, perspective, vanishingPoint, subject, building
  }

  public var kind: Kind
  public var points: [CGPoint]
  public var closed: Bool

  public init(kind: Kind, points: [CGPoint], closed: Bool = false) {
    self.kind = kind
    self.points = points
    self.closed = closed
  }

  /// 참고 구도는 스케치 자신의 가이드(파랑·청록)와 섞이지 않게 보라 한 빛으로 긋는다. 지평선은 점선이라
  /// 장면 카메라의 지평선(실선)과 맞춰 볼 수 있다.
  public var ink: GuideInk {
    let violet = (0.5, 0.32, 0.78)
    switch kind {
    case .horizon:
      var ink = GuideInk(violet, 0.75, 5, pencil: false)
      ink.dashed = true
      return ink
    case .perspective: return GuideInk(violet, 0.32, 2.5, pencil: false)
    case .vanishingPoint: return GuideInk(violet, 0.8, 4, pencil: false)
    case .subject: return GuideInk(violet, 0.85, 5, pencil: false)
    // 건물 선은 찾은 직선을 소실점까지 늘인 것이라 원근선보다 조금 진하고 굵게.
    case .building: return GuideInk(violet, 0.45, 3, pencil: false)
    }
  }
}

/// 원근선 수 — 소실점이 그림 밖이면 그 점에서 캔버스가 보이는 각도 안에, 안이면 둘레 전체에 고르게 긋는다.
let perspectiveRayCount = 14

/// 참고 구도를 캔버스에 긋는다. 지평선·원근선은 캔버스 안만 남긴다.
public func referenceGuideStrokes(_ guide: ReferenceGuide, canvasSize size: CGSize)
  -> [ReferenceStroke]
{
  guard guide.isVisible, size.width > 0, size.height > 0 else { return [] }
  let c = guide.composition
  let frame = ReferenceFrame(aspect: c.aspect, canvas: size)
  let canvas = CGRect(origin: .zero, size: size)
  let unit = max(size.width, size.height)
  var strokes: [ReferenceStroke] = []
  if guide.shows.contains(.perspective) {
    for vp in c.countedVanishingPoints {
      strokes += perspectiveRays(from: frame.point(vp.position), in: canvas)
      let p = frame.point(vp.position)
      if canvas.contains(p) {
        let r = unit * 0.008
        strokes.append(
          ReferenceStroke(
            kind: .vanishingPoint,
            points: [CGPoint(x: p.x - r, y: p.y), CGPoint(x: p.x + r, y: p.y)]))
        strokes.append(
          ReferenceStroke(
            kind: .vanishingPoint,
            points: [CGPoint(x: p.x, y: p.y - r), CGPoint(x: p.x, y: p.y + r)]))
      }
    }
  }
  if guide.shows.contains(.buildings) {
    for (a, b) in c.extendedBuildingLines {
      let (p, q) = (frame.point(a), frame.point(b))
      if let (t0, t1) = rectInterval(p, q, canvas), t1 > t0 {
        strokes.append(
          ReferenceStroke(kind: .building, points: [lerp2(p, q, t0), lerp2(p, q, t1)]))
      }
    }
  }
  if guide.shows.contains(.horizon), let horizon = c.horizon {
    let center = frame.point(CGPoint(x: 0.5, y: horizon.height))
    let r = horizon.tilt * .pi / 180
    let far = unit * 4
    let a = CGPoint(x: center.x - cos(r) * far, y: center.y - sin(r) * far)
    let b = CGPoint(x: center.x + cos(r) * far, y: center.y + sin(r) * far)
    if let (t0, t1) = rectInterval(a, b, canvas), t1 > t0 {
      strokes.append(ReferenceStroke(kind: .horizon, points: [lerp2(a, b, t0), lerp2(a, b, t1)]))
    }
  }
  if guide.shows.contains(.subject), let subject = c.subject {
    let p = frame.point(subject)
    let r = unit * 0.022
    let ring = (0..<48).map { i -> CGPoint in
      let t = Double(i) / 48 * 2 * .pi
      return CGPoint(x: p.x + cos(t) * r, y: p.y + sin(t) * r)
    }
    strokes.append(ReferenceStroke(kind: .subject, points: ring, closed: true))
    let tick = r * 0.45
    strokes.append(
      ReferenceStroke(
        kind: .subject, points: [CGPoint(x: p.x - tick, y: p.y), CGPoint(x: p.x + tick, y: p.y)]))
    strokes.append(
      ReferenceStroke(
        kind: .subject, points: [CGPoint(x: p.x, y: p.y - tick), CGPoint(x: p.x, y: p.y + tick)]))
  }
  return strokes
}

/// 소실점에서 캔버스 쪽으로 고르게 퍼지는 원근선. 소실점이 아주 멀면 거의 나란한 선이 된다.
func perspectiveRays(from v: CGPoint, in canvas: CGRect) -> [ReferenceStroke] {
  let corners = [
    CGPoint(x: canvas.minX, y: canvas.minY), CGPoint(x: canvas.maxX, y: canvas.minY),
    CGPoint(x: canvas.maxX, y: canvas.maxY), CGPoint(x: canvas.minX, y: canvas.maxY),
  ]
  let reach = corners.map { hypot($0.x - v.x, $0.y - v.y) }.max() ?? 1
  var angles: [Double]
  if canvas.contains(v) {
    angles = (0..<perspectiveRayCount + 6).map {
      Double($0) / Double(perspectiveRayCount + 6) * 2 * .pi
    }
  } else {
    // 캔버스 모서리를 보는 방향들 가운데 가장 넓게 벌어진 두 방향 사이를 나눈다. 가운데 쪽 방향을 기준으로 재야
    // −180°/180° 경계에서 범위가 뒤집히지 않는다.
    let toCenter = atan2(canvas.midY - v.y, canvas.midX - v.x)
    let offsets = corners.map { corner -> Double in
      var d = atan2(corner.y - v.y, corner.x - v.x) - toCenter
      while d > .pi { d -= 2 * .pi }
      while d < -.pi { d += 2 * .pi }
      return d
    }
    let (lo, hi) = (offsets.min() ?? 0, offsets.max() ?? 0)
    // 가장자리에 붙은 선은 캔버스 테두리와 겹쳐 보이지 않으므로 양 끝을 조금 안으로 들인다.
    angles = (0..<perspectiveRayCount).map { i in
      toCenter + lo + (hi - lo) * (Double(i) + 0.5) / Double(perspectiveRayCount)
    }
  }
  return angles.compactMap { angle in
    let end = CGPoint(x: v.x + cos(angle) * reach * 1.05, y: v.y + sin(angle) * reach * 1.05)
    guard let (t0, t1) = rectInterval(v, end, canvas), t1 > t0 else { return nil }
    return ReferenceStroke(kind: .perspective, points: [lerp2(v, end, t0), lerp2(v, end, t1)])
  }
}

// MARK: - 장면 스케치의 처음 카메라

extension SceneCameraState {
  /// 읽은 구도에 맞춘 처음 카메라(명세 「이 구도로 시작하기」): 렌즈는 읽은 렌즈, 기울기는 지평선 기울기, 프레임 안 위치는
  /// 주인공 자리, 높이각은 그 카메라의 지평선이 읽은 지평선에 겹치게 정한다. 방향은 빠른 구도의 처음 값을 쓴다.
  ///
  /// 바라보는 점(마네킹 중심)을 주인공 자리에 두면 몸이 프레임 밖으로 나갈 수 있어서, 머리 끝과 발바닥이 프레임 안에
  /// 들어올 때까지 카메라를 뒤로 물린다(가까이 당기지는 않는다).
  public static func matching(
    _ composition: ReadComposition, aspect frameAspect: FrameAspect, motion: Motion = .stand,
    direction: Double = 30, proportions: ProportionSet
  ) -> SceneCameraState {
    let (w, h) = frameAspect.canvasSize
    let size = CGSize(width: w, height: h)
    let body = Skeleton(proportions: proportions).pose(motion)
    let lens = composition.lens
    let roll = min(
      max(composition.horizon?.tilt ?? 0, SceneCameraState.rollRange.lowerBound),
      SceneCameraState.rollRange.upperBound)
    let quick = SceneCameraState.quick(
      shot: .full, angle: composition.angle, direction: direction, lens: lens, roll: 0, body: body,
      size: size)
    let frame = ReferenceFrame(aspect: composition.aspect, canvas: size)
    let subject = frame.point(composition.subject ?? CGPoint(x: 0.5, y: 0.5))
    let anchor = CGPoint(
      x: min(max(subject.x, 0), size.width), y: min(max(subject.y, 0), size.height))

    var state = quick
    state.frame = CGPoint(x: anchor.x / size.width, y: anchor.y / size.height)
    state.axisOffset = .zero
    state.roll = roll
    if let horizon = composition.horizon {
      // 렌즈 시프트가 없으면 바라보는 점이 광축이라, 카메라의 지평선은 그 점에서 (기울인) 아래쪽으로 f·tan(높이각)에 놓인다.
      let focal = size.height / 2 / tan(lens.verticalFieldOfView * .pi / 360)
      let through = frame.point(CGPoint(x: 0.5, y: horizon.height))
      let r = roll * .pi / 180
      let d = (through.x - anchor.x) * -sin(r) + (through.y - anchor.y) * cos(r)
      state.pitch = min(
        max(atan(d / focal) * 180 / .pi, SceneCameraState.pitchRange.lowerBound),
        SceneCameraState.pitchRange.upperBound)
    }
    let settings = SceneSettings(aspect: frameAspect, motion: motion)
    let control = CameraControl(settings: settings, proportions: proportions)
    state = control.limitDistance(state)
    let inner = CGRect(origin: .zero, size: size).insetBy(
      dx: size.width * 0.04, dy: size.height * 0.04)
    let marks = [body.headTop] + body.soles(.left) + body.soles(.right)
    for _ in 0..<24 {
      let camera = SceneCamera(state, size: size)
      let inside = marks.allSatisfy { p in camera.project(p).map(inner.contains) ?? false }
      if inside || state.distance >= control.maximumDistance { break }
      state.distance = min(state.distance * 1.15, control.maximumDistance)
    }
    return state
  }
}

extension SceneSettings {
  /// 읽은 구도로 새 장면 스케치를 맞춘다: 구도선, 참고 구도, 빠른 구도의 앵글·기울기, 처음 카메라.
  public mutating func start(from guide: ReferenceGuide, proportions: ProportionSet) {
    let c = guide.composition
    composition = c.grid
    reference = guide
    shot = .full
    angle = c.angle
    roll = min(
      max(c.horizon?.tilt ?? 0, SceneCameraState.rollRange.lowerBound),
      SceneCameraState.rollRange.upperBound)
    camera = SceneCameraState.matching(
      c, aspect: aspect, motion: motion, direction: direction, proportions: proportions)
  }
}

extension WorldDocument {
  /// 읽은 구도로 새 세계관 스케치를 맞춘다: 구도선, 읽은 소실점으로 깐 원근 격자, 참고 구도(건물 선·주인공 자리).
  /// 격자가 지평선과 소실점 원근선을 긋므로 참고 구도에서는 그 둘을 뺀다 — 같은 선이 두 번 깔리지 않게.
  public mutating func start(from guide: ReferenceGuide) {
    composition = guide.composition.grid
    var guide = guide
    if let grid = PerspectiveGrid(reading: guide.composition, canvas: aspect) {
      perspective = grid
      guide.shows.subtract([.horizon, .perspective])
    } else if let horizon = guide.composition.horizon {
      // 소실점은 못 찾았어도 지평선은 읽었으면 처음 격자를 그 높이에 둔다.
      let (w, h) = canvasSize
      let frame = ReferenceFrame(
        aspect: guide.composition.aspect, canvas: CGSize(width: w, height: h))
      var grid = PerspectiveGrid.standard
      grid.horizon = HorizonLine(
        height: frame.point(CGPoint(x: 0.5, y: horizon.height)).y / Double(h), tilt: horizon.tilt)
      perspective = grid
      guide.shows.remove(.horizon)
    }
    reference = guide
  }

  /// 깔 원근 격자: 3D 세계로 구도를 잡은 문서와 따라 그리기 문서는 없고(3D 선이 원근을 그리거나, 따라 그릴 그림이 구도다),
  /// 아니면 저장한 격자나 처음 격자.
  public var resolvedPerspective: PerspectiveGrid? {
    blockWorld == nil && !isTracing ? perspective ?? .standard : nil
  }
}

/// 구도선의 분할선(끝점 둘씩, `size` 좌표). 참고 그림 보기 화면이 스케치 가이드와 같은 선을 겹치려고 쓴다.
public func compositionLines(_ grid: CompositionGrid, size: CGSize) -> [(CGPoint, CGPoint)] {
  compositionStrokes(grid, size: size).compactMap { stroke in
    guard let first = stroke.points.first, let last = stroke.points.last else { return nil }
    return (first, last)
  }
}
