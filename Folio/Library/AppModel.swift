import FolioCore
import Observation
import SwiftUI
import UIKit

/// 책 안의 탭(명세 「서재와 책」). 설정 탭(캐릭터·미술·물건)은 애니 제작 현장의 설정 분류를 따른다. 참고 그림은 따로 탭을
/// 두지 않고 스케치 탭마다 「참고 스케치」로 본다(명세 6단계). 스토리 탭은 스케치가 아니라 앱 안의 스토리를 짜고, 장면은 그 포인트
/// 안에서 그린다(명세 7단계).
/// `worlds`는 미술 설정(옛 세계관 스케치), `objects`는 물건 설정(옛 메카·소품 설정)이다 — 이름만 바뀌어 저장 위치는 그대로다.
enum BookTab: String, CaseIterable, Identifiable {
  case characters, worlds, objects
  case story
  var id: Self { self }

  var title: String {
    switch self {
    case .characters: "캐릭터 설정"
    case .worlds: "미술 설정"
    case .objects: "물건 설정"
    case .story: "스토리"
    }
  }

  /// 이 탭의 참고 스케치에 놓이는 그림 종류. 스토리 탭은 「장면 모음」에서 장면 참고를 본다.
  var referenceKind: ReferenceKind? {
    switch self {
    case .characters: .character
    case .worlds: .world
    case .objects: .object
    case .story: .story
    }
  }
}

/// 「이 장소의 물건」 창(명세 8단계 「놓이는 곳」). 어디서 띄웠는지 알아야, 거기서 연 물건의 「‹」가 그곳으로 돌아온다.
struct PlaceWindow: Identifiable, Equatable {
  enum Origin: Equatable {
    /// 미술 설정 탭의 카드를 길게 눌러.
    case gallery
    /// 미술 설정 편집 화면의 「⋯」에서.
    case editor
  }

  var worldID: String
  var origin: Origin

  var id: String { worldID }
}

/// 서재 → 책 → 편집 화면. 앱을 열면 서재가 나온다.
@Observable
final class AppModel {
  enum Route: Equatable {
    case library
    case book(String)
    /// 책 없이 연 편집 화면(시연)은 돌아갈 때 서재로 간다.
    case editor(bookID: String?)
  }

  let store = DocumentStore()
  private(set) var editor: EditorModel?
  private(set) var failure: String?
  private(set) var isReady = false
  private(set) var library = Library()
  var route: Route = .library
  var tab: BookTab = .characters
  /// 지금 책의 스케치들.
  private(set) var contents = BookContents()
  /// 책마다 담긴 스케치 수(서재 화면의 작은 글씨).
  private(set) var counts: [String: (characters: Int, worlds: Int, objects: Int, stories: Int)] =
    [:]
  private(set) var thumbnails: [SketchRef: (modified: Date, image: UIImage)] = [:]
  var message: String?
  /// 지금 책의 참고 그림(명세 6단계 「참고 스케치」). 뒤에서 읽기를 쥐고 있어 화면을 옮겨도 이어서 읽는다.
  let references = ReferenceLibraryModel()
  /// 지금 책의 스토리(명세 7단계).
  let story = StoryModel()
  /// 여는 중인 장면 — 두 번 눌러 두 번 열지 않게.
  private(set) var opening: SketchRef?
  /// 띄운 「이 장소의 물건」 창.
  var placeWindow: PlaceWindow?
  /// 물건 편집 화면의 「⋯ › 놓이는 곳」 창.
  var showsPlaces = false
  /// 「이 장소의 물건」 창에서 연 물건이면 그 창 — 편집 화면의 「‹」가 그 미술 설정으로 돌아간다.
  private(set) var placeReturn: PlaceWindow?
  /// 「가져오기」 폴더를 비우는 중인지 — 앱이 앞으로 올 때마다 부르므로 겹치지 않게.
  @ObservationIgnored private var isImporting = false
  /// 준비되기 전에 들어온 「Folio로 열기」.
  @ObservationIgnored private var pendingOpens: [URL] = []

  init() {
    story.notify = { [weak self] text in self?.notify(text) }
  }

  // MARK: 시작

  func start() async {
    guard editor == nil, failure == nil else { return }
    do {
      let model = EditorModel(renderer: try Renderer(), store: store)
      await model.load()
      editor = model
    } catch {
      failure = "그리기 엔진(Metal)을 시작하지 못했습니다: \(error)"
      return
    }
    do {
      let (loaded, outcome) = try await store.loadLibrary()
      library = loaded
      if case .recovered = outcome {
        message = "서재 파일을 읽지 못해 따로 두고, 모든 스케치를 「\(Library.firstBookTitle)」에 모았습니다"
      }
    } catch {
      message = "서재를 읽지 못했습니다: \(error.localizedDescription)"
    }
    await refreshCounts()
    isReady = true
    await importIncoming()
    for url in pendingOpens { await importOpened(url) }
    pendingOpens = []
  }

  var isEditing: Bool {
    if case .editor = route { return true }
    return false
  }

  var currentBook: Book? {
    switch route {
    case .book(let id), .editor(.some(let id)): library.book(id)
    default: nil
    }
  }

  // MARK: 서재

  func openBook(_ id: String) async {
    guard library.book(id) != nil else { return }
    contents = BookContents()
    route = .book(id)
    // 「가져오기」 폴더·「Folio로 열기」로 들어온 그림이 이 책으로 온다(명세 6단계).
    UserDefaults.standard.set(id, forKey: Self.lastBookKey)
    await refreshContents()
    await story.load(bookID: id)
    if let book = library.book(id) { story.keepScenes(Set(book.storyIDs)) }
    await references.load(bookID: id)
  }

  func showLibrary() async {
    await story.leaveBook()
    route = .library
    await refreshCounts()
  }

  /// 실패하면 그 까닭을 돌려준다.
  func createBook(title: String, cover: CoverColor) async -> String? {
    var next = library
    guard next.addBook(title: title, cover: cover, now: Date()) != nil else {
      return "책 제목을 적어 주세요"
    }
    guard await saveLibrary(next) else { return "책을 만들지 못했습니다" }
    await refreshCounts()
    return nil
  }

  func editBook(_ id: String, title: String, cover: CoverColor) async -> String? {
    var next = library
    guard next.renameBook(id, to: title) else { return "책 제목을 적어 주세요" }
    next.setCover(id, to: cover)
    return await saveLibrary(next) ? nil : "책을 고치지 못했습니다"
  }

  /// 책과 그 안의 스케치(캐릭터·미술·물건 설정, 장면)와 스토리를 모두 지운다. 교환 폴더에 추출한 파일은 건드리지 않는다.
  func deleteBook(_ id: String) async {
    guard let book = library.book(id) else { return }
    var next = library
    next.removeBook(id)
    // 서재에서 먼저 빼야, 지우다 멈춰도 반쯤 지운 책이 남지 않는다.
    guard await saveLibrary(next) else { return }
    for character in book.characterIDs { try? await store.deleteCharacter(character) }
    for world in book.worldIDs { try? await store.deleteWorld(world) }
    for story in book.storyIDs { try? await store.deleteScene(story) }
    for design in book.designIDs { try? await store.deleteDesign(design) }
    for study in book.studyIDs { try? await store.deleteStudy(study) }
    try? await references.store.deleteBook(id)
    await refreshCounts()
  }

  @discardableResult
  private func saveLibrary(_ next: Library) async -> Bool {
    do {
      try await store.saveLibrary(next)
      library = next
      return true
    } catch {
      message = "서재를 저장하지 못했습니다: \(error.localizedDescription)"
      return false
    }
  }

  private func refreshCounts() async {
    var result: [String: (Int, Int, Int, Int)] = [:]
    for book in library.books {
      let found = await store.contents(of: book)
      result[book.id] = (
        found.characters.count, found.worlds.count, found.objects.count, found.scenes.count
      )
    }
    counts = result.mapValues { (characters: $0.0, worlds: $0.1, objects: $0.2, stories: $0.3) }
  }

  // MARK: 책 안

  func refreshContents() async {
    guard let book = currentBook else { return }
    let found = await store.contents(of: book)
    guard currentBook?.id == book.id else { return }
    contents = found
    await loadThumbnails(found.characters + found.worlds + found.scenes + found.objects)
  }

  func cards(_ tab: BookTab) -> [SketchCard] {
    switch tab {
    case .characters: contents.characters
    case .worlds: contents.worlds
    case .objects: contents.objects
    case .story: []
    }
  }

  // MARK: 놓이는 곳 (명세 8단계)

  /// 그 미술 설정에 놓인 물건(최근 고친 것이 먼저). 분류별 묶음은 화면이 짓는다.
  func placedObjects(in worldID: String) -> [SketchCard] {
    contents.objects.filter { $0.placeIDs.contains(worldID) }
  }

  func worldName(_ worldID: String) -> String? {
    contents.worlds.first { $0.ref == .world(worldID) }?.name
  }

  /// 「이 장소의 물건」 창을 띄운다. 물건의 놓이는 곳을 편집 화면에서 막 고쳤을 수 있어 책을 다시 읽은 뒤에 띄운다.
  func showPlacedObjects(_ worldID: String, from origin: PlaceWindow.Origin) async {
    await refreshContents()
    placeWindow = PlaceWindow(worldID: worldID, origin: origin)
  }

  // MARK: 스토리의 장면 (명세 7단계)

  /// 그 포인트의 장면 카드, 포인트 안 순서. 문서를 찾지 못한 장면은 빼고 보인다.
  func sceneCards(of point: Story.Point) -> [SketchCard] {
    let byID = sceneCardsByID
    return point.sceneIDs.compactMap { byID[$0] }
  }

  /// 「포인트 없는 장면」 — 책에 담긴 순서대로. 「장면 스케치」 탭 시절의 장면도 여기 있다.
  var looseScenes: [SketchCard] {
    guard let book = currentBook else { return [] }
    let byID = sceneCardsByID
    return story.story.looseSceneIDs(in: book.storyIDs).compactMap { byID[$0] }
  }

  /// 마인드맵 점과 흐름 카드의 첫 장면 썸네일.
  func firstSceneThumbnail(_ pointID: String) -> UIImage? {
    guard let point = story.story.point(pointID) else { return nil }
    return sceneCards(of: point).first.flatMap { thumbnail($0.ref) }
  }

  private var sceneCardsByID: [String: SketchCard] {
    Dictionary(
      contents.scenes.compactMap { card in card.sceneID.map { ($0, card) } },
      uniquingKeysWith: { first, _ in first })
  }

  /// 포인트 상세의 「＋ 장면 그리기」: 화면 비율만 골라 만들고 바로 연다. 편집 화면의 「‹」는 그 상세로 돌아온다.
  func createScene(in pointID: String, aspect: FrameAspect) async -> String? {
    await createStory(
      named: SceneDocument.defaultName(existing: contents.scenes.map(\.name)), aspect: aspect,
      point: pointID)
  }

  func openScene(_ ref: SketchRef) async {
    guard opening == nil else { return }
    opening = ref
    await open(ref)
    opening = nil
  }

  /// 편집 화면 왼쪽 위 「‹ 」의 이름: 「이 장소의 물건」에서 연 물건이면 그 미술 설정 이름, 포인트 상세에서 열었으면 그 포인트
  /// 제목, 아니면 책 이름.
  var editorBackTitle: String {
    if let placeReturn, let name = worldName(placeReturn.worldID) { return name }
    return story.detailPoint?.title ?? currentBook?.title ?? "서재"
  }

  /// 썸네일 파일만 읽는다. 썸네일이 생기기 전에 저장한 문서는 저장된 그림으로 한 번 만든다.
  private func loadThumbnails(_ cards: [SketchCard]) async {
    for card in cards where thumbnails[card.ref]?.modified != card.modified {
      var url = card.thumbnail
      if url == nil { url = await store.makeMissingThumbnail(card.ref) }
      guard let url else { continue }
      let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)?.preparingForDisplay()
      }.value
      if let image { thumbnails[card.ref] = (card.modified, image) }
    }
  }

  func thumbnail(_ ref: SketchRef) -> UIImage? { thumbnails[ref]?.image }

  // MARK: 새로 만들기

  /// 만든 뒤 바로 편집 화면을 연다. 실패하면 그 까닭을 돌려준다.
  /// `proportions`는 참고 그림에서 잰 비율로 만들 때(명세 6단계 「이 비율로 캐릭터 만들기」).
  func createCharacter(named name: String, proportions: ProportionSet? = nil) async -> String? {
    guard let book = currentBook else { return nil }
    let id = name.trimmingCharacters(in: .whitespacesAndNewlines)
    if let problem = await characterNameProblem(id) { return problem }
    var next = library
    next.addCharacter(id, to: book.id)
    guard await saveLibrary(next) else { return "캐릭터를 만들지 못했습니다" }
    var document = CharacterDocument.new(id: id)
    if let proportions { document.proportions = proportions }
    do {
      try await store.save(document, layers: [:])
    } catch {
      return "캐릭터를 만들지 못했습니다: \(error.localizedDescription)"
    }
    await open(.character(id))
    return nil
  }

  /// 캐릭터 이름으로 쓸 수 없는 까닭. 쓸 수 있으면 nil.
  func characterNameProblem(_ name: String) async -> String? {
    let id = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard CharacterDocument.isValidID(id) else {
      return "이름은 비워 둘 수 없고, / : \\ 를 쓸 수 없으며 .으로 시작할 수 없습니다"
    }
    // 캐릭터 id는 앱 전체에서 하나다 — 다른 책에 있거나 서재 밖에 남은 폴더와도 겹치면 안 된다.
    let taken = await store.characterExists(id)
    guard !taken, library.book(containingCharacter: id) == nil else {
      return "「\(id)」은 이미 있는 캐릭터입니다"
    }
    return nil
  }

  /// `world`(기본 세계)를 고르면 그 세계에서 구도 잡기로 시작한다.
  /// `tracing`이면 구도 없는 따라 그리기 문서다(명세 9단계 「이 그림으로 그리기」) — 3D 세계·원근 격자 없이 그리기만 한다.
  func createWorld(
    named name: String, aspect: FrameAspect, world base: World? = nil, tracing: Bool = false
  ) async -> String? {
    guard let book = currentBook else { return nil }
    guard let name = SceneDocument.cleanedName(name) else { return "이름을 적어 주세요" }
    var world = WorldDocument.new(name: name, aspect: aspect, world: tracing ? nil : base)
    if tracing { world.tracing = true }
    var next = library
    next.addWorld(world.id, to: book.id)
    guard await saveLibrary(next) else { return "미술 설정을 만들지 못했습니다" }
    do {
      try await store.saveWorld(world, layers: [:])
    } catch {
      return "미술 설정을 만들지 못했습니다: \(error.localizedDescription)"
    }
    await open(.world(world.id))
    return nil
  }

  /// 물건 설정(명세 8단계). 크기(가장 긴 변, m)로 3면도 기초선을 깐다 — 만든 뒤 「⋯ › 분류 바꾸기 · 크기 바꾸기」로 바꾼다.
  /// `window`: 「이 장소의 물건」 창의 「＋ 새 물건」 — 놓이는 곳을 그 미술 설정으로 정해 만들고, 「‹」가 그곳으로 돌아간다.
  func createObject(
    named name: String, category: ObjectCategory, size: Double, from window: PlaceWindow? = nil
  ) async -> String? {
    guard let book = currentBook else { return nil }
    guard let name = SceneDocument.cleanedName(name) else { return "이름을 적어 주세요" }
    var design = DesignDocument.new(name: name, category: category, size: size)
    if let window { design.setPlaced(true, in: window.worldID, bookWorldIDs: book.worldIDs) }
    var next = library
    next.addDesign(design.id, to: book.id)
    guard await saveLibrary(next) else { return "물건 설정을 만들지 못했습니다" }
    do {
      try await store.saveDesign(design, layers: [:])
    } catch {
      return "물건 설정을 만들지 못했습니다: \(error.localizedDescription)"
    }
    await open(.design(design.id), returnTo: window)
    return nil
  }

  /// 장면 스케치는 캐릭터와 떨어져 `Stories/<id>/`에 저장한다(명세 4단계 「장면」). 마네킹 비율은 이 장면이 지니고,
  /// 처음 값은 `proportions`(주지 않으면 0단계 기본값)다 — 몸은 장면 안의 「몸 ▾」에서 고친다.
  /// `motion`·`direction`은 참고 그림 속 자세로 시작할 때(명세 6단계 「이 자세로 시작하기」).
  /// `startingPose`는 포즈에서 시작할 때 — 그 자세와 시작 카메라로 열고, 카메라는 이 비율에 맞춘다.
  /// `point`를 주면 스토리의 그 포인트 끝에 붙인다. 주지 않으면 「포인트 없는 장면」이다(명세 6단계 「이 구도로 시작하기」).
  /// `tracing`이면 구도 없는 따라 그리기 문서다(명세 9단계 「이 그림으로 그리기」 — 따라 그릴 그림이 구도다): 카메라·마네킹 없이
  /// 그리기 상태로만 연다.
  func createStory(
    named name: String, aspect: FrameAspect,
    proportions: ProportionSet = .defaults(heads: Format.headsDefault),
    reference: ReferenceGuide? = nil, underlay: UnderlayFile? = nil, motion: Motion? = nil,
    direction: Double? = nil, startingPose: Motion? = nil, point: String? = nil,
    tracing: Bool = false
  ) async -> String? {
    guard let book = currentBook else { return nil }
    guard let name = SceneDocument.cleanedName(name) else { return "이름을 적어 주세요" }
    var scene = SceneDocument.new(name: name, aspect: aspect, proportions: proportions)
    if tracing {
      scene.mode = .drawing
      scene.tracing = true
    }
    if let motion { scene.settings.motion = motion }
    if let direction { scene.settings.direction = normalizedDegrees(direction) }
    if let startingPose {
      scene.settings = .starting(startingPose, aspect: aspect, proportions: proportions)
    }
    // 마네킹 크기에 맞춰 카메라를 물리므로 이 장면의 비율로 잡는다.
    if let reference { scene.settings.start(from: reference, proportions: proportions) }
    if let underlay { scene.underlay = ReferenceUnderlay(fileName: underlay.fileName) }
    var next = library
    next.addStory(scene.id, to: book.id)
    guard await saveLibrary(next) else { return "장면 스케치를 만들지 못했습니다" }
    do {
      if let underlay {
        try await store.writeUnderlay(
          underlay.data, named: underlay.fileName, for: .scene(scene.id))
      }
      try await store.saveScene(scene, layers: [:])
    } catch {
      return "장면 스케치를 만들지 못했습니다: \(error.localizedDescription)"
    }
    if let point {
      story.moveScene(scene.id, to: point)
      await story.flush()
    }
    await open(.scene(scene.id))
    return nil
  }

  func defaultName(for tab: BookTab) -> String {
    switch tab {
    case .characters: ""
    case .worlds: WorldDocument.defaultName(existing: contents.worlds.map(\.name))
    case .objects: DesignDocument.defaultName(existing: contents.objects.map(\.name))
    case .story: ""
    }
  }

  // MARK: 이름 바꾸기 · 삭제

  func rename(_ card: SketchCard, to name: String) async -> String? {
    do {
      switch card.ref {
      case .character(let old):
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard new != old else { return nil }
        guard CharacterDocument.isValidID(new) else {
          return "이름은 비워 둘 수 없고, / : \\ 를 쓸 수 없으며 .으로 시작할 수 없습니다"
        }
        let taken = await store.characterExists(new)
        guard !taken, library.book(containingCharacter: new) == nil else {
          return "「\(new)」은 이미 있는 캐릭터입니다"
        }
        try await store.renameCharacter(old, to: new)
        var next = library
        next.renameCharacter(old, to: new)
        // 서재가 새 이름을 가리키지 못하면 폴더를 되돌린다 — 책에서 캐릭터가 사라지지 않게.
        guard await saveLibrary(next) else {
          try? await store.renameCharacter(new, to: old)
          return "이름을 바꾸지 못했습니다"
        }
      case .scene(let id):
        guard let name = SceneDocument.cleanedName(name) else { return "이름을 적어 주세요" }
        try await store.renameScene(id, to: name)
      case .world(let id):
        guard let name = SceneDocument.cleanedName(name) else { return "이름을 적어 주세요" }
        try await store.renameWorld(id, to: name)
      case .design(let id):
        guard let name = SceneDocument.cleanedName(name) else { return "이름을 적어 주세요" }
        try await store.renameDesign(id, to: name)
      case .study(let id):
        guard let name = SceneDocument.cleanedName(name) else { return "이름을 적어 주세요" }
        try await store.renameStudy(id, to: name)
      }
    } catch {
      return "이름을 바꾸지 못했습니다: \(error.localizedDescription)"
    }
    await refreshContents()
    return nil
  }

  func delete(_ card: SketchCard) async {
    do {
      switch card.ref {
      case .character(let id):
        // 설정화만 지운다 — 장면 스케치는 캐릭터와 떨어져 있어 그대로 남는다.
        try await store.deleteCharacter(id)
        var next = library
        next.removeCharacter(id)
        await saveLibrary(next)
      case .scene(let id):
        try await store.deleteScene(id)
        var next = library
        next.removeStory(id)
        await saveLibrary(next)
        story.detachScene(id)
      case .world(let id):
        try await store.deleteWorld(id)
        var next = library
        next.removeWorld(id)
        await saveLibrary(next)
      case .design(let id):
        try await store.deleteDesign(id)
        var next = library
        next.removeDesign(id)
        await saveLibrary(next)
      case .study(let id):
        try await store.deleteStudy(id)
        var next = library
        next.removeStudy(id)
        await saveLibrary(next)
      }
    } catch {
      message = "지우지 못했습니다: \(error.localizedDescription)"
    }
    thumbnails[card.ref] = nil
    await refreshContents()
  }

  // MARK: 편집 화면

  /// `returnTo`: 「이 장소의 물건」 창에서 열었으면 그 창 — 「‹」가 그리로 돌아간다. 다른 길로 열면 지운다.
  func open(_ ref: SketchRef, returnTo window: PlaceWindow? = nil) async {
    guard let editor else { return }
    let bookID = currentBook?.id
    guard await editor.open(ref) else {
      await refreshContents()
      return
    }
    placeReturn = window
    route = .editor(bookID: bookID)
  }

  /// 「‹ 책 이름」 — 저장을 마치고 책으로 돌아간다. 「이 장소의 물건」에서 연 물건이면 그 미술 설정으로 돌아가 창을 다시 띄운다
  /// (편집 화면에서 띄웠으면 그 미술 설정의 편집 화면, 탭의 카드에서 띄웠으면 미술 설정 탭).
  func closeEditor() async {
    if let window = placeReturn, case .editor(.some(let id)) = route,
      library.book(id)?.worldIDs.contains(window.worldID) == true
    {
      placeReturn = nil
      switch window.origin {
      case .editor:
        await open(.world(window.worldID))
        guard isEditing else { return }
      case .gallery:
        await editor?.close()
        tab = .worlds
        route = .book(id)
      }
      // 화면이 바뀌는 동안 창을 띄우면 뜨지 않는 일이 있어 전환이 끝난 뒤에 띄운다.
      try? await Task.sleep(for: .milliseconds(350))
      await showPlacedObjects(window.worldID, from: window.origin)
      return
    }
    placeReturn = nil
    await editor?.close()
    if case .editor(.some(let id)) = route, library.book(id) != nil {
      route = .book(id)
      await refreshContents()
    } else {
      await showLibrary()
    }
  }

  // MARK: 참고 보드 (명세 6단계)

  private static let lastBookKey = "lastBookID"

  /// 밑깔림으로 쓸 그림 파일(이미 캔버스 비율로 잘라 둔 것)과 문서 폴더 안 이름.
  struct UnderlayFile: Sendable {
    var data: Data
    var fileName: String
  }

  /// 「가져오기」·「Folio로 열기」로 들어온 그림을 담을 책. 마지막으로 연 책도 「첫 번째 책」도 없으면 「첫 번째 책」을 만든다.
  private func importBook() async -> Book? {
    let last = UserDefaults.standard.string(forKey: Self.lastBookKey)
    if let book = library.referenceImportBook(lastOpenedID: last) { return book }
    var next = library
    guard let book = next.addBook(title: Library.firstBookTitle, cover: .rust, now: Date()),
      await saveLibrary(next)
    else { return nil }
    await refreshCounts()
    return book
  }

  /// 파일 앱의 「Folio › 가져오기」 폴더 — 앱을 열 때와 앞으로 올 때 비운다.
  func importIncoming() async {
    guard isReady, !isImporting else { return }
    isImporting = true
    defer { isImporting = false }
    let store = references.store
    guard await store.hasImportCandidates(), let book = await importBook() else {
      await store.prepareImportFolder()
      return
    }
    let summary = await store.importFolder(into: book.id)
    await announce(summary, into: book)
  }

  /// 다른 앱의 「Folio로 열기」 — 어느 탭의 참고인지는 읽을 때 자동으로 나눈다.
  func importOpened(_ url: URL) async {
    guard isReady else {
      pendingOpens.append(url)
      return
    }
    guard let book = await importBook() else { return }
    var summary = ReferenceStore.ImportSummary()
    switch await references.store.importFile(at: url, into: book.id, kind: nil) {
    case .added(let image): summary.added = [image.id]
    case .duplicate: summary.duplicates = 1
    case .unreadable: summary.failed = [url.lastPathComponent]
    }
    await announce(summary, into: book)
  }

  /// 지금 연 책으로 들어왔으면 바로 뒤에서 읽는다. 다른 책이면 그 책의 참고 스케치를 열 때 읽는다.
  private func announce(_ summary: ReferenceStore.ImportSummary, into book: Book) async {
    guard !summary.isEmpty else { return }
    if currentBook?.id == book.id { await references.didAdd(summary.added) }
    var parts: [String] = []
    if !summary.added.isEmpty {
      parts.append("「\(book.title)」 참고 스케치에 그림 \(summary.added.count)장을 담았습니다")
    }
    if summary.duplicates > 0 { parts.append("이미 담긴 그림 \(summary.duplicates)장은 건너뛰었습니다") }
    if !summary.failed.isEmpty {
      parts.append("읽지 못한 그림: \(summary.failed.joined(separator: ", "))")
    }
    notify(parts.joined(separator: " · "))
  }

  /// 편집 화면은 제 알림을 따로 띄우므로 그쪽으로 보낸다.
  func notify(_ text: String) {
    if isEditing { editor?.message = text } else { message = text }
  }

  /// 「이 구도로 시작하기」 — 새 장면을 만들어 연다. 실패하면 그 까닭을 돌려준다.
  func startSketch(_ request: ReferenceStartRequest) async -> String? {
    var underlay: UnderlayFile?
    if request.includesUnderlay {
      guard
        let url = await references.store.originalURL(
          bookID: request.bookID, id: request.referenceID)
      else { return "참고 그림 파일을 찾지 못했습니다" }
      let canvas = request.aspect.canvasSize
      let made = await Task.detached(priority: .userInitiated) {
        ReferenceImageIO.underlay(from: url, canvas: canvas)
      }.value
      guard let made else { return "참고 그림을 밑깔림으로 만들지 못했습니다" }
      underlay = UnderlayFile(data: made.data, fileName: "underlay.\(made.fileExtension)")
    }
    return await createStory(
      named: request.name, aspect: request.aspect, reference: request.guide, underlay: underlay,
      motion: request.motion, direction: request.direction)
  }

  /// 참고 그림 보기 화면에서 고른 일.
  func perform(_ action: ReferenceAction) async -> String? {
    switch action {
    case .sketch(let request): await startSketch(request)
    case .draw(let request): await drawFromReference(request)
    case .study(let request): await createStudy(request)
    }
  }

  /// 「트레이싱」 · 「모작하기」(명세 11단계): 창 없이 모작 문서를 만들어 그 상태로 연다. 원본은 담은 파일 바이트 그대로 문서
  /// 폴더에 복사한다 — 참고 그림을 지워도 모작 문서는 그대로다. 실패하면 그 까닭을 돌려준다.
  func createStudy(_ request: StudyRequest) async -> String? {
    guard let book = currentBook, book.id == request.bookID else { return nil }
    guard
      let url = await references.store.originalURL(
        bookID: request.bookID, id: request.referenceID)
    else { return "참고 그림 파일을 찾지 못했습니다" }
    let data = await Task.detached(priority: .userInitiated) { try? Data(contentsOf: url) }.value
    guard let data else { return "참고 그림을 읽지 못했습니다" }
    let fileName = ReferenceImage.originalFileName(extension: url.pathExtension)
    // 같은 탭 「내 스케치」의 이름(설정화 이름 포함)과 겹치지 않게 번호를 붙인다.
    let taken = cards(for: request.kind).map(\.name)
    let study = StudyDocument.new(
      name: StudyDocument.uniqueName(request.name, existing: taken), kind: request.kind,
      aspect: request.aspect, originalFileName: fileName, mode: request.mode)
    var next = library
    next.addStudy(study.id, to: book.id)
    guard await saveLibrary(next) else { return "모작 문서를 만들지 못했습니다" }
    do {
      try await store.writeStudyOriginal(data, named: fileName, for: study.id)
      try await store.saveStudy(study, layers: [:])
    } catch {
      return "모작 문서를 만들지 못했습니다: \(error.localizedDescription)"
    }
    await open(.study(study.id))
    return nil
  }

  /// 그 탭의 「내 스케치」 카드(장면은 스토리의 장면).
  private func cards(for kind: ReferenceKind) -> [SketchCard] {
    switch kind {
    case .character: contents.characters
    case .world: contents.worlds
    case .object: contents.objects
    case .story: contents.scenes
    }
  }

  /// 「이 그림으로 그리기」(명세 9단계): 그 탭의 새 스케치를 만들어 열고, 참고 그림 원본 전체를 넣는 「놓기」로 간다.
  /// 캐릭터는 0단계 기본 비율, 장면은 「포인트 없는 장면」. 미술·장면은 구도 없는 따라 그리기 문서로 만들어 그리기만 한다.
  /// 실패하면 그 까닭을 돌려준다.
  func drawFromReference(_ request: DrawFromReferenceRequest) async -> String? {
    guard let editor else { return nil }
    guard
      let url = await references.store.originalURL(
        bookID: request.bookID, id: request.referenceID)
    else { return "참고 그림 파일을 찾지 못했습니다" }
    let side = EditorModel.pictureMaxPixel
    let image = await Task.detached(priority: .userInitiated) {
      ReferenceImageIO.image(url: url, maxPixel: side)
    }.value
    guard let image else { return "참고 그림을 읽지 못했습니다" }
    let failure: String? =
      switch request.kind {
      case .character: await createCharacter(named: request.name)
      case .world: await createWorld(named: request.name, aspect: request.aspect, tracing: true)
      case .object:
        await createObject(named: request.name, category: request.category, size: request.size)
      case .story: await createStory(named: request.name, aspect: request.aspect, tracing: true)
      }
    if let failure { return failure }
    // 만들었어도 열지 못했으면(편집 화면이 아니면) 넣지 않는다 — 열지 못한 까닭은 편집 모델이 알린다.
    guard isEditing else { return nil }
    editor.beginPlacing(image, name: request.pictureName)
    return nil
  }
}
