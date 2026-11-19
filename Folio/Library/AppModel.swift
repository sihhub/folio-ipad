import FolioCore
import Observation
import SwiftUI
import UIKit

/// 책 안의 탭(명세 「서재와 책」). 「포즈」는 참고 탭이 들어오면 그 안의 「포즈」 모음으로 옮긴다(명세 6단계).
enum BookTab: String, CaseIterable, Identifiable {
  case characters, worlds, stories, poses
  var id: Self { self }

  var title: String {
    switch self {
    case .characters: "캐릭터 스케치"
    case .worlds: "세계관 스케치"
    case .stories: "스토리 스케치"
    case .poses: "포즈"
    }
  }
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
  private(set) var counts: [String: (characters: Int, worlds: Int, stories: Int)] = [:]
  private(set) var thumbnails: [SketchRef: (modified: Date, image: UIImage)] = [:]
  /// 포즈 라이브러리 카드 그림. 탭을 오가도 다시 그리지 않게 앱이 쥔다.
  let poseImages = PoseImages()
  var message: String?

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
    await refreshContents()
  }

  func showLibrary() async {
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

  /// 책과 그 안의 스케치(캐릭터와 그 장면, 세계관)를 모두 지운다. 교환 폴더에 추출한 파일은 건드리지 않는다.
  func deleteBook(_ id: String) async {
    guard let book = library.book(id) else { return }
    var next = library
    next.removeBook(id)
    // 서재에서 먼저 빼야, 지우다 멈춰도 반쯤 지운 책이 남지 않는다.
    guard await saveLibrary(next) else { return }
    for character in book.characterIDs { try? await store.deleteCharacter(character) }
    for world in book.worldIDs { try? await store.deleteWorld(world) }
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
    var result: [String: (Int, Int, Int)] = [:]
    for book in library.books {
      let found = await store.contents(of: book)
      result[book.id] = (found.characters.count, found.worlds.count, found.scenes.count)
    }
    counts = result.mapValues { (characters: $0.0, worlds: $0.1, stories: $0.2) }
  }

  // MARK: 책 안

  func refreshContents() async {
    guard let book = currentBook else { return }
    let found = await store.contents(of: book)
    guard currentBook?.id == book.id else { return }
    contents = found
    await loadThumbnails(found.characters + found.worlds + found.scenes)
  }

  func cards(_ tab: BookTab) -> [SketchCard] {
    switch tab {
    case .characters: contents.characters
    case .worlds: contents.worlds
    case .stories: contents.scenes
    case .poses: []
    }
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
  func createCharacter(named name: String) async -> String? {
    guard let book = currentBook else { return nil }
    let id = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard CharacterDocument.isValidID(id) else {
      return "이름은 비워 둘 수 없고, / : \\ 를 쓸 수 없으며 .으로 시작할 수 없습니다"
    }
    // 캐릭터 id는 앱 전체에서 하나다 — 다른 책에 있거나 서재 밖에 남은 폴더와도 겹치면 안 된다.
    let taken = await store.characterExists(id)
    guard !taken, library.book(containingCharacter: id) == nil else {
      return "「\(id)」은 이미 있는 캐릭터입니다"
    }
    var next = library
    next.addCharacter(id, to: book.id)
    guard await saveLibrary(next) else { return "캐릭터를 만들지 못했습니다" }
    do {
      try await store.save(CharacterDocument.new(id: id), layers: [:])
    } catch {
      return "캐릭터를 만들지 못했습니다: \(error.localizedDescription)"
    }
    await open(.character(id))
    return nil
  }

  /// `world`(기본 세계)를 고르면 그 세계에서 구도 잡기로 시작한다.
  func createWorld(named name: String, aspect: FrameAspect, world base: World? = nil) async
    -> String?
  {
    guard let book = currentBook else { return nil }
    guard let name = SceneDocument.cleanedName(name) else { return "이름을 적어 주세요" }
    let world = WorldDocument.new(name: name, aspect: aspect, world: base)
    var next = library
    next.addWorld(world.id, to: book.id)
    guard await saveLibrary(next) else { return "세계관 스케치를 만들지 못했습니다" }
    do {
      try await store.saveWorld(world, layers: [:])
    } catch {
      return "세계관 스케치를 만들지 못했습니다: \(error.localizedDescription)"
    }
    await open(.world(world.id))
    return nil
  }

  /// 스토리 스케치는 고른 캐릭터의 장면으로 저장한다(장면 구조는 그대로). `motion`을 주면(포즈 라이브러리의
  /// 「이 자세로 시작하기」) 그 자세와 시작 카메라로 연다 — 카메라는 그 캐릭터의 비율·체형·과장에 맞춘다.
  func createStory(
    named name: String, aspect: FrameAspect, characterID: String, motion: Motion? = nil
  ) async -> String? {
    guard let name = SceneDocument.cleanedName(name) else { return "이름을 적어 주세요" }
    guard currentBook?.characterIDs.contains(characterID) == true else {
      return "책 안의 캐릭터를 골라 주세요"
    }
    var scene = SceneDocument.new(name: name, characterID: characterID, aspect: aspect)
    if let motion {
      let proportions =
        await store.load(characterID)?.0.proportions ?? .defaults(heads: Format.headsDefault)
      scene.settings = .starting(motion, aspect: aspect, proportions: proportions)
    }
    do {
      try await store.saveScene(scene, layers: [:])
    } catch {
      return "장면을 만들지 못했습니다: \(error.localizedDescription)"
    }
    await open(.scene(characterID: characterID, id: scene.id))
    return nil
  }

  func defaultName(for tab: BookTab) -> String {
    switch tab {
    case .characters: ""
    case .worlds: WorldDocument.defaultName(existing: contents.worlds.map(\.name))
    case .stories: SceneDocument.defaultName(existing: contents.scenes.map(\.name))
    case .poses: ""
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
      case .scene(let characterID, let id):
        guard let name = SceneDocument.cleanedName(name) else { return "이름을 적어 주세요" }
        try await store.renameScene(characterID: characterID, id: id, to: name)
      case .world(let id):
        guard let name = SceneDocument.cleanedName(name) else { return "이름을 적어 주세요" }
        try await store.renameWorld(id, to: name)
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
        try await store.deleteCharacter(id)
        var next = library
        next.removeCharacter(id)
        await saveLibrary(next)
      case .scene(let characterID, let id):
        try await store.deleteScene(characterID: characterID, id: id)
      case .world(let id):
        try await store.deleteWorld(id)
        var next = library
        next.removeWorld(id)
        await saveLibrary(next)
      }
    } catch {
      message = "지우지 못했습니다: \(error.localizedDescription)"
    }
    thumbnails[card.ref] = nil
    await refreshContents()
  }

  /// 캐릭터를 지우면 함께 지워지는 장면 수.
  func sceneCount(of characterID: String) -> Int {
    contents.scenes.filter {
      if case .scene(let owner, _) = $0.ref { return owner == characterID }
      return false
    }.count
  }

  // MARK: 편집 화면

  func open(_ ref: SketchRef) async {
    guard let editor else { return }
    let bookID = currentBook?.id
    guard await editor.open(ref) else {
      await refreshContents()
      return
    }
    route = .editor(bookID: bookID)
  }

  /// 「‹ 책 이름」 — 저장을 마치고 책으로 돌아간다.
  func closeEditor() async {
    await editor?.close()
    if case .editor(.some(let id)) = route, library.book(id) != nil {
      route = .book(id)
      await refreshContents()
    } else {
      await showLibrary()
    }
  }
}
