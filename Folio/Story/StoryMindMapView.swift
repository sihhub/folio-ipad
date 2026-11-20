import FolioCore
import SwiftUI

/// 마인드맵(명세 7단계 「보기」): 가운데 작품 제목, 좌우로 장, 장 바깥쪽에 포인트.
/// 포인트를 누르면 상세로 들어가고, 장을 누르면 「＋ 포인트」가 그 장에 붙인다. 길게 눌러 고친다.
struct StoryMindMapView: View {
  let outlined: Story.Outlined
  let title: String
  @Bindable var story: StoryModel
  /// 포인트의 첫 장면 썸네일.
  let thumbnail: (String) -> UIImage?

  private var outline: StoryOutline { outlined.outline }

  var body: some View {
    let layout = StoryMindMap(outline)
    StoryCanvas(
      bounds: layout.bounds, focus: focusPoint(layout), onFocused: { story.didFocus() }
    ) { t in
      ZStack(alignment: .topLeading) {
        Color.clear.contentShape(Rectangle())
          .onTapGesture { story.pick(nil) }
        branches(layout, t)
        ForEach(layout.episodes, id: \.episodeID) { node in
          pointLabel(node, layout, t)
        }
        ForEach(layout.chapters, id: \.chapterID) { node in
          chapterNode(node, layout, t)
        }
        rootNode(layout, t)
      }
    }
  }

  private func focusPoint(_ layout: StoryMindMap) -> (point: CGPoint, stamp: Int)? {
    guard let focus = story.focus, let index = outlined.episode(of: focus.pointID),
      let node = layout.episode(index)
    else { return nil }
    return (node.point, focus.stamp)
  }

  private func isPicked(_ chapterIndex: Int) -> Bool {
    guard let pick = story.pickedChapter else { return false }
    let id = outlined.chapterIDs[chapterIndex]
    switch pick {
    case .untitled: return id == nil
    case .chapter(let picked): return id == picked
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
        context.stroke(
          curve(from: start, to: t.point(node.point)),
          with: .color(StoryPalette.color(chapter, in: outline).opacity(0.5)),
          style: SwiftUI.StrokeStyle(lineWidth: max(1, t.size(1.6)), lineCap: .round))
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
          .fill(Color.white.opacity(0.92))
      )
      .fixedSize()
      .position(t.point(.zero))
      .accessibilityLabel("작품 \(title)")
  }

  private func chapterNode(
    _ node: StoryMindMap.ChapterNode, _ layout: StoryMindMap, _ t: StoryTransform
  ) -> some View {
    let chapter = outline.chapters[node.chapterID]
    let color = StoryPalette.color(chapter, in: outline)
    let picked = isPicked(node.chapterID)
    let id = outlined.chapterIDs[node.chapterID]
    return Button {
      story.pick(id.map { .chapter($0) } ?? .untitled)
    } label: {
      Text(chapter.title)
        .font(.system(size: t.size(15), weight: .semibold))
        .foregroundStyle(Theme.text)
        .lineLimit(1)
        .padding(.horizontal, t.size(14))
        .frame(height: t.size(34))
        .background(Capsule().fill(Theme.surface))
        .background(Capsule().fill(color.opacity(picked ? 0.55 : 0.28)))
        .overlay(
          Capsule().strokeBorder(
            picked ? Color.white : color.opacity(0.8), lineWidth: t.size(picked ? 2.5 : 1.5))
        )
        .frame(maxWidth: t.size(layout.metrics.chapterWidth))
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .contextMenu {
      if let id { StoryChapterMenu(story: story, chapterID: id) }
    }
    .position(t.point(node.point))
    .accessibilityLabel("장 \(chapter.title)")
    .accessibilityAddTraits(picked ? .isSelected : [])
  }

  private func pointLabel(
    _ node: StoryMindMap.EpisodeNode, _ layout: StoryMindMap, _ t: StoryTransform
  ) -> some View {
    let episode = outline.episodes[node.episodeID]
    let pointID = outlined.pointIDs[node.episodeID]
    let color = StoryPalette.color(outline.chapters[episode.chapterID], in: outline)
    let width = t.size(layout.metrics.episodeWidth)
    let dot = Circle().fill(color).frame(width: t.size(8), height: t.size(8))
    let image = thumbnail(pointID)
    let thumb = image.map { image in
      Image(uiImage: image).resizable().scaledToFill()
        .frame(
          width: t.size(min(56, 32 * image.size.width / max(image.size.height, 1))),
          height: t.size(32)
        )
        .clipShape(RoundedRectangle(cornerRadius: t.size(3), style: .continuous))
        .overlay(
          RoundedRectangle(cornerRadius: t.size(3), style: .continuous)
            .strokeBorder(color.opacity(0.7), lineWidth: 1))
    }
    let label = Text(episode.title)
      .font(.system(size: t.size(14)))
      .foregroundStyle(Theme.text.opacity(0.9))
      .lineLimit(1)
    return Button {
      story.openDetail(pointID)
    } label: {
      HStack(spacing: t.size(8)) {
        if node.side == .right {
          dot
          thumb
          label
        } else {
          label
          thumb
          dot
        }
      }
      .padding(.vertical, t.size(5))
      .padding(.horizontal, t.size(6))
      .contentShape(Rectangle())
      .frame(width: width, alignment: node.side == .right ? .leading : .trailing)
    }
    .buttonStyle(.plain)
    .contextMenu { StoryPointMenu(story: story, pointID: pointID) }
    // 점이 배치 자리에 오게, 글자 칸을 바깥쪽으로 민다.
    .position(
      x: t.point(node.point).x
        + (node.side == .right ? width / 2 - t.size(10) : -width / 2 + t.size(10)),
      y: t.point(node.point).y
    )
    .accessibilityLabel("포인트 \(episode.title)")
  }
}

/// 포인트를 길게 눌렀을 때(마인드맵·흐름): 이름 바꾸기 · 장 안에서 앞으로/뒤로 옮기기 · 지우기.
struct StoryPointMenu: View {
  @Bindable var story: StoryModel
  let pointID: String

  var body: some View {
    Button("이름 바꾸기", systemImage: "pencil") {
      story.promptText = story.story.point(pointID)?.title ?? ""
      story.prompt = .renamePoint(pointID)
    }
    Button("앞으로 옮기기", systemImage: "arrow.up") { story.movePoint(pointID, by: -1) }
      .disabled(!story.story.canMove(pointID, by: -1))
    Button("뒤로 옮기기", systemImage: "arrow.down") { story.movePoint(pointID, by: 1) }
      .disabled(!story.story.canMove(pointID, by: 1))
    Divider()
    Button("지우기", systemImage: "trash", role: .destructive) {
      story.prompt = .deletePoint(pointID)
    }
  }
}

/// 장을 길게 눌렀을 때: 이름 바꾸기 · 지우기.
struct StoryChapterMenu: View {
  @Bindable var story: StoryModel
  let chapterID: String

  var body: some View {
    Button("이름 바꾸기", systemImage: "pencil") {
      story.promptText = story.story.chapter(chapterID)?.title ?? ""
      story.prompt = .renameChapter(chapterID)
    }
    Button("지우기", systemImage: "trash", role: .destructive) {
      if story.story.points(in: chapterID).isEmpty {
        story.deleteChapter(chapterID)
      } else {
        story.prompt = .deleteChapter(chapterID)
      }
    }
  }
}
