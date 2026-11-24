import FolioCore
import SwiftUI

/// 책 안(명세 「서재와 책」): 위쪽 탭 「캐릭터 설정 · 미술 설정 · 물건 설정 · 스토리」, 설정 탭마다 그 아래 작은 전환
/// 「내 스케치 | 참고 스케치」(명세 6단계), 그 아래 높이가 다른 썸네일 카드가 엇갈려 쌓인다. 스토리 탭은 스토리를 짜고, 포인트를
/// 누르면 화면 전체로 상세가 덮인다(명세 7단계).
struct BookView: View {
  @Bindable var app: AppModel
  @State private var creating: BookTab?
  @State private var renaming: SketchCard?
  @State private var renameText = ""
  @State private var deleting: SketchCard?
  @State private var pending: SketchRef?
  /// 탭마다 참고 스케치를 보는지 — 탭을 오가도 탭마다 기억한다.
  @State private var showsReferences: Set<BookTab> = demoShowsReferences()

  private var showingReferences: Bool { showsReferences.contains(app.tab) }

  private var showsPointDetail: Bool { app.tab == .story && app.story.detailPointID != nil }

  var body: some View {
    VStack(spacing: 0) {
      topBar
      if app.tab == .story {
        StoryScreen(app: app, story: app.story)
      } else {
        shelfPicker
        if showingReferences {
          ReferenceSketchesView(app: app, kind: app.tab.kind)
            .id(app.tab)
        } else {
          gallery
        }
      }
    }
    .background(Theme.background)
    // 상세 아래의 보기는 그대로 두어, 돌아가면 보던 자리에서 그 포인트로 옮겨 간다.
    .accessibilityHidden(showsPointDetail)
    .overlay {
      if app.tab == .story, let id = app.story.detailPointID {
        StoryPointDetail(app: app, story: app.story, pointID: id)
          .transition(.opacity.combined(with: .scale(scale: 0.985)))
      }
    }
    .animation(.easeOut(duration: 0.22), value: app.story.detailPointID)
    .modifier(StoryPrompts(app: app, story: app.story))
    .sheet(item: $creating) { tab in
      NewPictureSheet(kind: tab.kind) { aspect in
        Task {
          if let error = await app.createBlank(kind: tab.kind, aspect: aspect) {
            app.message = error
          }
        }
      }
    }
    .task { if demoNewSheet() { creating = app.tab } }
    .alert(
      renaming.map(renameTitle) ?? "",
      isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    ) {
      TextField("이름", text: $renameText)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
      Button("바꾸기") {
        guard let card = renaming else { return }
        let name = renameText
        Task { if let error = await app.rename(card, to: name) { app.message = error } }
      }
      Button("취소", role: .cancel) {}
    } message: {
      if case .character = renaming?.ref {
        Text("예전 설정화는 캐릭터 이름이 곧 폴더 이름이라 앱 전체에서 하나만 쓸 수 있습니다.")
      }
    }
    .alert(
      "「\(deleting?.name ?? "")」을 지울까요?",
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    ) {
      Button("삭제", role: .destructive) {
        guard let card = deleting else { return }
        Task { await app.delete(card) }
      }
      Button("취소", role: .cancel) {}
    } message: {
      Text(deleteMessage)
    }
  }

  /// 설정 탭의 「내 스케치」.
  private var gallery: some View {
    GeometryReader { geo in
      ScrollView {
        let cards = app.cards(app.tab)
        // 11인치 세로에서 세 줄, 13인치 세로에서 네 줄, 13인치 가로에서 다섯 줄.
        let columns = max(2, Int((geo.size.width - 48 + 20) / 230))
        if cards.isEmpty {
          empty
            .frame(width: geo.size.width)
            .padding(.top, geo.size.height * 0.22)
        } else {
          MasonryLayout(columns: columns, spacing: 20) {
            ForEach(cards) { card in
              cardView(card)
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

  // MARK: 위쪽 줄

  private var topBar: some View {
    CenteredBarLayout(spacing: 12) {
      HStack(spacing: 10) {
        Button {
          Task { await app.showLibrary() }
        } label: {
          HStack(spacing: 4) {
            Image(systemName: "chevron.left").font(.body.weight(.semibold))
            Text("서재")
          }
          .foregroundStyle(Theme.secondaryText)
          .frame(height: 36)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        Text(app.currentBook?.title ?? "")
          .font(.headline).foregroundStyle(Theme.text)
          .lineLimit(1)
      }
      tabs
      if app.tab == .story {
        StoryToolbar(app: app, story: app.story)
      } else if showingReferences {
        ReferenceAddMenu(app: app, kind: app.tab.kind)
      } else {
        Button("새로 만들기", systemImage: "plus") { creating = app.tab }
          .buttonStyle(PillButtonStyle(prominent: true))
          .fixedSize()
      }
    }
    .padding(.horizontal, 24)
    .padding(.vertical, 12)
  }

  /// 「내 스케치 | 참고 스케치」.
  private var shelfPicker: some View {
    HStack(spacing: 16) {
      Picker(
        "\(app.tab.title) 보기",
        selection: Binding(
          get: { showingReferences },
          set: { shows in
            if shows { showsReferences.insert(app.tab) } else { showsReferences.remove(app.tab) }
          })
      ) {
        Text("내 스케치").tag(false)
        Text("참고 스케치").tag(true)
      }
      .pickerStyle(.segmented)
      .fixedSize()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 24)
    .padding(.bottom, 4)
  }

  private var tabs: some View {
    HStack(spacing: 4) {
      ForEach(BookTab.allCases) { tab in
        let selected = app.tab == tab
        Button {
          app.tab = tab
        } label: {
          Text(tab.title)
            .font(.subheadline.weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? Theme.text : Theme.tertiaryText)
            .padding(.horizontal, 10)
            .frame(height: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
    .fixedSize()
  }

  // MARK: 카드

  private func cardView(_ card: SketchCard) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      Color.clear
        .aspectRatio(card.aspect, contentMode: .fit)
        .overlay {
          if let image = app.thumbnail(card.ref) {
            Image(uiImage: image).resizable().scaledToFill()
          } else {
            Theme.surface
          }
        }
        .overlay {
          if pending == card.ref {
            Color.black.opacity(0.35)
            ProgressView()
          }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        // 원본이 있는 그림(명세 11단계)은 빈 그림·예전 문서와 함께 놓여 작은 표시로 가른다.
        .overlay(alignment: .topLeading) {
          if card.isStudy { StudyBadge().padding(6) }
        }
      Text(card.name).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
    }
    .contentShape(Rectangle())
    .onTapGesture { open(card) }
    .contextMenu {
      Button("이름 바꾸기", systemImage: "pencil") {
        renameText = card.name
        renaming = card
      }
      Button("삭제", systemImage: "trash", role: .destructive) { deleting = card }
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { open(card) }
  }

  private func open(_ card: SketchCard) {
    guard pending == nil else { return }
    pending = card.ref
    Task {
      await app.open(card.ref)
      pending = nil
    }
  }

  private func renameTitle(_ card: SketchCard) -> String {
    if case .character = card.ref { return "캐릭터 이름" }
    return "그림 이름"
  }

  private var deleteMessage: String { "그린 그림도 함께 지워지고 되돌릴 수 없습니다." }

  // MARK: 빈 탭

  private var empty: some View {
    let tab = app.tab
    return VStack(spacing: 12) {
      Text("아직 \(tab.kind.label) 그림이 없습니다").font(.headline).foregroundStyle(Theme.text)
      Text("「참고 스케치」의 그림을 「트레이싱」 · 「모작하기」로 따라 그리거나, 빈 그림에 그립니다.")
        .font(.subheadline).foregroundStyle(Theme.secondaryText)
        .multilineTextAlignment(.center)
      Button("새로 만들기") { creating = tab }
        .buttonStyle(PillButtonStyle(prominent: true))
        .padding(.top, 8)
    }
    .padding(.horizontal, 40)
  }

}

/// 원본이 있는 그림(모작) 카드 왼쪽 위의 작은 「모작」 표시. 밝은 썸네일 위에서도 읽히게 어두운 캡슐에 흰 글자.
struct StudyBadge: View {
  var body: some View {
    Text("모작")
      .font(.caption2.weight(.semibold))
      .foregroundStyle(Theme.text)
      .padding(.horizontal, 7)
      .padding(.vertical, 3)
      .background(Capsule().fill(Color.black.opacity(0.72)))
      .accessibilityLabel("모작")
  }
}

/// 높이가 다른 카드를 가장 짧은 줄에 차례로 쌓는다.
struct MasonryLayout: Layout {
  var columns: Int
  var spacing: CGFloat

  private func frames(width: CGFloat, subviews: Subviews) -> (frames: [CGRect], height: CGFloat) {
    let count = max(1, columns)
    let column = (width - spacing * CGFloat(count - 1)) / CGFloat(count)
    var heights = [CGFloat](repeating: 0, count: count)
    var frames: [CGRect] = []
    for subview in subviews {
      let size = subview.sizeThatFits(ProposedViewSize(width: column, height: nil))
      let index = heights.indices.min { heights[$0] < heights[$1] } ?? 0
      frames.append(
        CGRect(
          x: CGFloat(index) * (column + spacing), y: heights[index], width: column,
          height: size.height))
      heights[index] += size.height + spacing
    }
    return (frames, max((heights.max() ?? 0) - spacing, 0))
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? 800
    return CGSize(width: width, height: frames(width: width, subviews: subviews).height)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let placed = frames(width: bounds.width, subviews: subviews).frames
    for (subview, frame) in zip(subviews, placed) {
      subview.place(
        at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
        proposal: ProposedViewSize(width: frame.width, height: frame.height))
    }
  }
}

/// 빈 그림(명세 11단계)의 화면 비율 하나만 고르는 작은 창. 「새로 만들기」와 포인트 상세의 「＋ 장면 그리기」가 함께 쓴다.
/// 이름은 「캐릭터 N」처럼 정해지고, 만든 뒤 카드를 길게 눌러 바꾼다.
struct NewPictureSheet: View {
  let kind: ReferenceKind
  let choose: (PictureAspect) -> Void
  @State private var aspect: PictureAspect
  @Environment(\.dismiss) private var dismiss

  init(kind: ReferenceKind, choose: @escaping (PictureAspect) -> Void) {
    self.kind = kind
    self.choose = choose
    _aspect = State(initialValue: PictureAspect.preferred(for: kind))
  }

  var body: some View {
    // 창이 내용보다 길어도 위에서부터 놓이게 스크롤 안에 둔다.
    ScrollView { content }
      .scrollBounceBehavior(.basedOnSize)
      .frame(width: 580)
      .background(Theme.surface)
      .presentationBackground(Theme.surface)
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: 22) {
      VStack(alignment: .leading, spacing: 6) {
        Text("새 \(kind.label) 그림").font(.title2.weight(.bold)).foregroundStyle(Theme.text)
        Text("화면 비율을 고르면 빈 그림을 만들어 엽니다. 비율은 만든 뒤에 바꿀 수 없습니다.")
          .font(.subheadline).foregroundStyle(Theme.secondaryText)
      }
      HStack(spacing: 10) {
        ForEach(PictureAspect.allCases, id: \.self) { option in
          aspectButton(option)
        }
      }
      HStack {
        Spacer()
        Button("취소") { dismiss() }
          .buttonStyle(PillButtonStyle())
        Button("만들기") {
          dismiss()
          choose(aspect)
        }
        .buttonStyle(PillButtonStyle(prominent: true))
      }
    }
    .padding(28)
  }

  private func aspectButton(_ option: PictureAspect) -> some View {
    let selected = aspect == option
    let size = option.canvasSize
    return Button {
      aspect = option
    } label: {
      VStack(spacing: 8) {
        // 고르기 전에 모양을 볼 수 있게 비율대로 작은 틀을 그린다.
        RoundedRectangle(cornerRadius: 2)
          .fill(selected ? Color.white : Theme.tertiaryText.opacity(0.5))
          .aspectRatio(CGFloat(size.width) / CGFloat(size.height), contentMode: .fit)
          .frame(width: 44, height: 44)
        Text(option.label).font(.caption.monospacedDigit())
          .foregroundStyle(selected ? Theme.text : Theme.secondaryText)
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, 12)
      .background(RoundedRectangle(cornerRadius: 12).fill(selected ? Theme.raised : Color.clear))
      .overlay(
        RoundedRectangle(cornerRadius: 12).strokeBorder(
          selected ? Color.white.opacity(0.6) : Theme.hairline, lineWidth: 1)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("화면 비율 \(option.label)")
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
