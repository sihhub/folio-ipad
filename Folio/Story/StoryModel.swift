import FolioCore
import Foundation
import Observation

/// 상세 판에 연 것.
enum StorySelection: Equatable, Hashable {
  /// 가운데 작품 제목.
  case work
  case chapter(Int)
  case episode(Int)
}

/// 보기가 화면 가운데로 옮길 것. `stamp`가 바뀔 때마다 옮긴다(같은 것을 다시 눌러도).
struct StoryFocus: Equatable {
  var selection: StorySelection
  var stamp: Int
}

/// 뒤에서 파일을 읽은 결과.
nonisolated enum StoryReadOutcome: Sendable {
  case read(text: String, fileName: String, bookmark: Data)
  case failed(String)

  static func run(_ work: () throws -> (text: String, fileName: String, bookmark: Data)) -> Self {
    do {
      let value = try work()
      return .read(text: value.text, fileName: value.fileName, bookmark: value.bookmark)
    } catch {
      return .failed(error.localizedDescription)
    }
  }
}

enum StoryViewKind: String, CaseIterable, Identifiable {
  case mindMap, flow
  var id: Self { self }

  var title: String {
    switch self {
    case .mindMap: "마인드맵"
    case .flow: "스토리 흐름"
    }
  }
}

/// 지금 책의 스토리(명세 7단계). 스토리 파일을 읽기만 한다 — 고치지 않는다.
@Observable
final class StoryModel {
  enum Source: Equatable {
    case none
    /// 파일 앱의 파일을 이어 두었다.
    case linked(fileName: String)
    /// 「예시로 둘러보기」 — 저장하지 않는다.
    case example
  }

  private(set) var bookID: String?
  private(set) var source: Source = .none
  private(set) var outline: StoryOutline?
  /// 이어 둔 파일을 마지막으로 읽은 때.
  private(set) var readAt: Date?
  /// 이어 둔 파일을 읽지 못해 사본을 보이는 중이면 그 까닭.
  private(set) var linkProblem: String?
  var view: StoryViewKind = .mindMap
  var selection: StorySelection?
  private(set) var focus: StoryFocus?
  var picking = false
  /// 공유 시트로 건넬 예시 파일.
  var exportURL: URL?
  @ObservationIgnored private var text: String?
  @ObservationIgnored private var bookmark: Data?
  /// 책을 바꾸면 늘린다 — 앞 책을 읽던 결과가 새 책에 들어오지 않게.
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var focusStamp = 0
  @ObservationIgnored private var isReading = false

  var hasStory: Bool { outline != nil }

  // MARK: 읽기

  /// 책을 열 때. 사본을 먼저 보이고, 이어 둔 파일을 다시 읽는다.
  func load(bookID: String) async {
    if self.bookID != bookID {
      self.bookID = bookID
      generation += 1
      reset()
      let saved = await Task.detached { StoryStore.load(bookID: bookID) }.value
      guard self.bookID == bookID else { return }
      bookmark = saved.bookmark
      readAt = saved.readAt
      if let text = saved.text, saved.bookmark != nil {
        show(text)
        source = .linked(fileName: saved.fileName ?? "스토리 파일")
      }
    }
    await refresh()
  }

  private func reset() {
    source = .none
    outline = nil
    text = nil
    bookmark = nil
    readAt = nil
    linkProblem = nil
    selection = nil
    focus = nil
  }

  /// 이어 둔 파일을 다시 읽는다. 글이 바뀌었을 때만 다시 그린다.
  func refresh() async {
    guard let bookID, let bookmark, !isReading else { return }
    isReading = true
    defer { isReading = false }
    let generation = generation
    let result = await Task.detached {
      StoryReadOutcome.run { try StoryStore.read(bookmark: bookmark) }
    }
    .value
    guard generation == self.generation else { return }
    switch result {
    case .read(let text, let fileName, let fresh):
      linkProblem = nil
      let now = Date()
      readAt = now
      source = .linked(fileName: fileName)
      self.bookmark = fresh
      let changed = text != self.text
      if changed { show(text) }
      if changed || fresh != bookmark {
        try? await Task.detached {
          try StoryStore.save(
            text: text, bookmark: fresh, fileName: fileName, readAt: now, bookID: bookID)
        }.value
      }
    case .failed(let reason):
      linkProblem = reason
    }
  }

  private func show(_ text: String) {
    self.text = text
    let outline = StoryOutline.parse(text)
    self.outline = outline
    // 고친 파일에서 사라진 것을 가리키고 있으면 닫는다.
    switch selection {
    case .chapter(let id) where id >= outline.chapters.count: selection = nil
    case .episode(let id) where id >= outline.episodes.count: selection = nil
    default: break
    }
  }

  // MARK: 잇기

  /// 파일 앱에서 고른 파일을 잇는다. 실패하면 그 까닭.
  func link(_ url: URL) async -> String? {
    guard let bookID else { return nil }
    let generation = generation
    let result = await Task.detached {
      StoryReadOutcome.run { try StoryStore.read(bookmark: StoryStore.bookmark(for: url)) }
    }.value
    guard generation == self.generation else { return nil }
    switch result {
    case .read(let text, let fileName, let mark):
      let now = Date()
      do {
        try await Task.detached {
          try StoryStore.save(
            text: text, bookmark: mark, fileName: fileName, readAt: now, bookID: bookID)
        }.value
      } catch {
        return "스토리 파일을 잇지 못했습니다: \(error.localizedDescription)"
      }
      bookmark = mark
      readAt = now
      linkProblem = nil
      selection = nil
      source = .linked(fileName: fileName)
      show(text)
      return outline?.episodes.isEmpty == true
        ? "에피소드(### 제목)를 찾지 못했습니다 — 「형식 점검」을 봐 주세요" : nil
    case .failed(let reason):
      return "스토리 파일을 읽지 못했습니다: \(reason)"
    }
  }

  /// 「스토리 파일 빼기」. 사용자의 파일은 그대로 둔다.
  func unlink() async {
    guard let bookID else { return }
    generation += 1
    try? await Task.detached { try StoryStore.remove(bookID: bookID) }.value
    reset()
  }

  func showExample() {
    generation += 1
    reset()
    source = .example
    show(StoryOutline.exampleText)
  }

  /// 예시를 닫고 책의 스토리(이어 둔 파일이 있으면 그것)로 돌아간다.
  func closeExample() async {
    guard let bookID else { return }
    self.bookID = nil
    await load(bookID: bookID)
  }

  func exportExample() {
    exportURL = try? StoryStore.writeExample()
  }

  // MARK: 고르기

  /// 상세 판을 열고 보기를 그쪽으로 옮긴다.
  func select(_ next: StorySelection?, move: Bool = false) {
    selection = next
    guard move, let next else { return }
    focusStamp += 1
    focus = StoryFocus(selection: next, stamp: focusStamp)
  }
}
