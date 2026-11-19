import FolioCore
import SwiftUI

/// 책 안(명세 「서재와 책」): 위쪽 탭 「캐릭터 스케치 · 세계관 스케치 · 스토리 스케치」, 그 아래 높이가 다른 썸네일 카드가 엇갈려 쌓인다.
struct BookView: View {
  @Bindable var app: AppModel
  @State private var creating: BookTab?
  @State private var renaming: SketchCard?
  @State private var renameText = ""
  @State private var deleting: SketchCard?
  @State private var pending: SketchRef?
  /// 참고 탭 안에서 앱에 들어 있는 포즈 모음(명세 6단계 「포즈 라이브러리」)을 보는지.
  @State private var showsPoses = false

  var body: some View {
    VStack(spacing: 0) {
      topBar
      if app.tab == .references {
        ReferenceShelfPicker(showsPoses: $showsPoses)
        if showsPoses {
          PoseLibraryView(app: app)
        } else {
          ReferenceBoardView(app: app)
        }
      } else {
        gallery
      }
    }
    .background(Theme.background)
    .sheet(item: $creating) { tab in
      NewSketchSheet(app: app, tab: tab)
    }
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

  /// 캐릭터·세계관·스토리 스케치 탭.
  private var gallery: some View {
    GeometryReader { geo in
      ScrollView {
        let cards = app.cards(app.tab)
        if cards.isEmpty {
          empty
            .frame(width: geo.size.width)
            .padding(.top, geo.size.height * 0.22)
        } else {
          // 11인치 세로에서 세 줄, 13인치 세로에서 네 줄, 13인치 가로에서 다섯 줄.
          let columns = max(2, Int((geo.size.width - 48 + 20) / 230))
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
      if app.tab == .references {
        ReferenceAddMenu(app: app)
          .opacity(showsPoses ? 0 : 1)
          .disabled(showsPoses)
      } else {
        Button("새로 만들기", systemImage: "plus") { creating = app.tab }
          .buttonStyle(PillButtonStyle(prominent: true))
          .fixedSize()
      }
    }
    .padding(.horizontal, 24)
    .padding(.vertical, 12)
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
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Text(card.name).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
        if let detail = card.detail {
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
    switch card.ref {
    case .character: "캐릭터 이름"
    case .scene: "스토리 스케치 이름"
    case .world: "세계관 스케치 이름"
    }
  }

  private var deleteMessage: String {
    guard let card = deleting else { return "" }
    if case .character(let id) = card.ref {
      let scenes = app.sceneCount(of: id)
      let extra = scenes > 0 ? "와 이 캐릭터의 스토리 스케치 \(scenes)개가" : "가"
      return "설정화\(extra) 함께 지워지고 되돌릴 수 없습니다. 교환 폴더에 추출한 파일은 남습니다."
    }
    return "그린 그림도 함께 지워지고 되돌릴 수 없습니다."
  }

  // MARK: 빈 탭

  private var empty: some View {
    let tab = app.tab
    let noCharacters = tab == .stories && app.contents.characters.isEmpty
    return VStack(spacing: 12) {
      Text("아직 \(tab.title)가 없습니다").font(.headline).foregroundStyle(Theme.text)
      Text(emptyLine(tab, noCharacters: noCharacters))
        .font(.subheadline).foregroundStyle(Theme.secondaryText)
        .multilineTextAlignment(.center)
      Group {
        if noCharacters {
          Button("캐릭터 스케치 만들기") {
            app.tab = .characters
            creating = .characters
          }
        } else {
          Button("새 \(tab.title)") { creating = tab }
        }
      }
      .buttonStyle(PillButtonStyle(prominent: true))
      .padding(.top, 8)
    }
    .padding(.horizontal, 40)
  }

  private func emptyLine(_ tab: BookTab, noCharacters: Bool) -> String {
    switch tab {
    case .characters: "정면·옆·뒤 설정화 틀(기초선)을 깔고 그 위에 그립니다."
    case .worlds: "기본 세계를 걷거나 돌며 구도를 찾고, 그 시점의 선을 깔아 배경·장소를 그립니다."
    case .stories:
      noCharacters
        ? "스토리 스케치는 책 안의 캐릭터로 장면을 잡습니다. 먼저 캐릭터 스케치를 만드세요."
        : "책 안의 캐릭터 하나를 골라, 그 캐릭터 비율의 마네킹으로 장면 구도를 잡습니다."
    case .references: ""
    }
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

/// 「새로 만들기」 창. 캐릭터는 이름, 세계관은 이름·화면 비율·기본 세계, 스토리는 이름·화면 비율·책 안의 캐릭터.
struct NewSketchSheet: View {
  @Bindable var app: AppModel
  let tab: BookTab
  @State private var name = ""
  @State private var aspect: FrameAspect = .wide
  @State private var characterID: String?
  @State private var worldID = World.builtIn[0].id
  @State private var error: String?
  @State private var working = false
  @Environment(\.dismiss) private var dismiss

  private var characters: [SketchCard] { app.contents.characters }

  var body: some View {
    // 세계관은 기본 세계 그림까지 있어 11인치 세로에서 창보다 길 수 있다 — 넘치면 스크롤한다.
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
      if tab != .characters { aspectPicker }
      if tab == .worlds { WorldPicker(selection: $worldID) }
      if tab == .stories { characterPicker }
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
      if characterID == nil { characterID = characters.first.flatMap(characterIDOf) }
    }
  }

  private var canCreate: Bool {
    !name.trimmingCharacters(in: .whitespaces).isEmpty
      && (tab != .stories || characterID != nil)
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

  private var characterPicker: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("캐릭터").font(.subheadline).foregroundStyle(Theme.secondaryText)
      if characters.isEmpty {
        Text("이 책에 캐릭터가 없습니다. 먼저 캐릭터 스케치를 만드세요.")
          .font(.callout).foregroundStyle(Theme.secondaryText)
      } else {
        ScrollView(.horizontal) {
          HStack(spacing: 12) {
            ForEach(characters) { card in
              let id = characterIDOf(card)
              let selected = id != nil && id == characterID
              Button {
                characterID = id
              } label: {
                VStack(spacing: 6) {
                  Color.clear
                    .frame(width: 72, height: 90)
                    .overlay {
                      if let image = app.thumbnail(card.ref) {
                        Image(uiImage: image).resizable().scaledToFill()
                      } else {
                        Theme.raised
                      }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(
                      RoundedRectangle(cornerRadius: 4).strokeBorder(
                        Color.white, lineWidth: selected ? 2 : 0))
                  Text(card.name).font(.caption).lineLimit(1)
                    .foregroundStyle(selected ? Theme.text : Theme.secondaryText)
                    .frame(width: 80)
                }
              }
              .buttonStyle(.plain)
              .accessibilityLabel("캐릭터 \(card.name)")
              .accessibilityAddTraits(selected ? .isSelected : [])
            }
          }
          .padding(2)
        }
        .scrollIndicators(.hidden)
        Text("고른 캐릭터의 비율로 마네킹이 깔리고, 그 캐릭터의 장면으로 저장됩니다.")
          .font(.caption).foregroundStyle(Theme.tertiaryText)
      }
    }
  }

  private func characterIDOf(_ card: SketchCard) -> String? {
    if case .character(let id) = card.ref { return id }
    return nil
  }

  private func create() {
    guard canCreate, !working else { return }
    working = true
    let (name, aspect, characterID, worldID) = (name, aspect, characterID, worldID)
    Task {
      let failure: String? =
        switch tab {
        case .characters: await app.createCharacter(named: name)
        case .worlds:
          await app.createWorld(named: name, aspect: aspect, world: World.named(worldID))
        case .stories:
          await app.createStory(named: name, aspect: aspect, characterID: characterID ?? "")
        case .references: nil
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
