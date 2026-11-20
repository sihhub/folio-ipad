import FolioCore
import SwiftUI

/// 장면 카드 하나: 썸네일(장면 비율 그대로, 높이를 맞춘다)과 이름. 포인트 상세와 장면 모음이 같이 쓴다.
struct StorySceneCard: View {
  @Bindable var app: AppModel
  let card: SketchCard
  let height: CGFloat
  var maxWidth: CGFloat = .infinity

  var body: some View {
    let width = min(height * card.aspect, maxWidth)
    VStack(alignment: .leading, spacing: 6) {
      Group {
        if let image = app.thumbnail(card.ref) {
          Image(uiImage: image).resizable().scaledToFill()
        } else {
          Theme.surface
        }
      }
      .frame(width: width, height: width / card.aspect)
      .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
      .overlay {
        if app.opening == card.ref {
          Color.black.opacity(0.35)
          ProgressView()
        }
      }
      // 세로로 긴 장면은 썸네일이 좁아 이름이 잘리지 않게 글자 칸을 조금 넓힌다.
      Text(card.name).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(2)
        .frame(width: max(width, 150), alignment: .leading)
    }
    .contentShape(Rectangle())
    .onTapGesture { Task { await app.openScene(card.ref) } }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("장면 \(card.name)")
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { Task { await app.openScene(card.ref) } }
  }
}

/// 장면을 길게 눌렀을 때: 이름 바꾸기 · 포인트로 옮기기 ▸ · 삭제.
struct StorySceneMenu: View {
  @Bindable var story: StoryModel
  let card: SketchCard
  var moveTitle = "포인트로 옮기기"

  var body: some View {
    let sceneID = card.sceneID ?? ""
    let current = story.story.point(containingScene: sceneID)?.id
    Button("이름 바꾸기", systemImage: "pencil") {
      story.promptText = card.name
      story.prompt = .renameScene(card)
    }
    Menu(moveTitle, systemImage: "arrow.right.square") {
      ForEach(story.story.orderedPoints) { point in
        Button {
          story.moveScene(sceneID, to: point.id)
        } label: {
          if point.id == current {
            Label(point.title, systemImage: "checkmark")
          } else {
            Text(point.title)
          }
        }
        .disabled(point.id == current)
      }
      Divider()
      Button("포인트 없는 장면") { story.moveScene(sceneID, to: nil) }
        .disabled(current == nil)
    }
    Divider()
    Button("삭제", systemImage: "trash", role: .destructive) { story.prompt = .deleteScene(card) }
  }
}

/// 왼쪽에서 오른쪽으로 놓다가 넘치면 다음 줄로(콘티처럼).
struct WrapLayout: Layout {
  var spacing: CGFloat = 16
  var lineSpacing: CGFloat = 18

  private func frames(width: CGFloat, subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
    var frames: [CGRect] = []
    var x: CGFloat = 0
    var y: CGFloat = 0
    var lineHeight: CGFloat = 0
    var widest: CGFloat = 0
    for subview in subviews {
      let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
      if x > 0, x + size.width > width {
        x = 0
        y += lineHeight + lineSpacing
        lineHeight = 0
      }
      frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
      x += size.width + spacing
      lineHeight = max(lineHeight, size.height)
      widest = max(widest, x - spacing)
    }
    return (frames, CGSize(width: widest, height: y + lineHeight))
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? 800
    return CGSize(width: width, height: frames(width: width, subviews: subviews).size.height)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let placed = frames(width: bounds.width, subviews: subviews).frames
    for (subview, frame) in zip(subviews, placed) {
      subview.place(
        at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
        proposal: ProposedViewSize(frame.size))
    }
  }
}

/// 장면 모음(명세 7단계 「보기」): 스토리의 장면을 포인트 순서대로 묶은 갤러리. 맨 끝은 「포인트 없는 장면」이다.
struct StorySceneCollection: View {
  @Bindable var app: AppModel
  @Bindable var story: StoryModel

  private struct SceneGroup: Identifiable {
    var point: Story.Point
    var cards: [SketchCard]
    var id: String { point.id }
  }

  var body: some View {
    let groups = story.story.orderedPoints.compactMap { point -> SceneGroup? in
      let cards = app.sceneCards(of: point)
      return cards.isEmpty ? nil : SceneGroup(point: point, cards: cards)
    }
    let loose = app.looseScenes
    GeometryReader { geo in
      ScrollView {
        if groups.isEmpty && loose.isEmpty {
          empty.frame(width: geo.size.width).padding(.top, geo.size.height * 0.22)
        } else {
          LazyVStack(alignment: .leading, spacing: 30) {
            ForEach(groups) { group in
              self.group(
                title: group.point.title,
                chapter: story.story.chapter(group.point.chapterID)?.title, group.cards)
            }
            if !loose.isEmpty {
              group(title: "포인트 없는 장면", chapter: nil, loose)
            }
          }
          .padding(.horizontal, 24)
          .padding(.top, 12)
          .padding(.bottom, 40)
        }
      }
      .scrollIndicators(.hidden)
    }
  }

  private func group(title: String, chapter: String?, _ cards: [SketchCard]) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(title).font(.headline).foregroundStyle(Theme.text).lineLimit(1)
        if let chapter {
          Text(chapter).font(.caption).foregroundStyle(Theme.tertiaryText).lineLimit(1)
        }
      }
      WrapLayout {
        ForEach(cards) { card in
          StorySceneCard(app: app, card: card, height: 130, maxWidth: 420)
            .contextMenu { StorySceneMenu(story: story, card: card) }
        }
      }
    }
  }

  private var empty: some View {
    VStack(spacing: 12) {
      Text("아직 장면이 없습니다").font(.headline).foregroundStyle(Theme.text)
      Text("포인트를 눌러 상세로 들어가 「＋ 장면 그리기」로 그립니다.")
        .font(.subheadline).foregroundStyle(Theme.secondaryText)
        .multilineTextAlignment(.center)
    }
    .padding(.horizontal, 40)
  }
}

extension SketchCard {
  var sceneID: String? {
    if case .scene(let id) = ref { return id }
    return nil
  }
}
