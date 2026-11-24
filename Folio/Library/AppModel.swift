import FolioCore
import Observation
import SwiftUI
import UIKit

/// 책 안의 탭(명세 「서재와 책」). 참고 그림은 따로 탭을 두지 않고 탭마다 「참고 스케치」로 본다(명세 6단계).
/// `worlds`는 미술 설정, `objects`는 물건 설정, `scenes`는 장면(옛 스토리 탭 자리, 명세 「장면 탭」)이다.
enum BookTab: String, CaseIterable, Identifiable {
  case characters, worlds, objects, scenes
  var id: Self { self }

  var title: String {
    switch self {
    case .characters: "캐릭터 설정"
    case .worlds: "미술 설정"
    case .objects: "물건 설정"
    case .scenes: "장면"
    }
  }

  /// 이 탭의 그림과 참고 그림의 종류. 장면은 저장된 값과 맞추려고 옛 이름(`story`)을 그대로 쓴다.
  var kind: ReferenceKind {
    switch self {
    case .characters: .character
    case .worlds: .world
    case .objects: .object
    case .scenes: .story
    }
  }

  init(_ kind: ReferenceKind) {
    switch kind {
    case .character: self = .characters
    case .world: self = .worlds
    case .object: self = .objects
    case .story: self = .scenes
    }
  }
}

extension ReferenceKind {
  /// 카드 아래 이름 줄 수. 장면은 이름이 「주제 · 출처」라 길어서 두 줄까지 보인다(명세 6단계).
  var cardNameLines: Int { self == .story ? 2 : 1 }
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
  /// 지금 책의 그림들.
  private(set) var contents = BookContents()
  /// 책마다 담긴 그림 수(서재 화면의 작은 글씨).
  private(set) var counts: [String: (characters: Int, worlds: Int, objects: Int, scenes: Int)] =
    [:]
  private(set) var thumbnails: [SketchRef: (modified: Date, image: UIImage)] = [:]
  var message: String?
  /// 지금 책의 참고 그림(명세 6단계 「참고 스케치」). 가져온 그림 나누기를 쥐고 있어 화면을 옮겨도 이어서 나눈다.
  let references = ReferenceLibraryModel()
  /// 「가져오기」 폴더를 비우는 중인지 — 앱이 앞으로 올 때마다 부르므로 겹치지 않게.
  @ObservationIgnored private var isImporting = false
  /// 준비되기 전에 들어온 「Folio로 열기」.
  @ObservationIgnored private var pendingOpens: [URL] = []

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
        message = "서재 파일을 읽지 못해 따로 두고, 모든 그림을 「\(Library.firstBookTitle)」에 모았습니다"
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
    await references.load(bookID: id)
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

  /// 책과 그 안의 그림(예전 문서 포함)과 참고 그림을 지운다. 예전에 교환 폴더에 추출한 파일은 건드리지 않는다.
  /// 예전 스토리 파일은 앱이 더는 읽지 않는 사용자의 글이라 책 폴더에 그대로 둔다(명세 「장면 탭」).
  func deleteBook(_ id: String) async {
    guard let book = library.book(id) else { return }
    var next = library
    next.removeBook(id)
    // 서재에서 먼저 빼야, 지우다 멈춰도 반쯤 지운 책이 남지 않는다.
    guard await saveLibrary(next) else { return }
    let legacy =
      book.characterIDs.map(SketchRef.character) + book.worldIDs.map(SketchRef.world)
      + book.storyIDs.map(SketchRef.scene) + book.designIDs.map(SketchRef.design)
    for ref in legacy { try? await store.deleteLegacy(ref) }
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
    counts = result.mapValues { (characters: $0.0, worlds: $0.1, objects: $0.2, scenes: $0.3) }
  }

  // MARK: 책 안

  func refreshContents() async {
    guard let book = currentBook else { return }
    let found = await store.contents(of: book)
    guard currentBook?.id == book.id else { return }
    contents = found
    await loadThumbnails(found.characters + found.worlds + found.scenes + found.objects)
  }

  func cards(_ tab: BookTab) -> [SketchCard] { contents.cards(tab.kind) }

  /// 편집 화면 왼쪽 위 「‹ 책 이름」.
  var editorBackTitle: String { currentBook?.title ?? "서재" }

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

  // MARK: 새로 만들기 (명세 「그림 문서」)

  /// 빈 그림: 고른 화면 비율로 「캐릭터 N」 같은 이름의 그림 문서를 만들고 바로 연다. 실패하면 그 까닭을 돌려준다.
  func createBlank(kind: ReferenceKind, aspect: PictureAspect) async -> String? {
    guard let book = currentBook else { return nil }
    let name = StudyDocument.defaultName(kind: kind, existing: contents.cards(kind).map(\.name))
    let study = StudyDocument.blank(name: name, kind: kind, aspect: aspect)
    var next = library
    next.addStudy(study.id, to: book.id)
    guard await saveLibrary(next) else { return "그림을 만들지 못했습니다" }
    do {
      try await store.saveStudy(study, layers: [:])
    } catch {
      return "그림을 만들지 못했습니다: \(error.localizedDescription)"
    }
    await open(.study(study.id))
    return nil
  }

  /// 「이 그림 고치기」(명세 9단계): 창 없이 그 그림을 그림 레이어 하나로 넣은 그림 문서를 만들어 연다. 그림은 캔버스(그림 비율,
  /// 긴 변 2400)를 꼭 채우고, 원본은 그 그림 레이어가 기억한다 — 참고 그림을 지워도 그림 문서는 그대로다. 문서의 처음 상태라
  /// 그림 넣기 기록이 아니다(되돌리기로 없어지지 않는다). 그 참고 그림의 탭 「내 스케치」에 들어간다. 실패하면 그 까닭을 돌려준다.
  func createStudy(_ request: StudyRequest) async -> String? {
    guard let book = currentBook, book.id == request.bookID else { return nil }
    guard
      let url = await references.store.originalURL(
        bookID: request.bookID, id: request.referenceID)
    else { return "참고 그림 파일을 찾지 못했습니다" }
    let size = StudyDocument.canvasSize(aspect: request.aspect)
    let baked = await Task.detached(priority: .userInitiated) {
      PictureBaker.filling(url: url, width: size.width, height: size.height)
    }.value
    guard let baked else { return "참고 그림을 읽지 못했습니다" }
    // 같은 탭 「내 스케치」의 이름(예전 문서 포함)과 겹치지 않게 번호를 붙인다.
    let taken = contents.cards(request.kind).map(\.name)
    let study = StudyDocument.picture(
      name: StudyDocument.uniqueName(request.name, existing: taken), pictureName: request.name,
      kind: request.kind, aspect: request.aspect, original: baked.bounds)
    let layer = study.layers[0]
    guard let rect = layer.original else { return "그림을 만들지 못했습니다" }
    let original = await Task.detached(priority: .userInitiated) {
      cropRGBA(baked.rgba, width: size.width, rect: rect.rect)
    }.value
    // 펜슬 자리 파일도 있어야 열 때 그림 레이어로 읽는다. 아직 펜슬로 그린 곳이 없어 비어 있다.
    let picture = PictureFiles(
      rect: rect, original: original, pencil: [UInt8](repeating: 0, count: rect.pixelCount))
    var next = library
    next.addStudy(study.id, to: book.id)
    guard await saveLibrary(next) else { return "그림을 만들지 못했습니다" }
    do {
      try await store.saveStudy(
        study, layers: [layer.id: baked.rgba], pictures: [layer.id: picture])
    } catch {
      return "그림을 만들지 못했습니다: \(error.localizedDescription)"
    }
    await open(.study(study.id))
    return nil
  }

  // MARK: 이름 바꾸기 · 삭제

  func rename(_ card: SketchCard, to name: String) async -> String? {
    do {
      switch card.ref {
      case .character(let old):
        // 예전 설정화는 캐릭터 이름이 곧 폴더 이름이다.
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard new != old else { return nil }
        guard SketchName.isValidCharacterID(new) else {
          return "이름은 비워 둘 수 없고, / : \\ 를 쓸 수 없으며 .으로 시작할 수 없습니다"
        }
        let taken = await store.characterExists(new)
        guard !taken, library.book(containingCharacter: new) == nil else {
          return "「\(new)」은 이미 있는 캐릭터입니다"
        }
        try await store.renameCharacter(old, to: new)
        var next = library
        next.renameCharacter(old, to: new)
        // 서재가 새 이름을 가리키지 못하면 폴더를 되돌린다 — 책에서 그림이 사라지지 않게.
        guard await saveLibrary(next) else {
          try? await store.renameCharacter(new, to: old)
          return "이름을 바꾸지 못했습니다"
        }
      case .study(let id):
        guard let name = SketchName.cleanedName(name) else { return "이름을 적어 주세요" }
        try await store.renameStudy(id, to: name)
      case .scene, .world, .design:
        guard let name = SketchName.cleanedName(name) else { return "이름을 적어 주세요" }
        try await store.renameLegacy(card.ref, to: name)
      }
    } catch {
      return "이름을 바꾸지 못했습니다: \(error.localizedDescription)"
    }
    await refreshContents()
    return nil
  }

  func delete(_ card: SketchCard) async {
    do {
      var next = library
      switch card.ref {
      case .character(let id):
        try await store.deleteLegacy(card.ref)
        next.removeCharacter(id)
      case .scene(let id):
        try await store.deleteLegacy(card.ref)
        next.removeStory(id)
      case .world(let id):
        try await store.deleteLegacy(card.ref)
        next.removeWorld(id)
      case .design(let id):
        try await store.deleteLegacy(card.ref)
        next.removeDesign(id)
      case .study(let id):
        try await store.deleteStudy(id)
        next.removeStudy(id)
      }
      await saveLibrary(next)
    } catch {
      message = "지우지 못했습니다: \(error.localizedDescription)"
    }
    thumbnails[card.ref] = nil
    await refreshContents()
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

  // MARK: 참고 스케치 (명세 6단계)

  private static let lastBookKey = "lastBookID"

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
    // 몇 장씩 나눠 담는다 — 한 번에 다 담으면 그동안 저장소가 묶여 참고 스케치가 빈 채로 남는다.
    // 사이사이 목록을 다시 읽어 담긴 그림부터 보이게 하고, 알림은 끝에 한 번만 모두 센다.
    let items = await store.importItems()
    var summary = ReferenceStore.ImportSummary()
    for start in stride(from: 0, to: items.count, by: Self.importBatchSize) {
      let batch = Array(items[start..<min(start + Self.importBatchSize, items.count)])
      let part = await store.importFiles(batch, into: book.id)
      summary.merge(part)
      if currentBook?.id == book.id, !part.added.isEmpty {
        await references.didAdd(part.added)
      }
    }
    await announce(summary, into: book, refreshed: true)
  }

  private static let importBatchSize = 24

  /// 다른 앱의 「Folio로 열기」 — 어느 탭의 참고인지는 자동으로 나눈다.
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

  /// 지금 연 책으로 들어왔으면 바로 나눈다. 다른 책이면 그 책을 열 때 나눈다.
  /// `refreshed`: 담는 동안 이미 목록을 다시 읽었다.
  private func announce(
    _ summary: ReferenceStore.ImportSummary, into book: Book, refreshed: Bool = false
  ) async {
    guard !summary.isEmpty else { return }
    if !refreshed, currentBook?.id == book.id { await references.didAdd(summary.added) }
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
}
