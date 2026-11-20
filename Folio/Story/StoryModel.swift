import FolioCore
import Foundation
import Observation

/// 위쪽 전환 「마인드맵 | 스토리 흐름 | 장면 모음」.
enum StoryViewKind: String, CaseIterable, Identifiable {
  case mindMap, flow, scenes
  var id: Self { self }

  var title: String {
    switch self {
    case .mindMap: "마인드맵"
    case .flow: "스토리 흐름"
    case .scenes: "장면 모음"
    }
  }
}

/// 「＋ 포인트」가 붙일 장. 고르지 않았으면 마지막 장(없으면 「장 없음」).
enum StoryChapterPick: Equatable {
  case untitled
  case chapter(String)
}

/// 보기가 화면 가운데로 옮길 포인트. `stamp`가 바뀔 때마다 옮긴다(같은 것을 다시 골라도).
struct StoryFocus: Equatable {
  var pointID: String
  var stamp: Int
}

/// 가져온 글 파일 — 바꾸기 전에 확인을 받는 동안 쥐고 있다.
struct StoryImport: Equatable {
  var fileName: String
  var story: Story
  var problems: [StoryProblem]
}

/// 길게 눌러 고른 일의 이름 입력·확인 창.
enum StoryPrompt: Equatable, Identifiable {
  case newChapter
  case renameChapter(String)
  case deleteChapter(String)
  case renamePoint(String)
  case deletePoint(String)
  case renameScene(SketchCard)
  case deleteScene(SketchCard)
  case replaceStory(StoryImport)

  var id: String {
    switch self {
    case .newChapter: "newChapter"
    case .renameChapter(let id): "renameChapter-\(id)"
    case .deleteChapter(let id): "deleteChapter-\(id)"
    case .renamePoint(let id): "renamePoint-\(id)"
    case .deletePoint(let id): "deletePoint-\(id)"
    case .renameScene(let card): "renameScene-\(card.id)"
    case .deleteScene(let card): "deleteScene-\(card.id)"
    case .replaceStory(let pending): "replace-\(pending.fileName)"
    }
  }
}

/// 지금 책의 스토리(명세 7단계). 앱 안에서 짜고 고친다 — 글 파일은 가져오기·내보내기 때만 쓴다.
@Observable
final class StoryModel {
  private(set) var bookID: String?
  private(set) var story = Story()
  private(set) var isLoaded = false
  var view: StoryViewKind = .mindMap
  /// 장면 모음 아래의 「내 장면 | 참고 스케치」.
  var showsReferenceScenes = false
  var pickedChapter: StoryChapterPick?
  /// 화면 전체로 연 포인트 상세.
  private(set) var detailPointID: String?
  private(set) var focus: StoryFocus?
  /// 「글 파일 가져오기」의 파일 고르기.
  var picking = false
  /// 공유 시트로 건넬 파일.
  var exportURL: URL?
  /// 마지막으로 가져온 파일의 형식 점검(줄 번호와 함께).
  private(set) var problems: [StoryProblem] = []
  var showsProblems = false
  var prompt: StoryPrompt?
  var promptText = ""
  /// 알림(아래에 잠깐 뜨는 글).
  @ObservationIgnored var notify: (String) -> Void = { _ in }
  /// 책을 바꾸면 늘린다 — 앞 책을 읽던 결과가 새 책에 들어오지 않게.
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var focusStamp = 0
  @ObservationIgnored private var dirty = false
  @ObservationIgnored private var pendingSave: Task<Void, Never>?
  @ObservationIgnored private var writing: Task<Void, Never>?

  init() {
    #if DEBUG
      if let demo = ScreenDemo.current, demo.references, demo.tab == .story {
        view = .scenes
        showsReferenceScenes = true
      }
    #endif
  }

  var detailPoint: Story.Point? { detailPointID.flatMap { story.point($0) } }

  // MARK: 열기 · 저장

  /// 책을 열 때. 이어 두기 시절의 스토리 파일은 여기서 한 번 가져온다.
  func load(bookID: String) async {
    guard self.bookID != bookID || !isLoaded else { return }
    await flush()
    self.bookID = bookID
    generation += 1
    let generation = generation
    isLoaded = false
    story = Story()
    detailPointID = nil
    pickedChapter = nil
    focus = nil
    problems = []
    prompt = nil
    let opened = await Task.detached { StoryStore.open(bookID: bookID) }.value
    guard generation == self.generation else { return }
    isLoaded = true
    switch opened {
    case .empty:
      break
    case .loaded(let loaded):
      story = loaded
    case .migrated(let migrated, let problems, let fromCopy):
      story = migrated
      self.problems = problems
      notify(
        fromCopy
          ? "이어 두었던 스토리 파일을 읽지 못해, 마지막으로 읽은 사본으로 앱 안의 스토리를 만들었습니다"
          : "이어 두었던 스토리 파일을 앱 안의 스토리로 옮겼습니다 — 이제 앱에서 고칩니다")
    case .unreadable(let aside):
      notify("스토리를 읽지 못해 「\(aside.lastPathComponent)」로 따로 두었습니다")
    }
  }

  /// 책에 없는 장면(지우다 멈춘 것)을 스토리에서 뺀다.
  func keepScenes(_ existing: Set<String>) {
    change { $0.keepScenes(existing) }
  }

  /// 바꾸고 저장한다. 글자를 쓰는 동안은 잠시 모았다가 쓴다.
  private func change(debounce: Bool = false, _ body: (inout Story) -> Void) {
    var next = story
    body(&next)
    guard next != story else { return }
    story = next
    dirty = true
    pendingSave?.cancel()
    pendingSave = Task { [weak self] in
      if debounce {
        try? await Task.sleep(for: .seconds(0.6))
        if Task.isCancelled { return }
      }
      await self?.flush()
    }
  }

  /// 쓰지 않은 것을 쓴다. 쓰기는 차례대로 한다 — 늦게 끝난 옛 쓰기가 새 것을 덮지 않게.
  func flush() async {
    pendingSave?.cancel()
    pendingSave = nil
    guard dirty, let bookID else {
      await writing?.value
      return
    }
    dirty = false
    let snapshot = story
    let previous = writing
    let task = Task.detached(priority: .utility) { () -> String? in
      await previous?.value
      do {
        try StoryStore.save(snapshot, bookID: bookID)
        return nil
      } catch {
        return error.localizedDescription
      }
    }
    writing = Task { _ = await task.value }
    if let failure = await task.value { notify("스토리를 저장하지 못했습니다: \(failure)") }
  }

  // MARK: 상세 · 가운데로

  /// 책을 떠날 때 — 다시 열면 보기부터 보인다.
  func leaveBook() async {
    detailPointID = nil
    await flush()
  }

  func openDetail(_ pointID: String) {
    guard story.point(pointID) != nil else { return }
    detailPointID = pointID
  }

  /// 「‹ 스토리」 — 보기는 그 포인트를 가운데로 옮긴다.
  func closeDetail() {
    guard let id = detailPointID else { return }
    detailPointID = nil
    focusStamp += 1
    focus = StoryFocus(pointID: id, stamp: focusStamp)
    Task { await flush() }
  }

  /// 보기가 가운데로 옮긴 뒤.
  func didFocus() { focus = nil }

  // MARK: 장 · 포인트

  /// 「＋ 포인트」가 붙일 장(nil은 「장 없음」).
  var targetChapterID: String? {
    switch pickedChapter {
    case .untitled: nil
    case .chapter(let id) where story.chapter(id) != nil: id
    default: story.chapters.last?.id
    }
  }

  /// 「＋ 포인트」·「첫 포인트 만들기」 — 붙이고 바로 상세로 간다.
  func addPoint() {
    var made: Story.Point?
    change { made = $0.addPoint(to: targetChapterID) }
    if let made { detailPointID = made.id }
  }

  func pick(_ chapter: StoryChapterPick?) { pickedChapter = chapter }

  func addChapter(_ title: String) {
    var made: Story.Chapter?
    change { made = $0.addChapter(title: title) }
    if let made { pickedChapter = .chapter(made.id) }
  }

  func renameChapter(_ id: String, to title: String) { change { $0.renameChapter(id, to: title) } }

  func deleteChapter(_ id: String) {
    change { $0.deleteChapter(id) }
    if pickedChapter == .chapter(id) { pickedChapter = nil }
  }

  func renamePoint(_ id: String, to title: String) { change { $0.renamePoint(id, to: title) } }

  func movePoint(_ id: String, by offset: Int) { change { $0.movePoint(id, by: offset) } }

  func setChapter(_ pointID: String, to chapterID: String?) {
    change { $0.setChapter(pointID, to: chapterID) }
  }

  func deletePoint(_ id: String) {
    if detailPointID == id { detailPointID = nil }
    change { $0.deletePoint(id) }
  }

  /// 갈래 이름을 쓰는 동안은 저장을 모은다(`debounce`).
  func setNext(
    _ pointID: String, to next: [Story.Next], endsFlow: Bool = false, debounce: Bool = false
  ) {
    change(debounce: debounce) { $0.setNext(pointID, to: next, endsFlow: endsFlow) }
  }

  /// 메모 한 칸 — 쓰는 동안 저장을 모은다.
  func setNotes(_ pointID: String, _ edit: (inout Story.Notes) -> Void) {
    guard var notes = story.point(pointID)?.notes else { return }
    edit(&notes)
    change(debounce: true) { $0.setNotes(pointID, notes) }
  }

  // MARK: 장면

  /// nil이면 「포인트 없는 장면」으로.
  func moveScene(_ sceneID: String, to pointID: String?) {
    change { $0.moveScene(sceneID, to: pointID) }
  }

  func reorderScene(_ sceneID: String, before other: String?) {
    change { $0.reorderScene(sceneID, before: other) }
  }

  func detachScene(_ sceneID: String) { change { $0.detachScene(sceneID) } }

  // MARK: 가져오기 · 내보내기

  /// 「글 파일 가져오기」에서 고른 파일. 스토리에 포인트가 이미 있으면 바꾸기 전에 확인한다.
  func importFile(_ url: URL) async {
    let generation = generation
    let result = await Task.detached { () -> Result<String, Error> in
      Result { try StoryStore.read(url) }
    }.value
    guard generation == self.generation else { return }
    switch result {
    case .success(let text):
      prepareImport(text, fileName: url.lastPathComponent)
    case .failure(let error):
      notify("글 파일을 읽지 못했습니다: \(error.localizedDescription)")
    }
  }

  func prepareImport(_ text: String, fileName: String) {
    let outline = StoryOutline.parse(text)
    let imported = Story.imported(from: outline)
    guard !imported.isEmpty else {
      problems = outline.problems
      showsProblems = !problems.isEmpty
      notify("「\(fileName)」에서 장·포인트를 찾지 못했습니다 — 포인트 제목은 「### 제목」으로 씁니다")
      return
    }
    let pending = StoryImport(fileName: fileName, story: imported, problems: outline.problems)
    if story.points.isEmpty {
      apply(pending)
    } else {
      prompt = .replaceStory(pending)
    }
  }

  func apply(_ pending: StoryImport) {
    detailPointID = nil
    pickedChapter = nil
    change { $0 = $0.replaced(by: pending.story) }
    problems = pending.problems
    showsProblems = !problems.isEmpty
    notify("「\(pending.fileName)」에서 포인트 \(pending.story.points.count)개를 가져왔습니다")
  }

  func exportStory(fallbackTitle: String) {
    let title = story.title ?? fallbackTitle
    do {
      exportURL = try StoryStore.writeShared(
        story.exportText(fallbackTitle: fallbackTitle), named: title)
    } catch {
      notify("글 파일을 만들지 못했습니다: \(error.localizedDescription)")
    }
  }

  func exportExample() {
    do {
      exportURL = try StoryStore.writeExample()
    } catch {
      notify("예시 파일을 만들지 못했습니다: \(error.localizedDescription)")
    }
  }

  #if DEBUG
    /// 시연: 확인 없이 바꾼다(빈 스토리로도).
    func replaceForDemo(_ text: String?) {
      detailPointID = nil
      problems = []
      guard let text else {
        change { $0 = Story() }
        return
      }
      let outline = StoryOutline.parse(text)
      change { $0 = $0.replaced(by: Story.imported(from: outline)) }
      problems = outline.problems
    }
  #endif
}
