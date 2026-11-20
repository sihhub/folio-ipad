import FolioCore
import SwiftUI

/// 오른쪽 상세 판(명세 7단계 「보기」). 에피소드·장·작품 하나를 자세히 보고, 앞뒤 에피소드로 옮겨 간다.
struct StoryDetailPanel: View {
  let outline: StoryOutline
  let title: String
  @Bindable var story: StoryModel
  let selection: StorySelection

  static let width: CGFloat = 380

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        header
        Spacer(minLength: 8)
        Button("닫기", systemImage: "xmark") { story.select(nil) }
          .labelStyle(.iconOnly)
          .buttonStyle(IconButtonStyle(size: 36))
      }
      .padding(.leading, 20)
      .padding(.trailing, 10)
      .padding(.top, 10)
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          switch selection {
          case .work: work
          case .chapter(let id): chapter(outline.chapters[id])
          case .episode(let id): episode(outline.episodes[id])
          }
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .scrollIndicators(.hidden)
    }
    .frame(width: Self.width)
    .frame(maxHeight: .infinity, alignment: .top)
    .floatingPanel()
  }

  @ViewBuilder private var header: some View {
    switch selection {
    case .work:
      Text("작품").font(.caption.weight(.semibold)).foregroundStyle(Theme.tertiaryText)
    case .chapter(let id):
      chapterTag(outline.chapters[id], prefix: "장")
    case .episode(let id):
      chapterTag(outline.chapters[outline.episodes[id].chapterID], prefix: nil)
    }
  }

  private func chapterTag(_ chapter: StoryChapter, prefix: String?) -> some View {
    Button {
      story.select(.chapter(chapter.id), move: true)
    } label: {
      HStack(spacing: 6) {
        Circle().fill(StoryPalette.color(chapter, in: outline)).frame(width: 8, height: 8)
        Text([prefix, chapter.title].compactMap { $0 }.joined(separator: " · "))
          .font(.caption.weight(.semibold))
          .foregroundStyle(Theme.secondaryText)
          .lineLimit(1)
      }
      .frame(height: 36)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(selection == .chapter(chapter.id))
  }

  // MARK: 작품

  @ViewBuilder private var work: some View {
    Text(title).font(.title2.weight(.bold)).foregroundStyle(Theme.text)
    Text("장 \(outline.chapters.filter { !$0.isUntitled }.count) · 에피소드 \(outline.episodes.count)")
      .font(.subheadline).foregroundStyle(Theme.secondaryText)
    if !outline.preface.isEmpty { prose(outline.preface) }
    section("장") {
      ForEach(outline.chapters) { chapter in
        row(
          chapter.title, detail: "에피소드 \(chapter.episodeIDs.count)",
          color: StoryPalette.color(chapter, in: outline)
        ) {
          story.select(.chapter(chapter.id), move: true)
        }
      }
    }
  }

  // MARK: 장

  @ViewBuilder private func chapter(_ chapter: StoryChapter) -> some View {
    Text(chapter.title).font(.title2.weight(.bold)).foregroundStyle(Theme.text)
    if let summary = chapter.summary {
      Text(summary).font(.body).foregroundStyle(Theme.secondaryText)
    }
    if !chapter.inFlow {
      Text("흐름에 잇지 않는 장입니다(흐름: 없음).").font(.caption).foregroundStyle(Theme.tertiaryText)
    }
    if !chapter.body.isEmpty { prose(chapter.body) }
    section("에피소드") {
      ForEach(chapter.episodeIDs, id: \.self) { id in
        let episode = outline.episodes[id]
        row(episode.title, detail: episode.summary, color: nil) {
          story.select(.episode(id), move: true)
        }
      }
    }
  }

  // MARK: 에피소드

  @ViewBuilder private func episode(_ episode: StoryEpisode) -> some View {
    Text(episode.title).font(.title2.weight(.bold)).foregroundStyle(Theme.text)
      .fixedSize(horizontal: false, vertical: true)
    if let summary = episode.summary {
      Text(summary).font(.body).foregroundStyle(Theme.secondaryText)
    }
    let facts = [
      ("인물", episode.characters.joined(separator: ", ")),
      ("장소", episode.places.joined(separator: ", ")),
      ("때", episode.when ?? ""),
    ].filter { !$0.1.isEmpty }
    if !facts.isEmpty {
      Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
        ForEach(facts, id: \.0) { fact in
          GridRow {
            Text(fact.0).font(.subheadline).foregroundStyle(Theme.tertiaryText)
            Text(fact.1).font(.subheadline).foregroundStyle(Theme.text)
          }
        }
      }
    }
    if !episode.body.isEmpty { prose(episode.body) }
    if !episode.openQuestions.isEmpty {
      section("정할 것") {
        ForEach(episode.openQuestions, id: \.self) { item in
          Label(item, systemImage: "questionmark.circle")
            .font(.subheadline)
            .foregroundStyle(Theme.secondaryText)
        }
      }
    }
    let before = outline.incoming(episode.id)
    let after = outline.outgoing(episode.id)
    if !before.isEmpty {
      section("앞") {
        ForEach(before, id: \.self) { link in
          linkRow(link.from, label: link.label, systemImage: "arrow.left")
        }
      }
    }
    if !after.isEmpty {
      section("다음") {
        ForEach(after, id: \.self) { link in
          linkRow(link.to, label: link.label, systemImage: "arrow.right")
        }
      }
    }
  }

  private func linkRow(_ id: Int, label: String?, systemImage: String) -> some View {
    let episode = outline.episodes[id]
    return Button {
      story.select(.episode(id), move: true)
    } label: {
      HStack(spacing: 10) {
        Image(systemName: systemImage).font(.footnote.weight(.semibold))
          .foregroundStyle(Theme.tertiaryText)
        VStack(alignment: .leading, spacing: 2) {
          if let label {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(Theme.secondaryText)
          }
          Text(episode.title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
            .multilineTextAlignment(.leading)
        }
        Spacer(minLength: 0)
        Circle().fill(StoryPalette.color(outline.chapters[episode.chapterID], in: outline))
          .frame(width: 7, height: 7)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 10)
      .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.raised))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  // MARK: 조각

  /// 마크다운 본문. 줄바꿈은 그대로 두고 굵게·기울임만 꾸민다.
  private func prose(_ text: String) -> some View {
    let attributed =
      (try? AttributedString(
        markdown: text,
        options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
      ?? AttributedString(text)
    return Text(attributed)
      .font(.body)
      .foregroundStyle(Theme.text.opacity(0.92))
      .lineSpacing(4)
      .textSelection(.enabled)
      .fixedSize(horizontal: false, vertical: true)
  }

  private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.caption.weight(.semibold)).foregroundStyle(Theme.tertiaryText)
      content()
    }
    .padding(.top, 4)
  }

  private func row(
    _ title: String, detail: String?, color: Color?, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 10) {
        if let color { Circle().fill(color).frame(width: 8, height: 8) }
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
            .multilineTextAlignment(.leading)
          if let detail {
            Text(detail).font(.caption).foregroundStyle(Theme.tertiaryText).lineLimit(2)
              .multilineTextAlignment(.leading)
          }
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
          .foregroundStyle(Theme.tertiaryText)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 10)
      .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.raised))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}
