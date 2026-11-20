import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

@Suite("스토리 파일")
struct StoryOutlineTests {
  private func titles(_ outline: StoryOutline, _ links: [StoryLink]) -> [String] {
    links.map { link in
      let label = link.label.map { "[\($0)] " } ?? ""
      return "\(outline.episodes[link.from].title) → \(label)\(outline.episodes[link.to].title)"
    }
  }

  @Test func 예시_파일은_형식_점검에_아무것도_뜨지_않는다() {
    let outline = StoryOutline.parse(StoryOutline.exampleText)
    #expect(outline.problems == [])
    #expect(outline.title == "까마귀의 기사")
    #expect(outline.preface == "소년 리안이 고향을 불태운 검은 기사를 쫓아 북부로 가는 이야기.")
    #expect(outline.chapters.map(\.title) == ["1장 · 불타는 마을", "2장 · 왕도", "3장 · 북부", "설정"])
    #expect(outline.chapters.map(\.inFlow) == [true, true, true, false])
    #expect(outline.chapters[0].summary == "모든 것이 시작된 밤")
    #expect(outline.episodes.count == 10)
    let first = outline.episodes[0]
    #expect(first.title == "마을이 불타는 밤")
    #expect(first.summary == "리안이 검은 기사를 처음 본다")
    #expect(first.characters == ["리안", "리안 엄마", "검은 기사"])
    #expect(first.places == ["고향 마을"])
    #expect(first.when == "리안 여덟 살 가을")
    #expect(first.body.hasPrefix("마을이 불탄다."))
    #expect(!first.body.contains("- 인물"))
    #expect(outline.episodes[6].openQuestions == ["진 뒤에 다시 도전하는 이유를 무엇으로 할지"])
  }

  @Test func 다음이_없으면_문서_순서로_장을_넘어_이어지고_갈래와_되풀이를_읽는다() {
    let outline = StoryOutline.parse(StoryOutline.exampleText)
    #expect(
      titles(outline, outline.links) == [
        "마을이 불타는 밤 → 왕도에 홀로",
        "왕도에 홀로 → 시장 골목의 첫 만남",
        "시장 골목의 첫 만남 → [세라를 돕는다] 학교 축제 폭주",
        "시장 골목의 첫 만남 → [모른 척한다] 혼자 북부로",
        "학교 축제 폭주 → 북부로 가는 길",
        "혼자 북부로 → 북부로 가는 길",
        "북부로 가는 길 → 북부 성 꼭대기",
        "북부 성 꼭대기 → [진다] 북부로 가는 길",
        "북부 성 꼭대기 → [결계를 깬다] 까마귀의 정체",
      ])
    #expect(outline.links[0].isImplicit)
    #expect(!outline.links[2].isImplicit)
    // 「설정」 장은 흐름 밖에 따로 놓인다.
    #expect(outline.isDetached(8) && outline.isDetached(9))
    #expect(!outline.isDetached(7))
  }

  @Test func 장이_없으면_장_없음에_담고_작품_제목이_없어도_읽는다() {
    let outline = StoryOutline.parse(
      """
      ### 하나
      첫 글
      ### 둘
      """)
    #expect(outline.title == nil)
    #expect(outline.chapters.count == 1)
    #expect(outline.chapters[0].isUntitled)
    #expect(outline.chapters[0].episodeIDs == [0, 1])
    #expect(outline.problems == [])
    #expect(titles(outline, outline.links) == ["하나 → 둘"])
  }

  @Test func 틀린_곳은_줄_번호와_함께_알리고_읽을_수_있는_만큼_읽는다() {
    let outline = StoryOutline.parse(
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
      """)
    #expect(
      outline.problems.map(\.line) == [3, 5, 6, 8, 9])
    #expect(outline.episodes.map(\.title) == ["처음", "처음 (2)", "제목 없음"])
    // 찾지 못한 「다음」은 문서 순서로 대신 잇지 않는다. 겹친 제목은 첫 번째로 잇는다.
    #expect(titles(outline, outline.links) == ["처음 (2) → 처음"])
    #expect(outline.chapters.map(\.title) == ["장", "또 제목"])
  }

  @Test func 쓰는_사람마다_다른_꼴도_받는다() {
    let outline = StoryOutline.parse(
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
      """)
    #expect(outline.problems == [])
    let first = outline.episodes[0]
    #expect(first.characters == ["세라", "리안"])
    #expect(first.when == "가을")
    #expect(first.body.contains("- 무기: 장검"))
    #expect(first.body.contains("코드 속 제목"))
    #expect(first.body.contains("#해시태그"))
    #expect(outline.episodes.count == 2)
    #expect(titles(outline, outline.links) == ["학교 축제 폭주 → 혼자 북부로"])
  }

  @Test func 흐름_없음_장은_건너뛰고_다음_장으로_이어진다() {
    let outline = StoryOutline.parse(
      """
      ## 1장
      ### 가
      ## 메모
      - 흐름: 없음
      ### 메모 하나
      ### 메모 둘
      ## 2장
      ### 나
      """)
    #expect(titles(outline, outline.links) == ["가 → 나"])
    #expect(outline.isDetached(1) && outline.isDetached(2))
  }

  @Test func 비었거나_에피소드가_없으면_알린다() {
    let empty = StoryOutline.parse("")
    #expect(empty.isEmpty)
    #expect(empty.problems.count == 1)
    let notes = StoryOutline.parse("그냥 메모\n- 인물: 리안")
    #expect(notes.preface == "그냥 메모\n- 인물: 리안")
    #expect(notes.episodes.isEmpty)
  }
}

@Suite("스토리 보기 자리")
struct StoryLayoutTests {
  @Test func 마인드맵은_장을_좌우로_나누고_에피소드를_장_바깥쪽에_쌓는다() {
    let outline = StoryOutline.parse(StoryOutline.exampleText)
    let map = StoryMindMap(outline)
    #expect(map.showsChapters)
    #expect(map.chapters.count == 4)
    #expect(map.episodes.count == 10)
    // 무게(에피소드 수) 2·3·3·2 → 앞 둘은 오른쪽, 뒤 둘은 왼쪽.
    #expect(map.chapters.map(\.side) == [.right, .right, .left, .left])
    for node in map.episodes {
      let chapter = map.chapter(node.chapterID)!
      #expect(node.side == chapter.side)
      #expect(abs(node.point.x) > abs(chapter.point.x))
    }
    // 한 쪽 안에서 에피소드는 문서 순서로 위에서 아래로, 겹치지 않는다.
    let right = map.episodes.filter { $0.side == .right }.map(\.point.y)
    #expect(right == right.sorted())
    #expect(zip(right, right.dropFirst()).allSatisfy { $1 - $0 >= map.metrics.rowHeight - 0.001 })
    #expect(map.bounds.contains(CGPoint.zero))
  }

  @Test func 장이_없으면_에피소드를_가운데에_바로_잇는다() {
    let map = StoryMindMap(StoryOutline.parse("### 하나\n### 둘\n### 셋"))
    #expect(!map.showsChapters)
    #expect(map.chapters.isEmpty)
    #expect(map.episodes.map(\.side) == [.right, .right, .left])
  }

  @Test func 흐름은_갈래를_위아래로_나누고_다시_모이며_되풀이는_뒤로_간다() {
    let outline = StoryOutline.parse(StoryOutline.exampleText)
    let flow = StoryFlowMap(outline)
    let columns = flow.cards.map(\.column)
    #expect(columns == [0, 1, 2, 3, 3, 4, 5, 6, nil, nil])
    // 갈래 둘은 같은 열에서 위아래로, 갈래 없는 곳은 한 줄로 곧게.
    #expect(flow.cards[3].frame.minX == flow.cards[4].frame.minX)
    #expect(flow.cards[3].frame.maxY < flow.cards[4].frame.minY)
    #expect(flow.cards[0].frame.midY == flow.cards[1].frame.midY)
    #expect(flow.cards[5].frame.midY == flow.cards[0].frame.midY)
    // 「진다 → 북부로 가는 길」만 되돌아간다.
    let back = flow.edges.filter(\.isBackward).map { [$0.link.from, $0.link.to] }
    #expect(back == [[6, 5]])
    // 흐름 밖 에피소드는 맨 아래 줄.
    let lowest = flow.cards[0..<8].map(\.frame.maxY).max()!
    #expect(flow.cards[8].frame.minY > lowest)
    #expect(flow.detachedTop != nil)
    for card in flow.cards { #expect(flow.bounds.contains(card.frame)) }
  }

  @Test func 열을_건너뛰는_화살표는_사이_카드_위로_넘어간다() {
    let outline = StoryOutline.parse(
      """
      ### 가
      - 다음: 다
      - 다음: 나
      ### 나
      ### 다
      """)
    let flow = StoryFlowMap(outline)
    #expect(flow.cards.map(\.column) == [0, 1, 2])
    let skip = flow.edges.first { $0.link.from == 0 && $0.link.to == 2 }!
    let middle = flow.cards[1].frame
    #expect(skip.arcY != nil && skip.arcY! < middle.minY)
    #expect(flow.edges.filter { $0.arcY != nil }.count == 1)
    #expect(flow.bounds.minY <= skip.arcY!)
  }

  @Test func 되풀이만_있는_흐름도_멈추지_않고_놓는다() {
    let outline = StoryOutline.parse(
      """
      ### 가
      - 다음: 나
      ### 나
      - 다음: 가
      """)
    let flow = StoryFlowMap(outline)
    #expect(flow.cards.map(\.column) == [0, 1])
    #expect(flow.edges.map(\.isBackward) == [false, true])
  }
}
