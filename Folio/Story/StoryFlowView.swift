import FolioCore
import SwiftUI

/// 스토리 흐름(명세 7단계 「보기」): 게임 속 이야기 진행처럼 포인트 카드를 왼쪽에서 오른쪽으로 잇는다.
/// 카드를 누르면 상세로 들어가고, 길게 눌러 고친다.
struct StoryFlowView: View {
  let outlined: Story.Outlined
  @Bindable var story: StoryModel
  /// 포인트의 첫 장면 썸네일.
  let thumbnail: (String) -> UIImage?

  private var outline: StoryOutline { outlined.outline }

  /// 썸네일이 하나라도 있으면 카드를 키워 그 자리를 둔다(카드 크기는 흐름 전체가 같다).
  private static let thumbnailHeight: CGFloat = 64

  var body: some View {
    let thumbnails = outlined.pointIDs.map(thumbnail)
    var metrics = StoryFlowMap.Metrics()
    if thumbnails.contains(where: { $0 != nil }) {
      metrics.cardSize.height += Self.thumbnailHeight - 6
    }
    let layout = StoryFlowMap(outline, metrics: metrics)
    return StoryCanvas(
      bounds: layout.bounds.insetBy(dx: -40, dy: -34), focus: focusPoint(layout),
      onFocused: { story.didFocus() }, minFitScale: 0.8
    ) { t in
      ZStack(alignment: .topLeading) {
        arrows(layout, t)
        markers(layout, t)
        ForEach(layout.cards, id: \.episodeID) { card in
          cardView(card, thumbnail: thumbnails[card.episodeID], t)
        }
      }
    }
  }

  private func focusPoint(_ layout: StoryFlowMap) -> (point: CGPoint, stamp: Int)? {
    guard let focus = story.focus, let id = outlined.episode(of: focus.pointID),
      id < layout.cards.count
    else { return nil }
    let frame = layout.cards[id].frame
    return (CGPoint(x: frame.midX, y: frame.midY), focus.stamp)
  }

  // MARK: 화살표

  private func arrows(_ layout: StoryFlowMap, _ t: StoryTransform) -> some View {
    Canvas { context, _ in
      for edge in layout.edges {
        let from = t.rect(layout.cards[edge.link.from].frame)
        let to = t.rect(layout.cards[edge.link.to].frame)
        let color = Theme.secondaryText.opacity(0.75)
        let width = max(1, t.size(1.6))
        var path = Path()
        let start: CGPoint
        let end: CGPoint
        let control1: CGPoint
        let control2: CGPoint
        if edge.isBackward {
          // 되풀이: 카드 아래로 돌아 앞쪽 카드 밑으로 들어간다.
          start = CGPoint(x: from.midX, y: from.maxY)
          end = CGPoint(x: to.midX, y: to.maxY)
          let depth = t.size(70) + abs(start.x - end.x) * 0.12
          control1 = CGPoint(x: start.x, y: start.y + depth)
          control2 = CGPoint(x: end.x, y: end.y + depth)
        } else if let arcY = edge.arcY {
          // 열을 건너뛰는 화살표: 가장 높은 점이 사이 카드들 위(arcY)에 오게 들어 올린다.
          start = CGPoint(x: from.maxX, y: from.midY)
          end = CGPoint(x: to.minX, y: to.midY)
          let peak = t.point(CGPoint(x: 0, y: arcY)).y
          let lift = (8 * peak - start.y - end.y) / 6
          let dx = (end.x - start.x) * 0.12
          control1 = CGPoint(x: start.x + dx, y: lift)
          control2 = CGPoint(x: end.x - dx, y: lift)
        } else {
          start = CGPoint(x: from.maxX, y: from.midY)
          end = CGPoint(x: to.minX, y: to.midY)
          let dx = max(t.size(40), (end.x - start.x) * 0.5)
          control1 = CGPoint(x: start.x + dx, y: start.y)
          control2 = CGPoint(x: end.x - dx, y: end.y)
        }
        path.move(to: start)
        path.addCurve(to: end, control1: control1, control2: control2)
        context.stroke(
          path, with: .color(color),
          style: SwiftUI.StrokeStyle(
            lineWidth: width, lineCap: .round,
            dash: edge.isBackward ? [t.size(7), t.size(6)] : []))
        context.fill(arrowHead(at: end, from: control2, size: t.size(9)), with: .color(color))
        if let label = edge.link.label {
          // 3차 곡선의 가운데(t = 0.5).
          let mid = CGPoint(
            x: (start.x + 3 * control1.x + 3 * control2.x + end.x) / 8,
            y: (start.y + 3 * control1.y + 3 * control2.y + end.y) / 8)
          let text = context.resolve(
            Text(label).font(.system(size: t.size(12), weight: .medium)).foregroundStyle(
              Theme.text))
          let size = text.measure(in: CGSize(width: t.size(200), height: t.size(40)))
          let box = CGRect(
            x: mid.x - size.width / 2 - t.size(8), y: mid.y - size.height / 2 - t.size(4),
            width: size.width + t.size(16), height: size.height + t.size(8))
          context.fill(Capsule().path(in: box), with: .color(Theme.raised))
          context.stroke(
            Capsule().path(in: box), with: .color(Theme.hairline), lineWidth: 1)
          context.draw(text, in: box.insetBy(dx: t.size(8), dy: t.size(4)))
        }
      }
    }
    .allowsHitTesting(false)
  }

  private func arrowHead(at tip: CGPoint, from control: CGPoint, size: CGFloat) -> Path {
    var dx = tip.x - control.x
    var dy = tip.y - control.y
    let length = max(hypot(dx, dy), 0.001)
    dx /= length
    dy /= length
    var path = Path()
    path.move(to: tip)
    path.addLine(
      to: CGPoint(x: tip.x - dx * size - dy * size * 0.55, y: tip.y - dy * size + dx * size * 0.55))
    path.addLine(
      to: CGPoint(x: tip.x - dx * size + dy * size * 0.55, y: tip.y - dy * size - dx * size * 0.55))
    path.closeSubpath()
    return path
  }

  // MARK: 시작 · 끝 · 흐름 밖

  private func markers(_ layout: StoryFlowMap, _ t: StoryTransform) -> some View {
    let incoming = Set(layout.edges.filter { !$0.isBackward }.map(\.link.to))
    let outgoing = Set(layout.edges.map(\.link.from))
    let inFlow = layout.cards.filter { $0.column != nil }
    func tag(_ text: String, systemImage: String) -> some View {
      Label(text, systemImage: systemImage)
        .font(.system(size: t.size(11), weight: .semibold))
        .foregroundStyle(Theme.secondaryText)
        .fixedSize()
    }
    return ZStack(alignment: .topLeading) {
      ForEach(inFlow.filter { !incoming.contains($0.episodeID) }, id: \.episodeID) { card in
        tag("시작", systemImage: "flag.fill")
          .position(x: t.rect(card.frame).midX, y: t.rect(card.frame).minY - t.size(18))
      }
      ForEach(inFlow.filter { !outgoing.contains($0.episodeID) }, id: \.episodeID) { card in
        tag("끝", systemImage: "flag.checkered")
          .position(x: t.rect(card.frame).maxX + t.size(30), y: t.rect(card.frame).midY)
      }
      if let top = layout.detachedTop {
        Text("흐름 밖")
          .font(.system(size: t.size(13), weight: .semibold))
          .foregroundStyle(Theme.tertiaryText)
          .fixedSize()
          .position(t.point(CGPoint(x: 0, y: top - 22)))
          .offset(x: t.size(24))
      }
    }
    .allowsHitTesting(false)
  }

  // MARK: 카드

  private func cardView(_ card: StoryFlowMap.Card, thumbnail: UIImage?, _ t: StoryTransform)
    -> some View
  {
    let episode = outline.episodes[card.episodeID]
    let pointID = outlined.pointIDs[card.episodeID]
    let chapter = outline.chapters[episode.chapterID]
    let color = StoryPalette.color(chapter, in: outline)
    let frame = t.rect(card.frame)
    let shape = RoundedRectangle(cornerRadius: t.size(12), style: .continuous)
    return Button {
      story.openDetail(pointID)
    } label: {
      HStack(spacing: 0) {
        color.frame(width: t.size(5))
        VStack(alignment: .leading, spacing: t.size(4)) {
          Text(chapter.isUntitled ? " " : chapter.title)
            .font(.system(size: t.size(10.5), weight: .medium))
            .foregroundStyle(color)
            .lineLimit(1)
          Text(episode.title)
            .font(.system(size: t.size(15), weight: .semibold))
            .foregroundStyle(Theme.text)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
          Spacer(minLength: 0)
          if let thumbnail {
            Image(uiImage: thumbnail).resizable().scaledToFill()
              .frame(
                width: t.size(
                  min(
                    card.frame.width - 29,
                    Self.thumbnailHeight * thumbnail.size.width / max(thumbnail.size.height, 1))),
                height: t.size(Self.thumbnailHeight)
              )
              .clipShape(RoundedRectangle(cornerRadius: t.size(4), style: .continuous))
          } else {
            Text(episode.characters.isEmpty ? " " : episode.characters.joined(separator: " · "))
              .font(.system(size: t.size(11.5)))
              .foregroundStyle(Theme.tertiaryText)
              .lineLimit(1)
          }
        }
        .padding(.horizontal, t.size(12))
        .padding(.vertical, t.size(10))
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .frame(width: frame.width, height: frame.height)
      .background(shape.fill(Theme.surface))
      .clipShape(shape)
      .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 1))
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .contextMenu { StoryPointMenu(story: story, pointID: pointID) }
    .position(x: frame.midX, y: frame.midY)
    .accessibilityLabel("포인트 \(episode.title)")
  }
}
