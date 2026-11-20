import Foundation

// 명세 7단계 「스토리」 — 앱 안에서 짜고 고치는 스토리. 책 하나에 스토리 하나이고, 저장 형식은 앱 내부용이다(약속이 아니다).
// 포인트는 이름이 아니라 id로 가리킨다 — 이름을 바꿔도 장면과 흐름이 그대로다. 스토리 파일(docs/story-format.md, 형식 1)은
// 가져오기·내보내기 때만 쓴다.

public struct Story: Codable, Equatable, Sendable {
  public static let version = 1

  /// 장(이야기 줄기). 「장 없음」은 장이 아니라 `Point.chapterID == nil`이다.
  public struct Chapter: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    /// 스토리 파일에서 온 장 요약·글. 앱에서는 고치지 않고, 내보낼 때 그대로 쓴다.
    public var summary: String
    public var body: String
    /// `흐름: 없음`이면 false — 이 장의 포인트는 장 안 순서로 흐름에 이어지지 않는다.
    public var inFlow: Bool

    public init(
      id: String = Story.makeID(), title: String, summary: String = "", body: String = "",
      inFlow: Bool = true
    ) {
      self.id = id
      self.title = title
      self.summary = summary
      self.body = body
      self.inFlow = inFlow
    }
  }

  /// 「다음」 하나: 이어질 포인트와 갈래 이름.
  public struct Next: Codable, Equatable, Sendable, Hashable {
    public var pointID: String
    /// 비면 이름 없는 화살표.
    public var label: String

    public init(pointID: String, label: String = "") {
      self.pointID = pointID
      self.label = label
    }
  }

  /// 메모. 모두 비어 있어도 된다 — 장면 그림만으로도 이야기를 짠다.
  public struct Notes: Codable, Equatable, Sendable {
    public var summary: String
    /// 여러 줄 글. 스토리 파일의 굵게·기울임·목록 표시는 글자 그대로 둔다.
    public var body: String
    /// 쓴 그대로 둔다(쉼표로 나눈 이름들) — 쓰는 도중의 쉼표가 사라지지 않게.
    public var characters: String
    public var places: String
    public var when: String
    /// 한 줄에 하나.
    public var openQuestions: String

    public init(
      summary: String = "", body: String = "", characters: String = "", places: String = "",
      when: String = "", openQuestions: String = ""
    ) {
      self.summary = summary
      self.body = body
      self.characters = characters
      self.places = places
      self.when = when
      self.openQuestions = openQuestions
    }

    private enum CodingKeys: String, CodingKey {
      case summary, body, characters, places, when, openQuestions
    }

    public init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      func text(_ key: CodingKeys) throws -> String {
        try c.decodeIfPresent(String.self, forKey: key) ?? ""
      }
      self.init(
        summary: try text(.summary), body: try text(.body), characters: try text(.characters),
        places: try text(.places), when: try text(.when), openQuestions: try text(.openQuestions))
    }

    public var isEmpty: Bool {
      [summary, body, characters, places, when, openQuestions].allSatisfy {
        $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      }
    }

    /// 인물·장소를 이름 목록으로(스토리 파일과 같은 구분자).
    public static func names(_ text: String) -> [String] {
      text.components(separatedBy: CharacterSet(charactersIn: ",、·，"))
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
    }

    public var questionLines: [String] {
      openQuestions.components(separatedBy: "\n")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
    }
  }

  /// 포인트(에피소드).
  public struct Point: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    /// nil이면 「장 없음」.
    public var chapterID: String?
    /// 비어 있으면 장 안 순서대로 다음 포인트로 이어진다(`endsFlow`가 아니면).
    public var next: [Next]
    /// 「다음」을 정했지만 이어지는 곳이 없다(스토리 파일의 `다음: 끝`). `next`가 있으면 쓰지 않는다.
    public var endsFlow: Bool
    public var notes: Notes
    /// 장면 id(`Stories/<id>/`) 순서.
    public var sceneIDs: [String]

    public init(
      id: String = Story.makeID(), title: String, chapterID: String? = nil, next: [Next] = [],
      endsFlow: Bool = false, notes: Notes = Notes(), sceneIDs: [String] = []
    ) {
      self.id = id
      self.title = title
      self.chapterID = chapterID
      self.next = next
      self.endsFlow = endsFlow
      self.notes = notes
      self.sceneIDs = sceneIDs
    }

    private enum CodingKeys: String, CodingKey {
      case id, title, chapterID, next, endsFlow, notes, sceneIDs
    }

    public init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      self.init(
        id: try c.decode(String.self, forKey: .id),
        title: try c.decode(String.self, forKey: .title),
        chapterID: try c.decodeIfPresent(String.self, forKey: .chapterID),
        next: try c.decodeIfPresent([Next].self, forKey: .next) ?? [],
        endsFlow: try c.decodeIfPresent(Bool.self, forKey: .endsFlow) ?? false,
        notes: try c.decodeIfPresent(Notes.self, forKey: .notes) ?? Notes(),
        sceneIDs: try c.decodeIfPresent([String].self, forKey: .sceneIDs) ?? [])
    }
  }

  /// 흐름 화살표 하나.
  public struct Link: Equatable, Sendable, Hashable {
    public var from: String
    public var to: String
    public var label: String?
    /// 「다음」 없이 장 안 순서로 이어진 것.
    public var isImplicit: Bool
  }

  public var version: Int
  /// 작품 제목. 없으면 책 제목을 쓴다.
  public var title: String?
  /// 스토리 파일에서 첫 장·포인트보다 앞에 쓴 글. 내보낼 때 그대로 쓴다.
  public var preface: String
  public var chapters: [Chapter]
  /// 같은 장 안에서는 이 배열의 순서가 장 안 순서다.
  public var points: [Point]

  public init(
    title: String? = nil, preface: String = "", chapters: [Chapter] = [], points: [Point] = []
  ) {
    version = Self.version
    self.title = title
    self.preface = preface
    self.chapters = chapters
    self.points = points
  }

  private enum CodingKeys: String, CodingKey {
    case version, title, preface, chapters, points
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      title: try c.decodeIfPresent(String.self, forKey: .title),
      preface: try c.decodeIfPresent(String.self, forKey: .preface) ?? "",
      chapters: try c.decodeIfPresent([Chapter].self, forKey: .chapters) ?? [],
      points: try c.decodeIfPresent([Point].self, forKey: .points) ?? [])
    version = try c.decodeIfPresent(Int.self, forKey: .version) ?? Self.version
  }

  public static func makeID() -> String { UUID().uuidString.lowercased() }

  public var isEmpty: Bool { points.isEmpty && chapters.isEmpty }

  // MARK: 찾기

  public func point(_ id: String) -> Point? { points.first { $0.id == id } }

  public func chapter(_ id: String?) -> Chapter? {
    guard let id else { return nil }
    return chapters.first { $0.id == id }
  }

  /// 「장 없음」(nil) 또는 그 장의 포인트, 장 안 순서.
  public func points(in chapterID: String?) -> [Point] {
    points.filter { $0.chapterID == chapterID }
  }

  /// 문서 순서: 「장 없음」의 포인트가 먼저(스토리 파일의 첫 `##`보다 앞), 그다음 장 순서대로 장 안 순서.
  public var orderedPoints: [Point] {
    chapters.reduce(points(in: nil)) { $0 + points(in: $1.id) }
  }

  public func point(containingScene sceneID: String) -> Point? {
    points.first { $0.sceneIDs.contains(sceneID) }
  }

  /// 책의 장면 중 어느 포인트에도 들지 않은 것(「포인트 없는 장면」), 책의 순서대로.
  /// 「장면 스케치」 탭 시절의 장면도 여기로 온다 — 따로 옮겨 적지 않아도 그림·구도가 그대로 보인다.
  public func looseSceneIDs(in bookSceneIDs: [String]) -> [String] {
    let placed = Set(points.flatMap(\.sceneIDs))
    return bookSceneIDs.filter { !placed.contains($0) }
  }

  private func inFlow(_ point: Point) -> Bool { chapter(point.chapterID)?.inFlow ?? true }

  /// 흐름 화살표. 「다음」을 정하지 않은 포인트는 문서 순서로 다음 포인트에 이어진다(장을 넘어서도, 스토리 파일과 같은 규칙).
  /// `흐름: 없음`인 장의 포인트는 문서 순서로 잇지 않고 건너뛴다.
  public var links: [Link] {
    let ordered = orderedPoints
    let ids = Set(ordered.map(\.id))
    let flowing = ordered.filter(inFlow).map(\.id)
    var result: [Link] = []
    var seen = Set<[String]>()
    for point in ordered {
      if !point.next.isEmpty {
        for next in point.next where next.pointID != point.id && ids.contains(next.pointID) {
          guard seen.insert([point.id, next.pointID]).inserted else { continue }
          result.append(
            Link(
              from: point.id, to: next.pointID, label: next.label.isEmpty ? nil : next.label,
              isImplicit: false))
        }
        continue
      }
      guard !point.endsFlow, inFlow(point), let position = flowing.firstIndex(of: point.id),
        position + 1 < flowing.count
      else { continue }
      let target = flowing[position + 1]
      guard seen.insert([point.id, target]).inserted else { continue }
      result.append(Link(from: point.id, to: target, label: nil, isImplicit: true))
    }
    return result
  }

  /// 「다음」을 정하지 않았을 때 장 안 순서로 이어질 포인트.
  public func implicitNext(of pointID: String) -> Point? {
    guard let point = point(pointID), inFlow(point) else { return nil }
    let flowing = orderedPoints.filter(inFlow)
    guard let i = flowing.firstIndex(where: { $0.id == pointID }), i + 1 < flowing.count else {
      return nil
    }
    return flowing[i + 1]
  }

  // MARK: 고치기

  /// 「포인트 N」 — 이미 쓴 가장 큰 N과 포인트 수 중 큰 것 다음.
  public var newPointTitle: String {
    let numbers = points.compactMap { point -> Int? in
      guard point.title.hasPrefix("포인트 ") else { return nil }
      return Int(point.title.dropFirst(4))
    }
    return "포인트 \(max(numbers.max() ?? 0, points.count) + 1)"
  }

  /// 「N장」.
  public var newChapterTitle: String { "\(chapters.count + 1)장" }

  /// 그 장(nil은 「장 없음」) 끝에 붙인다.
  @discardableResult
  public mutating func addPoint(to chapterID: String?, title: String? = nil) -> Point {
    let chapterID = chapter(chapterID)?.id
    let point = Point(title: Self.cleaned(title ?? "") ?? newPointTitle, chapterID: chapterID)
    points.append(point)
    return point
  }

  @discardableResult
  public mutating func addChapter(title: String) -> Chapter? {
    guard let title = Self.cleaned(title) else { return nil }
    let chapter = Chapter(title: title)
    chapters.append(chapter)
    return chapter
  }

  @discardableResult
  public mutating func renamePoint(_ id: String, to title: String) -> Bool {
    guard let title = Self.cleaned(title), let i = pointIndex(id) else { return false }
    points[i].title = title
    return true
  }

  @discardableResult
  public mutating func renameChapter(_ id: String, to title: String) -> Bool {
    guard let title = Self.cleaned(title), let i = chapters.firstIndex(where: { $0.id == id })
    else { return false }
    chapters[i].title = title
    return true
  }

  /// 장을 지운다. 남은 포인트는 「장 없음」으로 간다(장면·메모는 그대로).
  public mutating func deleteChapter(_ id: String) {
    chapters.removeAll { $0.id == id }
    for i in points.indices where points[i].chapterID == id { points[i].chapterID = nil }
  }

  /// 포인트를 지운다. 그 포인트의 장면은 「포인트 없는 장면」이 되고, 이 포인트로 오던 「다음」은 빠진다.
  public mutating func deletePoint(_ id: String) {
    points.removeAll { $0.id == id }
    for i in points.indices { points[i].next.removeAll { $0.pointID == id } }
  }

  public func canMove(_ id: String, by offset: Int) -> Bool {
    guard let point = point(id) else { return false }
    let siblings = points(in: point.chapterID).map(\.id)
    guard let i = siblings.firstIndex(of: id) else { return false }
    return siblings.indices.contains(i + offset)
  }

  /// 장 안에서 앞(-1)·뒤(+1)로.
  @discardableResult
  public mutating func movePoint(_ id: String, by offset: Int) -> Bool {
    guard offset != 0, canMove(id, by: offset), let point = point(id) else { return false }
    let siblings = points(in: point.chapterID).map(\.id)
    let i = siblings.firstIndex(of: id)!
    let other = siblings[i + offset]
    let a = pointIndex(id)!
    let b = pointIndex(other)!
    points.swapAt(a, b)
    return true
  }

  /// 다른 장(nil은 「장 없음」) 끝으로 옮긴다.
  public mutating func setChapter(_ pointID: String, to chapterID: String?) {
    guard let i = pointIndex(pointID) else { return }
    let target = chapter(chapterID)?.id
    guard points[i].chapterID != target else { return }
    var point = points.remove(at: i)
    point.chapterID = target
    points.append(point)
  }

  /// 「다음」을 바꾼다. 자기 자신·없는 포인트·겹친 것은 뺀다. 비우면 장 안 순서대로 이어진다.
  public mutating func setNext(_ pointID: String, to next: [Next], endsFlow: Bool = false) {
    guard let i = pointIndex(pointID) else { return }
    var seen = Set<String>()
    points[i].next = next.filter {
      $0.pointID != pointID && point($0.pointID) != nil && seen.insert($0.pointID).inserted
    }
    points[i].endsFlow = points[i].next.isEmpty && endsFlow
  }

  public mutating func setNotes(_ pointID: String, _ notes: Notes) {
    guard let i = pointIndex(pointID) else { return }
    points[i].notes = notes
  }

  /// 장면을 그 포인트 끝에 붙인다. 다른 포인트에 있었으면 거기서 뺀다 — 장면은 한 포인트에만 든다.
  /// `pointID`가 nil이면 「포인트 없는 장면」으로 보낸다.
  public mutating func moveScene(_ sceneID: String, to pointID: String?) {
    detachScene(sceneID)
    guard let pointID, let i = pointIndex(pointID) else { return }
    points[i].sceneIDs.append(sceneID)
  }

  /// 포인트 안에서 `before` 앞으로(nil이면 맨 끝으로) 옮긴다.
  public mutating func reorderScene(_ sceneID: String, before other: String?) {
    guard let i = points.firstIndex(where: { $0.sceneIDs.contains(sceneID) }), sceneID != other
    else { return }
    var ids = points[i].sceneIDs
    ids.removeAll { $0 == sceneID }
    if let other, let j = ids.firstIndex(of: other) {
      ids.insert(sceneID, at: j)
    } else {
      ids.append(sceneID)
    }
    points[i].sceneIDs = ids
  }

  public mutating func detachScene(_ sceneID: String) {
    for i in points.indices { points[i].sceneIDs.removeAll { $0 == sceneID } }
  }

  /// 책에 없는 장면을 뺀다(지우다 멈춘 장면). 바뀌었으면 true.
  @discardableResult
  public mutating func keepScenes(_ existing: Set<String>) -> Bool {
    var changed = false
    for i in points.indices {
      let kept = points[i].sceneIDs.filter(existing.contains)
      if kept != points[i].sceneIDs {
        points[i].sceneIDs = kept
        changed = true
      }
    }
    return changed
  }

  /// 읽은 파일이 어긋나 있어도(손으로 고쳤거나 중간에 멈춘 저장) 화면이 무너지지 않게 맞춘다:
  /// 없는 장을 가리키면 「장 없음」, 없는 포인트로 가는 「다음」은 빼고, 장면은 한 포인트에만 둔다.
  public func normalized() -> Story {
    var story = self
    var seenPoints = Set<String>()
    story.points = story.points.filter { seenPoints.insert($0.id).inserted }
    var seenChapters = Set<String>()
    story.chapters = story.chapters.filter { seenChapters.insert($0.id).inserted }
    var seenScenes = Set<String>()
    for i in story.points.indices {
      if let id = story.points[i].chapterID, !seenChapters.contains(id) {
        story.points[i].chapterID = nil
      }
      let own = story.points[i].id
      var targets = Set<String>()
      story.points[i].next = story.points[i].next.filter {
        $0.pointID != own && seenPoints.contains($0.pointID) && targets.insert($0.pointID).inserted
      }
      story.points[i].sceneIDs = story.points[i].sceneIDs.filter { seenScenes.insert($0).inserted }
    }
    return story
  }

  private func pointIndex(_ id: String) -> Int? { points.firstIndex { $0.id == id } }

  static func cleaned(_ text: String) -> String? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}

// MARK: 보기 — 마인드맵·흐름 자리 계산은 개요를 받는다

extension Story {
  /// 자리 계산(`StoryMindMap`·`StoryFlowMap`)에 넘기는 개요와, 개요의 자리 → 앱 id.
  public struct Outlined: Equatable, Sendable {
    public var outline: StoryOutline
    /// `outline.episodes` 자리 → 포인트 id.
    public var pointIDs: [String]
    /// `outline.chapters` 자리 → 장 id(「장 없음」은 nil).
    public var chapterIDs: [String?]

    public func episode(of pointID: String) -> Int? { pointIDs.firstIndex(of: pointID) }

    public func chapterIndex(of chapterID: String?) -> Int? { chapterIDs.firstIndex(of: chapterID) }
  }

  /// 문서 순서의 개요. 「장 없음」은 쓸 일이 있을 때만 맨 앞에 둔다(스토리 파일을 읽을 때와 같다).
  public func outlined(fallbackTitle: String? = nil) -> Outlined {
    let ordered = orderedPoints
    let untitled = ordered.contains { $0.chapterID == nil }
    var chapterIDs: [String?] = untitled ? [nil] : []
    chapterIDs += chapters.map(\.id)
    var outline = StoryOutline(title: title ?? fallbackTitle, preface: preface)
    outline.chapters = chapterIDs.enumerated().map { index, id in
      let chapter = self.chapter(id)
      return StoryChapter(
        id: index, title: chapter?.title ?? "장 없음",
        summary: chapter.flatMap { Self.cleaned($0.summary) }, body: chapter?.body ?? "",
        inFlow: chapter?.inFlow ?? true, isUntitled: id == nil, line: 0, episodeIDs: [])
    }
    for (index, point) in ordered.enumerated() {
      let chapterIndex = chapterIDs.firstIndex(of: point.chapterID) ?? 0
      outline.chapters[chapterIndex].episodeIDs.append(index)
      outline.episodes.append(
        StoryEpisode(
          id: index, chapterID: chapterIndex, title: point.title,
          summary: Self.cleaned(point.notes.summary),
          characters: Notes.names(point.notes.characters), places: Notes.names(point.notes.places),
          when: Self.cleaned(point.notes.when), body: point.notes.body,
          openQuestions: point.notes.questionLines, line: 0,
          hasNext: !point.next.isEmpty || point.endsFlow))
    }
    let pointIDs = ordered.map(\.id)
    let position = Dictionary(uniqueKeysWithValues: pointIDs.enumerated().map { ($1, $0) })
    outline.links = links.compactMap { link in
      guard let from = position[link.from], let to = position[link.to] else { return nil }
      return StoryLink(from: from, to: to, label: link.label, isImplicit: link.isImplicit)
    }
    return Outlined(outline: outline, pointIDs: pointIDs, chapterIDs: chapterIDs)
  }
}

// MARK: 가져오기 · 내보내기 (docs/story-format.md, 형식 1)

extension Story {
  /// 읽은 스토리 파일로 스토리를 만든다. 제목으로 가리키던 「다음」을 id로 잇는다.
  /// `makeID`는 시험용 — 같은 파일을 두 번 가져와 비교하려고.
  public static func imported(
    from outline: StoryOutline, makeID: () -> String = Story.makeID
  ) -> Story {
    var story = Story(title: outline.title, preface: outline.preface)
    var chapterIDs: [Int: String] = [:]
    for chapter in outline.chapters where !chapter.isUntitled {
      let id = makeID()
      chapterIDs[chapter.id] = id
      story.chapters.append(
        Chapter(
          id: id, title: chapter.title, summary: chapter.summary ?? "", body: chapter.body,
          inFlow: chapter.inFlow))
    }
    let pointIDs = outline.episodes.map { _ in makeID() }
    for episode in outline.episodes {
      let next = outline.outgoing(episode.id).filter { !$0.isImplicit }.map {
        Next(pointID: pointIDs[$0.to], label: $0.label ?? "")
      }
      story.points.append(
        Point(
          id: pointIDs[episode.id], title: episode.title, chapterID: chapterIDs[episode.chapterID],
          next: next, endsFlow: episode.hasNext && next.isEmpty,
          notes: Notes(
            summary: episode.summary ?? "", body: episode.body,
            characters: episode.characters.joined(separator: ", "),
            places: episode.places.joined(separator: ", "), when: episode.when ?? "",
            openQuestions: episode.openQuestions.joined(separator: "\n"))))
    }
    return story
  }

  /// 가져온 스토리로 바꾼다. 지금 포인트의 장면은 제목이 같은 새 포인트로 옮겨 붙이고, 짝이 없으면 「포인트 없는 장면」이 된다.
  public func replaced(by imported: Story) -> Story {
    var result = imported
    var byTitle: [String: Int] = [:]
    for (index, point) in result.points.enumerated() {
      let key = StoryOutline.matchKey(point.title)
      if byTitle[key] == nil { byTitle[key] = index }
    }
    for point in orderedPoints where !point.sceneIDs.isEmpty {
      guard let index = byTitle[StoryOutline.matchKey(point.title)] else { continue }
      result.points[index].sceneIDs += point.sceneIDs
    }
    return result.normalized()
  }

  /// 같은 형식의 스토리 파일 글. 장면 그림은 넣지 않는다. 「다음」은 제목으로 가리키므로, 겹친 제목은 「제목 (2)」처럼 나눠 쓴다.
  public func exportText(fallbackTitle: String) -> String {
    let titles = exportTitles()
    var lines: [String] = ["# \(Self.oneLine(title ?? fallbackTitle))", ""]
    if let preface = Self.paragraph(preface) { lines += [preface, ""] }
    func block(_ point: Point) {
      lines.append("### \(titles[point.id] ?? point.title)")
      let notes = point.notes
      for (key, value) in [
        ("요약", notes.summary), ("인물", notes.characters), ("장소", notes.places), ("때", notes.when),
      ] {
        if let value = Self.cleaned(Self.oneLine(value)) { lines.append("- \(key): \(value)") }
      }
      for next in point.next {
        guard let target = titles[next.pointID] else { continue }
        let label = Self.cleaned(Self.oneLine(next.label)).map { "\($0) → " } ?? ""
        lines.append("- 다음: \(label)\(target)")
      }
      if point.next.isEmpty && point.endsFlow { lines.append("- 다음: 끝") }
      for question in notes.questionLines { lines.append("- 정할 것: \(question)") }
      lines.append("")
      if let body = Self.paragraph(notes.body) { lines += [body, ""] }
    }
    points(in: nil).forEach(block)
    for chapter in chapters {
      lines.append("## \(Self.oneLine(chapter.title))")
      if let summary = Self.cleaned(Self.oneLine(chapter.summary)) {
        lines.append("- 요약: \(summary)")
      }
      if !chapter.inFlow { lines.append("- 흐름: 없음") }
      lines.append("")
      if let body = Self.paragraph(chapter.body) { lines += [body, ""] }
      points(in: chapter.id).forEach(block)
    }
    while lines.last == "" { lines.removeLast() }
    return lines.joined(separator: "\n") + "\n"
  }

  /// 내보낼 제목. 파일에서는 제목으로 「다음」을 찾으므로(띄어쓰기·대소문자를 따지지 않고) 겹치면 둘째부터 번호를 붙인다.
  private func exportTitles() -> [String: String] {
    var used = Set<String>()
    var result: [String: String] = [:]
    for point in orderedPoints {
      let base = Self.oneLine(point.title)
      var title = base
      var n = 2
      while !used.insert(StoryOutline.matchKey(title)).inserted {
        title = "\(base) (\(n))"
        n += 1
      }
      result[point.id] = title
    }
    return result
  }

  /// 앞뒤 빈 줄만 뗀 글(첫 줄의 들여쓰기는 둔다 — 읽을 때와 같다). 비면 nil.
  private static func paragraph(_ text: String) -> String? {
    var lines = text.components(separatedBy: "\n")[...]
    while let first = lines.first, first.trimmingCharacters(in: .whitespaces).isEmpty {
      lines = lines.dropFirst()
    }
    while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
      lines = lines.dropLast()
    }
    return lines.isEmpty ? nil : lines.joined(separator: "\n")
  }

  private static func oneLine(_ text: String) -> String {
    text.components(separatedBy: .newlines).joined(separator: " ")
      .trimmingCharacters(in: .whitespaces)
  }
}
