import FolioCore
import SwiftUI

/// 마인드맵(명세 7단계 「보기」): 가운데 작품 제목, 좌우로 장, 장 바깥쪽에 에피소드.
struct StoryMindMapView: View {
  let outline: StoryOutline
  let title: String
  @Bindable var story: StoryModel
  var trailingInset: CGFloat

  private var layout: StoryMindMap { StoryMindMap(outline) }

  var body: some View {
    let layout = layout
    StoryCanvas(bounds: layout.bounds, trailingInset: trailingInset, focus: focusPoint(layout)) {
      t in
      ZStack(alignment: .topLeading) {
        Color.clear.contentShape(Rectangle())
          .onTapGesture { story.select(nil) }
        branches(layout, t)
        ForEach(layout.episodes, id: \.episodeID) { node in
          episodeLabel(node, layout, t)
        }
        ForEach(layout.chapters, id: \.chapterID) { node in
          chapterNode(node, layout, t)
        }
        rootNode(layout, t)
      }
    }
  }

  private func focusPoint(_ layout: StoryMindMap) -> (point: CGPoint, stamp: Int)? {
    guard let focus = story.focus else { return nil }
    switch focus.selection {
    case .work: return (.zero, focus.stamp)
    case .chapter(let id): return layout.chapter(id).map { ($0.point, focus.stamp) }
    case .episode(let id): return layout.episode(id).map { ($0.point, focus.stamp) }
    }
  }

  // MARK: 가지

  private func branches(_ layout: StoryMindMap, _ t: StoryTransform) -> some View {
    Canvas { context, _ in
      let root = t.point(.zero)
      for node in layout.chapters {
        let color = StoryPalette.color(outline.chapters[node.chapterID], in: outline)
        context.stroke(
          curve(from: root, to: t.point(node.point)), with: .color(color.opacity(0.75)),
          style: SwiftUI.StrokeStyle(lineWidth: max(1.5, t.size(3.5)), lineCap: .round))
      }
      for node in layout.episodes {
        let chapter = outline.chapters[node.chapterID]
        let start = layout.chapter(node.chapterID).map { t.point($0.point) } ?? root
        let selected = story.selection == .episode(node.episodeID)
        context.stroke(
          curve(from: start, to: t.point(node.point)),
          with: .color(StoryPalette.color(chapter, in: outline).opacity(selected ? 0.95 : 0.5)),
          style: SwiftUI.StrokeStyle(
            lineWidth: max(1, t.size(selected ? 2.4 : 1.6)), lineCap: .round))
      }
    }
    .allowsHitTesting(false)
  }

  /// 옆으로 나가는 부드러운 곡선(가로로 먼저 뻗었다가 꺾인다).
  private func curve(from a: CGPoint, to b: CGPoint) -> Path {
    var path = Path()
    path.move(to: a)
    let dx = (b.x - a.x) * 0.5
    path.addCurve(
      to: b, control1: CGPoint(x: a.x + dx, y: a.y), control2: CGPoint(x: b.x - dx, y: b.y))
    return path
  }

  // MARK: 마디

  private func rootNode(_ layout: StoryMindMap, _ t: StoryTransform) -> some View {
    let selected = story.selection == .work
    return Button {
      story.select(.work)
    } label: {
      Text(title)
        .font(.system(size: t.size(19), weight: .bold, design: .serif))
        .foregroundStyle(Color.black)
        .lineLimit(2)
        .multilineTextAlignment(.center)
        .padding(.horizontal, t.size(18))
        .padding(.vertical, t.size(12))
        .frame(maxWidth: t.size(layout.metrics.rootWidth))
        .background(
          RoundedRectangle(cornerRadius: t.size(16), style: .continuous)
            .fill(Color.white.opacity(selected ? 1 : 0.92))
        )
        .overlay(
          RoundedRectangle(cornerRadius: t.size(16), style: .continuous)
            .strokeBorder(Color.white, lineWidth: selected ? t.size(3) : 0)
            .padding(-t.size(4))
        )
        .fixedSize()
    }
    .buttonStyle(.plain)
    .position(t.point(.zero))
    .accessibilityLabel("작품 \(title)")
  }

  private func chapterNode(
    _ node: StoryMindMap.ChapterNode, _ layout: StoryMindMap, _ t: StoryTransform
  ) -> some View {
    let chapter = outline.chapters[node.chapterID]
    let color = StoryPalette.color(chapter, in: outline)
    let selected = story.selection == .chapter(chapter.id)
    return Button {
      story.select(.chapter(chapter.id))
    } label: {
      Text(chapter.title)
        .font(.system(size: t.size(15), weight: .semibold))
        .foregroundStyle(Theme.text)
        .lineLimit(1)
        .padding(.horizontal, t.size(14))
        .frame(height: t.size(34))
        .background(Capsule().fill(Theme.surface))
        .background(Capsule().fill(color.opacity(selected ? 0.55 : 0.28)))
        .overlay(Capsule().strokeBorder(color.opacity(selected ? 1 : 0.8), lineWidth: t.size(1.5)))
        .frame(maxWidth: t.size(layout.metrics.chapterWidth))
        .fixedSize(horizontal: false, vertical: true)
    }
    .buttonStyle(.plain)
    .position(t.point(node.point))
    .accessibilityLabel("장 \(chapter.title)")
  }

  private func episodeLabel(
    _ node: StoryMindMap.EpisodeNode, _ layout: StoryMindMap, _ t: StoryTransform
  ) -> some View {
    let episode = outline.episodes[node.episodeID]
    let color = StoryPalette.color(outline.chapters[episode.chapterID], in: outline)
    let selected = story.selection == .episode(episode.id)
    let width = t.size(layout.metrics.episodeWidth)
    let dot = Circle().fill(color).frame(
      width: t.size(selected ? 11 : 8), height: t.size(selected ? 11 : 8))
    let label = Text(episode.title)
      .font(.system(size: t.size(14), weight: selected ? .semibold : .regular))
      .foregroundStyle(selected ? Theme.text : Theme.text.opacity(0.88))
      .lineLimit(1)
    return Button {
      story.select(.episode(episode.id))
    } label: {
      HStack(spacing: t.size(8)) {
        if node.side == .right {
          dot
          label
        } else {
          label
          dot
        }
      }
      .padding(.vertical, t.size(5))
      .padding(.horizontal, t.size(6))
      .background(
        Capsule().fill(Color.white.opacity(selected ? 0.14 : 0))
      )
      .contentShape(Rectangle())
      .frame(width: width, alignment: node.side == .right ? .leading : .trailing)
    }
    .buttonStyle(.plain)
    // 점이 배치 자리에 오게, 글자 칸을 바깥쪽으로 민다.
    .position(
      x: t.point(node.point).x
        + (node.side == .right ? width / 2 - t.size(10) : -width / 2 + t.size(10)),
      y: t.point(node.point).y
    )
    .accessibilityLabel("에피소드 \(episode.title)")
  }
}
