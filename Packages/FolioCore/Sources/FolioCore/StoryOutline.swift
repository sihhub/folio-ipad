import Foundation

// 명세 7단계 「스토리」와 docs/story-format.md(스토리 파일 형식 1). 앱 밖에서 쓴 글이라, 틀린 곳이 있어도 읽을 수 있는 만큼
// 읽고 무엇이 틀렸는지 줄 번호와 함께 알린다 — 한 줄이 틀렸다고 이야기 전체를 못 보면 안 된다.

/// 스토리 파일의 장(이야기 줄기, `##`).
public struct StoryChapter: Equatable, Sendable, Identifiable {
  public var id: Int
  public var title: String
  public var summary: String?
  /// 제목·속성 줄을 뺀 글.
  public var body: String
  /// `흐름: 없음`이면 false — 이 장의 에피소드는 문서 순서로 흐름에 이어지지 않는다.
  public var inFlow: Bool
  /// 첫 `##`보다 앞에 쓴 에피소드를 담는 「장 없음」.
  public var isUntitled: Bool
  /// 1부터 센 줄 번호. 「장 없음」은 0.
  public var line: Int
  public var episodeIDs: [Int]
}

/// 스토리 파일의 에피소드(`###`).
public struct StoryEpisode: Equatable, Sendable, Identifiable {
  public var id: Int
  public var chapterID: Int
  /// 보이는 제목. 겹친 제목은 둘째부터 「제목 (2)」.
  public var title: String
  public var summary: String?
  public var characters: [String]
  public var places: [String]
  public var when: String?
  /// 제목·속성 줄을 뺀 글(마크다운 그대로).
  public var body: String
  public var openQuestions: [String]
  public var line: Int
  /// 비지 않은 「다음」 줄(「끝」 포함)이 있었는지. 있으면 문서 순서로 잇지 않는다 — 가리킨 에피소드를 하나도 찾지 못했어도.
  public var hasNext = false
}

/// 흐름 화살표 하나.
public struct StoryLink: Equatable, Sendable, Hashable {
  public var from: Int
  public var to: Int
  /// 갈래 이름(`갈래 → 제목`의 앞).
  public var label: String?
  /// 「다음」 없이 문서 순서로 이어진 것.
  public var isImplicit: Bool

  public init(from: Int, to: Int, label: String? = nil, isImplicit: Bool = false) {
    self.from = from
    self.to = to
    self.label = label
    self.isImplicit = isImplicit
  }
}

/// 형식 점검에 뜨는 것.
public struct StoryProblem: Equatable, Sendable, Hashable {
  /// 1부터 센 줄 번호. 파일 전체의 문제는 0.
  public var line: Int
  public var message: String
}

/// 스토리 파일을 읽은 결과.
public struct StoryOutline: Equatable, Sendable {
  public static let formatVersion = 1
  /// 이 형식이 받는 파일 확장자.
  public static let fileExtensions = ["md", "markdown", "txt"]

  /// `#` 작품 제목. 없으면 nil(앱이 책 제목을 쓴다).
  public var title: String?
  /// 첫 장·에피소드보다 앞에 쓴 글.
  public var preface: String
  public var chapters: [StoryChapter]
  /// 문서 순서. `id`는 이 배열의 자리와 같다.
  public var episodes: [StoryEpisode]
  public var links: [StoryLink]
  public var problems: [StoryProblem]

  public init(
    title: String? = nil, preface: String = "", chapters: [StoryChapter] = [],
    episodes: [StoryEpisode] = [], links: [StoryLink] = [], problems: [StoryProblem] = []
  ) {
    self.title = title
    self.preface = preface
    self.chapters = chapters
    self.episodes = episodes
    self.links = links
    self.problems = problems
  }

  public var isEmpty: Bool { episodes.isEmpty && chapters.isEmpty }

  public func chapter(of episode: StoryEpisode) -> StoryChapter { chapters[episode.chapterID] }

  public func incoming(_ episodeID: Int) -> [StoryLink] { links.filter { $0.to == episodeID } }

  public func outgoing(_ episodeID: Int) -> [StoryLink] { links.filter { $0.from == episodeID } }

  /// 흐름 보기에서 맨 아래 줄에 따로 놓는 에피소드: `흐름: 없음`인 장에 있고 어느 화살표에도 닿지 않은 것.
  public func isDetached(_ episodeID: Int) -> Bool {
    let episode = episodes[episodeID]
    guard !chapters[episode.chapterID].inFlow else { return false }
    return !links.contains { $0.from == episodeID || $0.to == episodeID }
  }
}

// MARK: 읽기

extension StoryOutline {
  /// 속성 키(띄어쓰기를 뺀 것) → 뜻.
  private enum Key {
    case summary, characters, places, when, next, open, flow

    init?(_ raw: String) {
      switch StoryOutline.matchKey(raw) {
      case "요약": self = .summary
      case "인물", "등장인물": self = .characters
      case "장소": self = .places
      case "때", "시간": self = .when
      case "다음": self = .next
      case "정할것": self = .open
      case "흐름": self = .flow
      default: return nil
      }
    }
  }

  private struct NextEntry {
    var label: String?
    var target: String
    var line: Int
  }

  /// 읽는 중인 장·에피소드.
  private struct Draft {
    var title: String
    var line: Int
    var properties: [(key: Key, value: String, line: Int)] = []
    var body: [String] = []
  }

  public static func parse(_ text: String) -> StoryOutline {
    var outline = StoryOutline()
    var lines = text.replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
      .components(separatedBy: "\n")
    if let first = lines.first, first.hasPrefix("\u{FEFF}") { lines[0] = String(first.dropFirst()) }

    var preface: [String] = []
    var chapterDrafts: [Draft] = []
    // 에피소드와 그 에피소드가 든 장의 자리(chapterDrafts 안). 「장 없음」은 -1.
    var episodeDrafts: [(draft: Draft, chapter: Int)] = []
    var current: (isEpisode: Bool, index: Int)?
    var inFence = false
    var sawTitle = false

    func append(_ line: String) {
      guard let current else {
        preface.append(line)
        return
      }
      if current.isEpisode {
        episodeDrafts[current.index].draft.body.append(line)
      } else {
        chapterDrafts[current.index].body.append(line)
      }
    }

    for (offset, raw) in lines.enumerated() {
      let number = offset + 1
      let trimmed = raw.trimmingCharacters(in: .whitespaces)
      if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
        inFence.toggle()
        append(raw)
        continue
      }
      if !inFence, let heading = Self.heading(raw) {
        let title = Self.plain(heading.text)
        switch heading.level {
        case 1 where !sawTitle && chapterDrafts.isEmpty && episodeDrafts.isEmpty:
          sawTitle = true
          outline.title = title.isEmpty ? nil : title
          continue
        case 1, 2:
          if heading.level == 1 {
            outline.problems.append(
              StoryProblem(
                line: number, message: "작품 제목(#)은 맨 위에 하나만 씁니다 — 장(##)으로 읽었습니다"))
          }
          chapterDrafts.append(Draft(title: title, line: number))
          current = (false, chapterDrafts.count - 1)
          continue
        case 3:
          episodeDrafts.append(
            (
              Draft(title: title, line: number),
              chapterDrafts.isEmpty ? -1 : chapterDrafts.count - 1
            ))
          current = (true, episodeDrafts.count - 1)
          continue
        default:
          break
        }
      }
      if !inFence, current != nil, let property = Self.property(raw), let key = Key(property.key) {
        if current!.isEpisode {
          episodeDrafts[current!.index].draft.properties.append((key, property.value, number))
        } else {
          chapterDrafts[current!.index].properties.append((key, property.value, number))
        }
        continue
      }
      append(raw)
    }

    outline.preface = Self.joinedBody(preface)

    // 장. 「장 없음」은 쓸 일이 있을 때만 맨 앞에 둔다.
    let needsUntitled = episodeDrafts.contains { $0.chapter == -1 }
    let chapterOffset = needsUntitled ? 1 : 0
    if needsUntitled {
      outline.chapters.append(
        StoryChapter(
          id: 0, title: "장 없음", summary: nil, body: "", inFlow: true, isUntitled: true, line: 0,
          episodeIDs: []))
    }
    for (index, draft) in chapterDrafts.enumerated() {
      var chapter = StoryChapter(
        id: index + chapterOffset, title: draft.title.isEmpty ? "제목 없는 장" : draft.title,
        summary: nil, body: Self.joinedBody(draft.body), inFlow: true, isUntitled: false,
        line: draft.line, episodeIDs: [])
      if draft.title.isEmpty {
        outline.problems.append(StoryProblem(line: draft.line, message: "장 제목이 비어 있습니다"))
      }
      for property in draft.properties {
        switch property.key {
        case .summary: chapter.summary = Self.nonEmpty(property.value)
        case .flow:
          let value = Self.matchKey(property.value)
          if value == "없음" || value == "따로" {
            chapter.inFlow = false
          } else if value != "있음" && value != "이어짐" {
            outline.problems.append(
              StoryProblem(line: property.line, message: "「흐름」은 「없음」만 씁니다: \(property.value)"))
          }
        default:
          outline.problems.append(
            StoryProblem(
              line: property.line, message: "장에는 「요약」·「흐름」만 씁니다 — 에피소드(###) 아래로 옮겨 주세요"))
        }
      }
      outline.chapters.append(chapter)
    }

    // 에피소드.
    var seenTitles: [String: Int] = [:]
    var nextEntries: [[NextEntry]] = []
    var ends: [Bool] = []
    for (index, item) in episodeDrafts.enumerated() {
      let draft = item.draft
      let chapterID = item.chapter + chapterOffset
      var title = draft.title.isEmpty ? "제목 없음" : draft.title
      if draft.title.isEmpty {
        outline.problems.append(StoryProblem(line: draft.line, message: "에피소드 제목이 비어 있습니다"))
      }
      let key = Self.matchKey(title)
      if let count = seenTitles[key] {
        seenTitles[key] = count + 1
        outline.problems.append(
          StoryProblem(
            line: draft.line, message: "에피소드 제목 「\(title)」이 겹칩니다 — 「다음」은 첫 번째로 이어집니다"))
        title += " (\(count + 1))"
      } else {
        seenTitles[key] = 1
      }
      var episode = StoryEpisode(
        id: index, chapterID: chapterID, title: title, summary: nil, characters: [], places: [],
        when: nil, body: Self.joinedBody(draft.body), openQuestions: [], line: draft.line)
      var entries: [NextEntry] = []
      var ended = false
      for property in draft.properties {
        let value = property.value
        switch property.key {
        case .summary: episode.summary = Self.nonEmpty(value)
        case .characters: episode.characters += Self.names(value)
        case .places: episode.places += Self.names(value)
        case .when: episode.when = Self.nonEmpty(value)
        case .open: if let item = Self.nonEmpty(value) { episode.openQuestions.append(item) }
        case .next:
          let entry = Self.nextEntry(value, line: property.line)
          if let entry {
            episode.hasNext = true
            // 갈래 끝에 「끝」을 써도(`포기한다 → 끝`) 그 갈래에서 끝나는 것으로 읽는다.
            if ["끝", "없음"].contains(Self.matchKey(entry.target)) {
              ended = true
            } else {
              entries.append(entry)
            }
          } else {
            outline.problems.append(StoryProblem(line: property.line, message: "「다음」이 비어 있습니다"))
          }
        case .flow:
          outline.problems.append(
            StoryProblem(line: property.line, message: "「흐름」은 장(##) 아래에 씁니다"))
        }
      }
      outline.episodes.append(episode)
      outline.chapters[chapterID].episodeIDs.append(index)
      nextEntries.append(entries)
      ends.append(ended)
    }

    outline.links = Self.links(
      outline: outline, nextEntries: nextEntries, ends: ends, problems: &outline.problems)

    if outline.episodes.isEmpty {
      outline.problems.append(
        StoryProblem(line: 0, message: "에피소드(###)가 없습니다 — 에피소드 제목은 「### 제목」으로 씁니다"))
    }
    outline.problems.sort { $0.line < $1.line }
    return outline
  }

  private static func links(
    outline: StoryOutline, nextEntries: [[NextEntry]], ends: [Bool], problems: inout [StoryProblem]
  ) -> [StoryLink] {
    // 겹친 제목은 첫 번째로 잇는다.
    var byTitle: [String: Int] = [:]
    for episode in outline.episodes {
      let key = matchKey(episode.title)
      if byTitle[key] == nil { byTitle[key] = episode.id }
    }
    var result: [StoryLink] = []
    var seen = Set<[Int]>()
    func add(_ link: StoryLink) {
      guard seen.insert([link.from, link.to]).inserted else { return }
      result.append(link)
    }
    let flowing = outline.episodes.filter { outline.chapters[$0.chapterID].inFlow }.map(\.id)
    for episode in outline.episodes {
      let entries = nextEntries[episode.id]
      if !entries.isEmpty {
        for entry in entries {
          guard let target = byTitle[matchKey(stripLink(entry.target))] else {
            problems.append(
              StoryProblem(line: entry.line, message: "「다음」의 에피소드 「\(entry.target)」를 찾지 못했습니다"))
            continue
          }
          guard target != episode.id else {
            problems.append(StoryProblem(line: entry.line, message: "에피소드가 자기 자신으로 이어집니다"))
            continue
          }
          add(StoryLink(from: episode.id, to: target, label: entry.label))
        }
        continue
      }
      guard !ends[episode.id], outline.chapters[episode.chapterID].inFlow,
        let position = flowing.firstIndex(of: episode.id), position + 1 < flowing.count
      else { continue }
      add(StoryLink(from: episode.id, to: flowing[position + 1], isImplicit: true))
    }
    return result
  }

  // MARK: 줄 읽기

  private static func heading(_ line: String) -> (level: Int, text: String)? {
    guard line.hasPrefix("#") else { return nil }
    let level = line.prefix { $0 == "#" }.count
    guard level <= 6 else { return nil }
    let rest = line.dropFirst(level)
    // `#제목`처럼 띄어쓰기 없는 줄은 해시태그일 수 있어 제목으로 읽지 않는다.
    guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
    var text = rest.trimmingCharacters(in: .whitespaces)
    // 닫는 `#`(`## 제목 ##`)을 뗀다.
    while text.hasSuffix("#") { text.removeLast() }
    return (level, text.trimmingCharacters(in: .whitespaces))
  }

  /// `- 키: 값`. 키 앞뒤의 굵게 표시(`**인물**:`)도 받는다.
  private static func property(_ line: String) -> (key: String, value: String)? {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    guard let bullet = trimmed.first, "-*+".contains(bullet) else { return nil }
    let rest = trimmed.dropFirst()
    guard rest.first == " " || rest.first == "\t" else { return nil }
    let item = rest.trimmingCharacters(in: .whitespaces)
    guard let colon = item.firstIndex(where: { $0 == ":" || $0 == "：" }) else { return nil }
    let key = String(item[..<colon])
    var value = String(item[item.index(after: colon)...])
    // `**인물:** 리안`처럼 굵게가 콜론 뒤에서 닫히는 꼴.
    if value.hasPrefix("**") { value.removeFirst(2) }
    guard key.count <= 12 else { return nil }
    return (key, value.trimmingCharacters(in: .whitespaces))
  }

  private static func nextEntry(_ value: String, line: Int) -> NextEntry? {
    let text = plain(value)
    for arrow in ["→", "->", "=>"] {
      if let range = text.range(of: arrow) {
        let label = text[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
        let target = text[range.upperBound...].trimmingCharacters(in: .whitespaces)
        guard !target.isEmpty else { return nil }
        return NextEntry(label: label.isEmpty ? nil : label, target: target, line: line)
      }
    }
    guard !text.isEmpty else { return nil }
    return NextEntry(label: nil, target: text, line: line)
  }

  /// 이름 목록. 쉼표·가운뎃점으로 나눈다.
  private static func names(_ value: String) -> [String] {
    plain(value)
      .components(separatedBy: CharacterSet(charactersIn: ",、·，"))
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
  }

  /// 굵게·코드 표시를 뗀 글.
  static func plain(_ text: String) -> String {
    var result = text
    for mark in ["**", "__", "`"] { result = result.replacingOccurrences(of: mark, with: "") }
    return result.trimmingCharacters(in: .whitespaces)
  }

  /// Obsidian식 `[[제목]]`.
  private static func stripLink(_ text: String) -> String {
    guard text.hasPrefix("[["), text.hasSuffix("]]") else { return text }
    return String(text.dropFirst(2).dropLast(2))
  }

  /// 제목·키를 맞춰 볼 때: 띄어쓰기·굵게 표시·대소문자를 따지지 않는다.
  static func matchKey(_ text: String) -> String {
    plain(text).lowercased().filter { !$0.isWhitespace }
  }

  private static func nonEmpty(_ text: String) -> String? {
    let value = plain(text)
    return value.isEmpty ? nil : value
  }

  /// 앞뒤 빈 줄을 뗀 본문.
  private static func joinedBody(_ lines: [String]) -> String {
    var slice = lines[...]
    while let first = slice.first, first.trimmingCharacters(in: .whitespaces).isEmpty {
      slice = slice.dropFirst()
    }
    while let last = slice.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
      slice = slice.dropLast()
    }
    return slice.joined(separator: "\n")
  }
}
