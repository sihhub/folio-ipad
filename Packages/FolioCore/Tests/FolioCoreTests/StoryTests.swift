import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

@Suite("앱 안 스토리")
struct StoryTests {
  /// 같은 글을 두 번 가져와 그대로 비교할 수 있게 id를 차례로 준다.
  private func counter() -> () -> String {
    var n = 0
    return {
      n += 1
      return "id\(n)"
    }
  }

  private func imported(_ text: String) -> Story {
    Story.imported(from: StoryOutline.parse(text), makeID: counter())
  }

  private func titles(_ story: Story) -> [String] {
    story.links.map { link in
      let label = link.label.map { "[\($0)] " } ?? ""
      return "\(story.point(link.from)!.title) → \(label)\(story.point(link.to)!.title)"
    }
  }

  private func titles(_ outline: StoryOutline) -> [String] {
    outline.links.map { link in
      let label = link.label.map { "[\($0)] " } ?? ""
      return "\(outline.episodes[link.from].title) → \(label)\(outline.episodes[link.to].title)"
    }
  }

  // MARK: 가져오기 · 내보내기

  @Test func 예시를_가져와_내보내고_다시_가져오면_같은_스토리다() {
    let first = imported(StoryOutline.exampleText)
    let text = first.exportText(fallbackTitle: "책")
    let again = imported(text)
    #expect(again == first)
    #expect(StoryOutline.parse(text).problems == [])
    // 한 번 더 돌려도 글이 그대로다.
    #expect(again.exportText(fallbackTitle: "책") == text)
  }

  @Test func 틀린_곳이_있는_파일도_가져온_만큼은_그대로_돌아온다() {
    for text in [
      """
      # 제목
      ## 장
      - 인물: 장에_쓴_인물
      ### 처음
      - 다음: 없는 에피소드
      ### 처음
      - 다음: 처음
      ###
      # 또 제목
      """,
      """
      ## 장
      ### 학교 축제 폭주
      * **등장인물:** 세라 · 리안
      - 시간：가을
      - 다음: [[혼자  북부로]]
      - 무기: 장검
      ```
      ### 코드 속 제목은 에피소드가 아니다
      ```
      #해시태그
      ### 혼자 북부로
      - 다음: 포기한다 -> 끝
      """,
      """
      앞글
      ### 장 없는 포인트
        들여 쓴 본문
      ## 1장
      ### 가
      """,
    ] {
      var first = imported(text)
      // 작품 제목이 없던 파일은 책 제목으로 내보낸다.
      if first.title == nil { first.title = "책" }
      let again = imported(first.exportText(fallbackTitle: "책"))
      #expect(again == first)
    }
  }

  @Test func 가져오면_제목으로_가리키던_다음을_id로_잇는다() {
    let story = imported(StoryOutline.exampleText)
    #expect(story.title == "까마귀의 기사")
    #expect(story.chapters.map(\.title) == ["1장 · 불타는 마을", "2장 · 왕도", "3장 · 북부", "설정"])
    #expect(story.chapters.map(\.inFlow) == [true, true, true, false])
    #expect(story.chapters[0].summary == "모든 것이 시작된 밤")
    #expect(story.points.count == 10)
    let meet = story.points[2]
    #expect(meet.title == "시장 골목의 첫 만남")
    #expect(meet.chapterID == story.chapters[1].id)
    #expect(
      meet.next == [
        Story.Next(pointID: story.points[3].id, label: "세라를 돕는다"),
        Story.Next(pointID: story.points[4].id, label: "모른 척한다"),
      ])
    let first = story.points[0]
    #expect(first.next == [])
    #expect(!first.endsFlow)
    #expect(first.notes.characters == "리안, 리안 엄마, 검은 기사")
    #expect(first.notes.summary == "리안이 검은 기사를 처음 본다")
    #expect(first.notes.when == "리안 여덟 살 가을")
    #expect(first.notes.body.hasPrefix("마을이 불탄다."))
    #expect(story.points[6].notes.openQuestions == "진 뒤에 다시 도전하는 이유를 무엇으로 할지")
    // `다음: 끝`
    #expect(story.points[7].endsFlow)
    // 흐름은 스토리 파일을 읽은 것과 같다.
    #expect(titles(story) == titles(StoryOutline.parse(StoryOutline.exampleText)))
  }

  @Test func 찾지_못한_다음은_장_안_순서로_대신_잇지_않는다() {
    let story = imported(
      """
      ### 가
      - 다음: 없는 것
      ### 나
      ### 다
      """)
    #expect(story.points[0].endsFlow)
    #expect(titles(story) == ["나 → 다"])
  }

  @Test func 겹친_제목은_나눠_내보내고_다음이_제_자리로_간다() {
    var story = Story()
    let a = story.addPoint(to: nil, title: "만남")
    let b = story.addPoint(to: nil, title: "만남")
    let c = story.addPoint(to: nil, title: "끝 장면")
    story.setNext(c.id, to: [Story.Next(pointID: b.id, label: "다시")])
    let text = story.exportText(fallbackTitle: "책")
    #expect(text.contains("### 만남\n"))
    #expect(text.contains("### 만남 (2)\n"))
    #expect(text.contains("- 다음: 다시 → 만남 (2)"))
    let again = imported(text)
    #expect(again.points.map(\.title) == ["만남", "만남 (2)", "끝 장면"])
    #expect(titles(again) == ["만남 → 만남 (2)", "만남 (2) → 끝 장면", "끝 장면 → [다시] 만남 (2)"])
    _ = a
  }

  @Test func 다시_가져오면_장면은_제목이_같은_새_포인트로_옮겨_붙는다() {
    var old = Story()
    let kept = old.addPoint(to: nil, title: "시장 골목의 첫 만남")
    let gone = old.addPoint(to: nil, title: "지운 포인트")
    old.moveScene("s1", to: kept.id)
    old.moveScene("s2", to: kept.id)
    old.moveScene("s3", to: gone.id)
    let new = old.replaced(by: imported(StoryOutline.exampleText))
    #expect(new.point(containingScene: "s1")?.title == "시장 골목의 첫 만남")
    #expect(new.points[2].sceneIDs == ["s1", "s2"])
    #expect(new.point(containingScene: "s3") == nil)
    #expect(new.looseSceneIDs(in: ["s1", "s2", "s3", "s4"]) == ["s3", "s4"])
  }

  // MARK: 흐름

  @Test func 다음이_없으면_장_안_순서대로_장을_넘어_잇는다() {
    var story = Story()
    let one = story.addChapter(title: "1장")!
    let two = story.addChapter(title: "2장")!
    let notes = story.addChapter(title: "메모")!
    let b = story.addPoint(to: two.id, title: "나")
    let a = story.addPoint(to: one.id, title: "가")
    story.addPoint(to: notes.id, title: "메모 하나")
    story.chapters[2].inFlow = false
    story.addPoint(to: nil, title: "처음")
    #expect(story.orderedPoints.map(\.title) == ["처음", "가", "나", "메모 하나"])
    #expect(titles(story) == ["처음 → 가", "가 → 나"])
    #expect(story.links.allSatisfy { $0.isImplicit })
    #expect(story.implicitNext(of: a.id)?.id == b.id)
    // 이름을 바꿔도 흐름이 그대로다.
    story.setNext(a.id, to: [Story.Next(pointID: b.id, label: "간다")])
    let renamed = story.renamePoint(b.id, to: "새 이름")
    #expect(renamed)
    #expect(titles(story) == ["처음 → 가", "가 → [간다] 새 이름"])
    // 끝을 고르면 이어지지 않는다.
    story.setNext(a.id, to: [], endsFlow: true)
    #expect(titles(story) == ["처음 → 가"])
    // 자기 자신·없는 포인트는 받지 않는다.
    story.setNext(a.id, to: [Story.Next(pointID: a.id), Story.Next(pointID: "없음")])
    #expect(story.point(a.id)!.next.isEmpty)
    #expect(!story.point(a.id)!.endsFlow)
  }

  @Test func 마인드맵과_흐름은_앱_스토리를_문서_순서의_개요로_받는다() {
    let story = imported(StoryOutline.exampleText)
    let outlined = story.outlined()
    #expect(outlined.pointIDs == story.orderedPoints.map(\.id))
    #expect(outlined.chapterIDs == story.chapters.map(\.id))
    #expect(outlined.outline.links == StoryOutline.parse(StoryOutline.exampleText).links)
    #expect(StoryMindMap(story) == StoryMindMap(StoryOutline.parse(StoryOutline.exampleText)))
    #expect(StoryFlowMap(story) == StoryFlowMap(StoryOutline.parse(StoryOutline.exampleText)))

    var loose = Story()
    loose.addPoint(to: nil)
    loose.addPoint(to: nil)
    let map = StoryMindMap(loose)
    #expect(!map.showsChapters)
    #expect(map.episodes.count == 2)
    // 장 없음이 섞이면 맨 앞에 둔다.
    let chapter = loose.addChapter(title: "1장")!
    loose.addPoint(to: chapter.id)
    let mixed = loose.outlined(fallbackTitle: "책")
    #expect(mixed.chapterIDs == [nil, chapter.id])
    #expect(mixed.outline.chapters[0].isUntitled)
    #expect(mixed.outline.title == "책")
    #expect(StoryMindMap(loose).showsChapters)
  }

  // MARK: 고치기

  @Test func 새_포인트는_포인트_N이고_고른_장_끝에_붙는다() {
    var story = imported(StoryOutline.exampleText)
    let point = story.addPoint(to: story.chapters[0].id)
    #expect(point.title == "포인트 11")
    #expect(story.points(in: story.chapters[0].id).last?.id == point.id)
    let next = story.addPoint(to: nil)
    #expect(next.title == "포인트 12")
    var empty = Story()
    let firstPoint = empty.addPoint(to: nil)
    #expect(firstPoint.title == "포인트 1")
    let unknownChapter = empty.addPoint(to: "없는 장")
    #expect(unknownChapter.chapterID == nil)
    let blank = empty.addChapter(title: "  ")
    #expect(blank == nil)
  }

  @Test func 장을_지우면_포인트는_장_없음으로_가고_포인트를_지우면_장면이_남는다() {
    var story = Story()
    let chapter = story.addChapter(title: "1장")!
    let a = story.addPoint(to: chapter.id, title: "가")
    let b = story.addPoint(to: chapter.id, title: "나")
    story.setNext(b.id, to: [Story.Next(pointID: a.id, label: "되풀이")])
    story.moveScene("s1", to: b.id)
    story.deleteChapter(chapter.id)
    #expect(story.chapters.isEmpty)
    #expect(story.points.map(\.chapterID) == [nil, nil])
    #expect(story.point(b.id)?.sceneIDs == ["s1"])
    story.deletePoint(a.id)
    #expect(story.point(b.id)?.next == [])
    story.deletePoint(b.id)
    #expect(story.looseSceneIDs(in: ["s1"]) == ["s1"])
  }

  @Test func 장_안에서_앞뒤로_옮기고_다른_장으로_옮기면_끝에_붙는다() {
    var story = Story()
    let one = story.addChapter(title: "1장")!
    let two = story.addChapter(title: "2장")!
    let a = story.addPoint(to: one.id, title: "가")
    let x = story.addPoint(to: two.id, title: "엑스")
    let b = story.addPoint(to: one.id, title: "나")
    #expect(!story.canMove(a.id, by: -1))
    let moved = story.movePoint(b.id, by: -1)
    #expect(moved)
    #expect(story.points(in: one.id).map(\.title) == ["나", "가"])
    let movedPastEnd = story.movePoint(a.id, by: 1)
    #expect(!movedPastEnd)
    story.setChapter(b.id, to: two.id)
    #expect(story.points(in: two.id).map(\.title) == ["엑스", "나"])
    story.setChapter(x.id, to: nil)
    #expect(story.orderedPoints.map(\.title) == ["엑스", "가", "나"])
  }

  @Test func 장면은_한_포인트에만_들고_포인트_안에서_순서를_바꾼다() {
    var story = Story()
    let a = story.addPoint(to: nil)
    let b = story.addPoint(to: nil)
    for id in ["s1", "s2", "s3"] { story.moveScene(id, to: a.id) }
    story.reorderScene("s3", before: "s1")
    #expect(story.point(a.id)?.sceneIDs == ["s3", "s1", "s2"])
    story.reorderScene("s3", before: nil)
    #expect(story.point(a.id)?.sceneIDs == ["s1", "s2", "s3"])
    story.moveScene("s2", to: b.id)
    #expect(story.point(a.id)?.sceneIDs == ["s1", "s3"])
    #expect(story.point(b.id)?.sceneIDs == ["s2"])
    story.moveScene("s1", to: nil)
    #expect(story.looseSceneIDs(in: ["s0", "s1", "s2", "s3"]) == ["s0", "s1"])
    let pruned = story.keepScenes(["s2"])
    #expect(pruned)
    #expect(story.point(a.id)?.sceneIDs == [])
  }

  @Test func 어긋난_파일도_읽어_맞춘다() throws {
    let json = """
      {"version": 1, "chapters": [{"id": "c", "title": "장", "summary": "", "body": "", "inFlow": true}],
       "points": [
         {"id": "a", "title": "가", "chapterID": "없는 장", "next": [{"pointID": "a", "label": ""}, {"pointID": "b", "label": "x"}], "sceneIDs": ["s1"]},
         {"id": "b", "title": "나", "sceneIDs": ["s1", "s2"]}
       ]}
      """
    let story = try JSONDecoder().decode(Story.self, from: Data(json.utf8)).normalized()
    #expect(story.title == nil)
    #expect(story.points[0].chapterID == nil)
    #expect(story.points[0].next == [Story.Next(pointID: "b", label: "x")])
    #expect(story.points[1].notes == Story.Notes())
    #expect(story.points[1].sceneIDs == ["s2"])
    let encoded = try JSONEncoder().encode(story)
    #expect(try JSONDecoder().decode(Story.self, from: encoded) == story)
  }

  @Test func 메모의_인물과_정할_것을_나눠_읽는다() {
    let notes = Story.Notes(characters: "리안, 세라 · 검은 기사,", openQuestions: "하나\n\n 둘 ")
    #expect(Story.Notes.names(notes.characters) == ["리안", "세라", "검은 기사"])
    #expect(notes.questionLines == ["하나", "둘"])
    #expect(!notes.isEmpty)
    #expect(Story.Notes(body: " \n").isEmpty)
  }
}

@Suite("스토리 옮기기")
struct StoryFolderTests {
  private func folder() throws -> (StoryFolder, URL) {
    let root = FileManager.default.temporaryDirectory.appending(
      path: "story-folder-\(UUID().uuidString)", directoryHint: .isDirectory)
    let folder = try #require(StoryFolder(root: root, bookID: "book-1"))
    try FileManager.default.createDirectory(at: folder.dir, withIntermediateDirectories: true)
    return (folder, root)
  }

  private func writeLinked(_ folder: StoryFolder, copy: String) throws {
    try Data(copy.utf8).write(to: folder.linkedCopy)
    try Data("bookmark".utf8).write(to: folder.linkBookmark)
    try Data(#"{"fileName": "내 이야기.md"}"#.utf8).write(to: folder.linkInfo)
  }

  @Test func 이어_둔_파일을_처음_한_번_가져오고_그_뒤로는_읽지_않는다() throws {
    let (folder, root) = try folder()
    defer { try? FileManager.default.removeItem(at: root) }
    try writeLinked(folder, copy: "### 사본의 포인트\n")
    var reads = 0
    let opened = folder.open { bookmark in
      reads += 1
      #expect(bookmark == Data("bookmark".utf8))
      return Data("# 내 이야기\n### 가\n### 나\n- 다음: 끝\n".utf8)
    }
    guard case .migrated(let story, let problems, let fromCopy) = opened else {
      Issue.record("가져오지 않음: \(opened)")
      return
    }
    #expect(!fromCopy)
    #expect(problems == [])
    #expect(story.title == "내 이야기")
    #expect(story.points.map(\.title) == ["가", "나"])
    #expect(reads == 1)
    let fm = FileManager.default
    #expect(fm.fileExists(atPath: LibraryFolder.fsPath(folder.storyFile)))
    #expect(!fm.fileExists(atPath: LibraryFolder.fsPath(folder.linkBookmark)))
    #expect(!fm.fileExists(atPath: LibraryFolder.fsPath(folder.linkInfo)))
    #expect(!fm.fileExists(atPath: LibraryFolder.fsPath(folder.linkedCopy)))
    #expect(fm.fileExists(atPath: LibraryFolder.fsPath(folder.importedCopy)))

    // 다시 열면 저장한 스토리를 읽고, 이어 둔 파일은 읽지 않는다.
    var edited = story
    edited.addPoint(to: nil, title: "앱에서 더한 포인트")
    try folder.save(edited)
    let again = folder.open { _ in
      reads += 1
      return nil
    }
    #expect(again == .loaded(edited))
    #expect(reads == 1)
  }

  @Test func 이어_둔_파일을_읽지_못하면_사본으로_가져온다() throws {
    let (folder, root) = try folder()
    defer { try? FileManager.default.removeItem(at: root) }
    try writeLinked(folder, copy: "## 1장\n### 사본의 포인트\n- 다음: 없는 것\n")
    guard
      case .migrated(let story, let problems, let fromCopy) = folder.open(readLinked: { _ in nil })
    else {
      Issue.record("가져오지 않음")
      return
    }
    #expect(fromCopy)
    #expect(story.points.map(\.title) == ["사본의 포인트"])
    #expect(problems.map(\.line) == [3])
  }

  @Test func 아무것도_없으면_빈_스토리이고_읽지_못한_파일은_치워_둔다() throws {
    let (folder, root) = try folder()
    defer { try? FileManager.default.removeItem(at: root) }
    #expect(folder.open { _ in nil } == .empty)
    try Data("{깨진".utf8).write(to: folder.storyFile)
    guard case .unreadable(let aside) = folder.open(readLinked: { _ in nil }) else {
      Issue.record("치우지 않음")
      return
    }
    #expect(FileManager.default.fileExists(atPath: LibraryFolder.fsPath(aside)))
    #expect(folder.open { _ in nil } == .empty)
  }

  @Test func 윈도에서_쓴_글도_읽는다() {
    let korean = String.Encoding(
      rawValue: CFStringConvertEncodingToNSStringEncoding(
        CFStringEncoding(CFStringEncodings.EUC_KR.rawValue)))
    let data = "### 마을".data(using: korean)!
    #expect(StoryText.decode(data) == "### 마을")
    #expect(StoryText.decode(Data("### 마을".utf8)) == "### 마을")
  }
}
