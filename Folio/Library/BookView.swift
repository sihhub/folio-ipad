import FolioCore
import SwiftUI

/// 책 안(명세 「서재와 책」): 위쪽 탭 「캐릭터 설정 · 미술 설정 · 물건 설정 · 스토리」, 스케치 탭마다 그 아래 작은 전환
/// 「내 스케치 | 참고 스케치」(명세 6단계), 그 아래 높이가 다른 썸네일 카드가 엇갈려 쌓인다. 물건 설정은 분류별로 묶고 위쪽 칩으로
/// 거른다(명세 8단계). 스토리 탭은 스토리를 짜고, 포인트를 누르면 화면 전체로 상세가 덮인다(명세 7단계).
struct BookView: View {
  @Bindable var app: AppModel
  @State private var creating: BookTab?
  @State private var renaming: SketchCard?
  @State private var renameText = ""
  @State private var deleting: SketchCard?
  @State private var pending: SketchRef?
  /// 탭마다 참고 스케치를 보는지 — 탭을 오가도 탭마다 기억한다.
  @State private var showsReferences: Set<BookTab> = demoShowsReferences()
  /// 물건 설정 탭의 칩 「전체 · 탈것·메카 · 무기·도구 · 배치 소품」.
  @State private var objectFilter = demoObjectFilter()

  private var showingReferences: Bool { showsReferences.contains(app.tab) }

  private var showsPointDetail: Bool { app.tab == .story && app.story.detailPointID != nil }

  var body: some View {
    VStack(spacing: 0) {
      topBar
      if app.tab == .story {
        StoryScreen(app: app, story: app.story)
      } else {
        shelfPicker
        if showingReferences, let kind = app.tab.referenceKind {
          ReferenceSketchesView(app: app, kind: kind)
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
      NewSketchSheet(app: app, tab: tab, category: objectFilter.newCategory)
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
        Text("교환 폴더 안의 캐릭터 폴더 이름도 바뀝니다. 이미 추출한 폴더는 그대로 남습니다.")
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

  /// 설정 탭과 장면 스케치 탭.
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
        } else if app.tab == .objects {
          objectGallery(cards, columns: columns, width: geo.size.width)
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

  /// 물건 설정: 분류별 묶음(탈것·메카 → 무기·도구 → 배치 소품), 묶음 안은 최근 고친 것이 먼저(명세 8단계).
  @ViewBuilder
  private func objectGallery(_ cards: [SketchCard], columns: Int, width: CGFloat) -> some View {
    let groups = objectGroups(cards, filter: objectFilter) { $0.category ?? .placed }
    if groups.isEmpty, case .category(let category) = objectFilter {
      VStack(spacing: 12) {
        Text("아직 \(withSubject(category.label)) 없습니다").font(.headline).foregroundStyle(Theme.text)
        Button("새 \(category.label)") { creating = .objects }
          .buttonStyle(PillButtonStyle(prominent: true))
          .padding(.top, 8)
      }
      .frame(width: width)
      .padding(.top, 120)
    } else {
      VStack(alignment: .leading, spacing: 28) {
        ForEach(groups, id: \.category) { group in
          VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
              Text(group.category.label).font(.title3.weight(.bold)).foregroundStyle(Theme.text)
              Text("\(group.items.count)").font(.subheadline).foregroundStyle(Theme.tertiaryText)
            }
            MasonryLayout(columns: columns, spacing: 20) {
              ForEach(group.items) { card in cardView(card) }
            }
          }
        }
      }
      .padding(.horizontal, 24)
      .padding(.top, 12)
      .padding(.bottom, 40)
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
      } else if showingReferences, let kind = app.tab.referenceKind {
        ReferenceAddMenu(app: app, kind: kind)
      } else {
        Button("새로 만들기", systemImage: "plus") { creating = app.tab }
          .buttonStyle(PillButtonStyle(prominent: true))
          .fixedSize()
      }
    }
    .padding(.horizontal, 24)
    .padding(.vertical, 12)
  }

  /// 「내 스케치 | 참고 스케치」. 물건 설정의 내 스케치에서는 그 옆에 분류 칩.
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
      if app.tab == .objects, !showingReferences, !app.contents.objects.isEmpty {
        ObjectFilterChips(selection: $objectFilter)
      }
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
        // 모작 문서(명세 11단계)는 설정화와 함께 놓여 작은 표시로 가른다.
        .overlay(alignment: .topLeading) {
          if card.isStudy { StudyBadge().padding(6) }
        }
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Text(card.name).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
        if let detail = card.detail ?? placedLine(card) {
          Text(detail).font(.caption2).foregroundStyle(Theme.tertiaryText).lineLimit(1)
        }
      }
    }
    .contentShape(Rectangle())
    .onTapGesture { open(card) }
    .contextMenu {
      Button("이름 바꾸기", systemImage: "pencil") {
        renameText = card.name
        renaming = card
      }
      if case .world(let id) = card.ref {
        Button("이 장소의 물건", systemImage: "shippingbox") {
          Task { await app.showPlacedObjects(id, from: .gallery) }
        }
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

  /// 미술 설정 카드 아래 「물건 N」 — 놓인 물건이 있을 때만(명세 8단계 「놓이는 곳」).
  private func placedLine(_ card: SketchCard) -> String? {
    guard case .world(let id) = card.ref else { return nil }
    let count = app.placedObjects(in: id).count
    return count > 0 ? "물건 \(count)" : nil
  }

  private func renameTitle(_ card: SketchCard) -> String {
    switch card.ref {
    case .character: "캐릭터 이름"
    case .scene: "장면 스케치 이름"
    case .world: "미술 설정 이름"
    case .design: "물건 설정 이름"
    case .study: "모작 이름"
    }
  }

  private var deleteMessage: String {
    guard let card = deleting else { return "" }
    switch card.ref {
    case .character:
      return "설정화가 지워지고 되돌릴 수 없습니다. 장면 스케치와 교환 폴더에 추출한 파일은 남습니다."
    case .world(let id) where !app.placedObjects(in: id).isEmpty:
      return "그린 그림도 함께 지워지고 되돌릴 수 없습니다. 이 장소에 놓인 물건은 그대로 남고 연결만 빠집니다."
    default:
      return "그린 그림도 함께 지워지고 되돌릴 수 없습니다."
    }
  }

  // MARK: 빈 탭

  private var empty: some View {
    let tab = app.tab
    return VStack(spacing: 12) {
      Text("아직 \(withSubject(tab.title)) 없습니다").font(.headline).foregroundStyle(Theme.text)
      Text(emptyLine(tab))
        .font(.subheadline).foregroundStyle(Theme.secondaryText)
        .multilineTextAlignment(.center)
      Button("새 \(tab.title)") { creating = tab }
        .buttonStyle(PillButtonStyle(prominent: true))
        .padding(.top, 8)
    }
    .padding(.horizontal, 40)
  }

  private func emptyLine(_ tab: BookTab) -> String {
    switch tab {
    case .characters: "정면·옆·뒤 설정화 틀(기초선)을 깔고 그 위에 그립니다."
    case .worlds: "기본 세계를 걷거나 돌며 구도를 찾고, 그 시점의 선을 깔아 건물·거리·방·자연 같은 장소를 그립니다."
    case .objects:
      "탈것·메카, 손에 드는 무기·도구, 장소에 놓이는 소품을 정면·옆·위 3면도에 그립니다. 모눈과 크기 비교 사람(작은 것은 손)을 깔아 줍니다."
    case .story: ""
    }
  }
}

/// 모작 카드 왼쪽 위의 작은 「모작」 표시. 밝은 썸네일 위에서도 읽히게 어두운 캡슐에 흰 글자.
struct StudyBadge: View {
  var body: some View {
    Text("모작")
      .font(.caption2.weight(.semibold))
      .foregroundStyle(Theme.text)
      .padding(.horizontal, 7)
      .padding(.vertical, 3)
      .background(Capsule().fill(Color.black.opacity(0.72)))
      .accessibilityLabel("모작 문서")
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

/// 「새로 만들기」 창. 캐릭터는 이름, 미술 설정은 이름·화면 비율·기본 세계, 물건 설정은 이름·분류·크기.
/// 장면은 스토리의 포인트 상세에서 화면 비율만 골라 만든다(명세 7단계 「포인트 상세」).
struct NewSketchSheet: View {
  @Bindable var app: AppModel
  let tab: BookTab
  @State private var name = ""
  @State private var aspect: FrameAspect = .wide
  @State private var worldID = World.builtIn[0].id
  /// 물건 설정의 분류와 크기(가장 긴 변, m). 크기를 고르기 전에는 분류의 처음 크기다.
  @State private var category: ObjectCategory
  @State private var size: Double?
  @State private var error: String?
  @State private var working = false
  @Environment(\.dismiss) private var dismiss

  /// `category`: 처음 골라 둘 분류(물건 설정 탭의 칩).
  init(app: AppModel, tab: BookTab, category: ObjectCategory = .vehicle) {
    self.app = app
    self.tab = tab
    _category = State(initialValue: category)
  }

  var body: some View {
    // 미술 설정은 기본 세계 그림까지 있어 11인치 세로에서 창보다 길 수 있다 — 넘치면 스크롤한다.
    ScrollView { content }
      .scrollBounceBehavior(.basedOnSize)
      .frame(width: 580)
      .background(Theme.surface)
      .presentationBackground(Theme.surface)
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: 22) {
      Text("새 \(tab.title)").font(.title2.weight(.bold)).foregroundStyle(Theme.text)
      field
      if tab == .objects {
        ObjectFields(category: $category, size: $size)
      } else if tab != .characters {
        aspectPicker
      }
      if tab == .worlds { WorldPicker(selection: $worldID) }
      if let error {
        Text(error).font(.callout).foregroundStyle(Theme.danger)
      }
      HStack {
        Spacer()
        Button("취소") { dismiss() }
          .buttonStyle(PillButtonStyle())
        Button("만들기") { create() }
          .buttonStyle(PillButtonStyle(prominent: true))
          .disabled(!canCreate || working)
      }
    }
    .padding(28)
    .onAppear {
      if name.isEmpty { name = app.defaultName(for: tab) }
    }
  }

  private var canCreate: Bool {
    !name.trimmingCharacters(in: .whitespaces).isEmpty
  }

  private var field: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("이름").font(.subheadline).foregroundStyle(Theme.secondaryText)
      TextField(tab == .characters ? "예: 주인공" : "이름", text: $name)
        .font(.title3)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised))
        .submitLabel(.done)
        .onSubmit { if canCreate { create() } }
      if tab == .characters {
        Text("교환 폴더 안의 캐릭터 폴더 이름이 됩니다. 앱 전체에서 하나만 쓸 수 있습니다.")
          .font(.caption).foregroundStyle(Theme.tertiaryText)
      }
    }
  }

  private var aspectPicker: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("화면 비율").font(.subheadline).foregroundStyle(Theme.secondaryText)
      HStack(spacing: 10) {
        ForEach(FrameAspect.allCases, id: \.self) { option in
          let selected = aspect == option
          let size = option.canvasSize
          Button {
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
            .background(
              RoundedRectangle(cornerRadius: 12).fill(selected ? Theme.raised : Color.clear)
            )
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
      Text("화면 비율은 만든 뒤에 바꿀 수 없습니다.")
        .font(.caption).foregroundStyle(Theme.tertiaryText)
    }
  }

  private func create() {
    guard canCreate, !working else { return }
    working = true
    let (name, aspect, worldID, category) = (name, aspect, worldID, category)
    let size = size ?? category.defaultSize
    Task {
      let failure: String? =
        switch tab {
        case .characters: await app.createCharacter(named: name)
        case .worlds:
          await app.createWorld(named: name, aspect: aspect, world: World.named(worldID))
        case .objects: await app.createObject(named: name, category: category, size: size)
        case .story: nil
        }
      working = false
      if let failure {
        error = failure
      } else {
        dismiss()
      }
    }
  }
}

/// 「설정이」 · 「스케치가」 — 끝 글자에 받침이 있으면 「이」, 없으면 「가」.
func withSubject(_ word: String) -> String {
  guard let last = word.unicodeScalars.last, (0xAC00...0xD7A3).contains(last.value) else {
    return word + "이"
  }
  return word + ((last.value - 0xAC00) % 28 == 0 ? "가" : "이")
}
