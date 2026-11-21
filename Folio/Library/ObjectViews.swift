import FolioCore
import SwiftUI

// 명세 8단계 「물건 설정」의 화면 조각: 분류 칩, 분류·크기 고르기, 「이 장소의 물건」 창, 「놓이는 곳」 창.

/// 물건 설정 탭 위쪽 칩 「전체 · 탈것·메카 · 무기·도구 · 배치 소품」.
struct ObjectFilterChips: View {
  @Binding var selection: ObjectFilter

  var body: some View {
    HStack(spacing: 6) {
      ForEach(ObjectFilter.allCases) { filter in
        let selected = selection == filter
        Button {
          selection = filter
        } label: {
          Text(filter.label)
            .font(.subheadline.weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.black : Theme.secondaryText)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(Capsule().fill(selected ? Color.white : Theme.raised))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
    .fixedSize()
  }
}

extension ObjectCategory {
  /// 고를 때 아래에 보이는 예(명세 8단계 표).
  var examples: String {
    switch self {
    case .vehicle: "열차, 증기선, 드론, 비행선, 로봇, 크레인"
    case .tool: "칼, 총, 지팡이, 가방, 공구 — 캐릭터가 손에 들거나 쓰는 것"
    case .placed: "실외기, 간판, 가로등, 우체통, 상자, 가구 — 장소에 놓이는 것"
    }
  }
}

/// 새 물건의 분류와 크기(가장 긴 변). 크기를 고르기 전(`size`가 nil)에는 분류의 처음 크기를 따른다(명세 8단계).
struct ObjectFields: View {
  @Binding var category: ObjectCategory
  @Binding var size: Double?

  var body: some View {
    VStack(alignment: .leading, spacing: 22) {
      VStack(alignment: .leading, spacing: 10) {
        Text("분류").font(.subheadline).foregroundStyle(Theme.secondaryText)
        HStack(spacing: 8) {
          ForEach(ObjectCategory.allCases) { option in
            let selected = category == option
            Button {
              category = option
            } label: {
              Text(option.label)
                .font(.callout.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.black : Theme.secondaryText)
                .lineLimit(1)
                .fixedSize()
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(Capsule().fill(selected ? Color.white : Theme.raised))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("분류 \(option.label)")
            .accessibilityAddTraits(selected ? .isSelected : [])
          }
        }
        Text(category.examples)
          .font(.caption).foregroundStyle(Theme.tertiaryText)
          .fixedSize(horizontal: false, vertical: true)
      }
      VStack(alignment: .leading, spacing: 10) {
        Text("크기 (가장 긴 변)").font(.subheadline).foregroundStyle(Theme.secondaryText)
        DesignSizeCapsules(
          selection: Binding(get: { size ?? category.defaultSize }, set: { size = $0 }))
        Text(
          "고른 크기가 칸 폭의 약 80%를 채우게 모눈과 크기 비교 사람을 깝니다. 만든 뒤 「⋯ › 분류 바꾸기 · 크기 바꾸기」로 바꿔도 그린 그림은 그대로입니다."
        )
        .font(.caption).foregroundStyle(Theme.tertiaryText)
        .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

/// 편집 화면 「⋯」의 「놓이는 곳…」(물건)과 「이 장소의 물건」(미술 설정). 창은 앱(`RootView`)이 띄운다.
struct PlaceLinks {
  var showPlaces: () -> Void = {}
  var showPlacedObjects: () -> Void = {}
}

/// 「이 장소의 물건」 창에서 고른 일. 창이 다 닫힌 뒤에 한다(`RootView`).
enum PlaceAction {
  case open(SketchRef)
  case create(name: String, category: ObjectCategory, size: Double)
}

/// 「이 장소의 물건」 창(명세 8단계 「놓이는 곳」): 그 미술 설정에 놓인 물건 카드를 분류별로 보인다. 누르면 그 물건을 열고,
/// 「＋ 새 물건」은 놓이는 곳을 이 장소로 정해 만든다.
struct PlacedObjectsSheet: View {
  @Bindable var app: AppModel
  let window: PlaceWindow
  let onChoose: (PlaceAction) -> Void
  @State private var creating = demoPlacedCreate()
  @State private var name = ""
  @State private var category = ObjectCategory.placed
  @State private var size: Double?
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        header
        if creating { form } else { cards }
      }
      .padding(28)
    }
    .scrollBounceBehavior(.basedOnSize)
    .frame(width: 620)
    .background(Theme.surface)
    .presentationBackground(Theme.surface)
  }

  private var worldName: String { app.worldName(window.worldID) ?? "미술 설정" }

  private var header: some View {
    HStack(alignment: .top, spacing: 12) {
      VStack(alignment: .leading, spacing: 6) {
        Text(creating ? "새 물건" : "이 장소의 물건").font(.title2.weight(.bold))
          .foregroundStyle(Theme.text)
        Text(creating ? "「\(worldName)」에 놓이는 물건으로 만듭니다." : worldName)
          .font(.subheadline).foregroundStyle(Theme.secondaryText)
          .lineLimit(1)
      }
      Spacer(minLength: 0)
      if !creating {
        Button("닫기") { dismiss() }
          .buttonStyle(PillButtonStyle())
        Button("새 물건", systemImage: "plus") {
          name = DesignDocument.defaultName(existing: app.contents.objects.map(\.name))
          creating = true
        }
        .buttonStyle(PillButtonStyle(prominent: true))
      }
    }
  }

  @ViewBuilder private var cards: some View {
    let groups = objectGroups(app.placedObjects(in: window.worldID)) { $0.category ?? .placed }
    if groups.isEmpty {
      Text("아직 이 장소에 놓인 물건이 없습니다. 물건 편집 화면의 「⋯ › 놓이는 곳」에서 이 장소를 켜거나, 「＋ 새 물건」으로 만듭니다.")
        .font(.subheadline).foregroundStyle(Theme.secondaryText)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 24)
    } else {
      VStack(alignment: .leading, spacing: 22) {
        ForEach(groups, id: \.category) { group in
          VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
              Text(group.category.label).font(.headline).foregroundStyle(Theme.text)
              Text("\(group.items.count)").font(.subheadline).foregroundStyle(Theme.tertiaryText)
            }
            // 3면도 썸네일은 세로로 길어, 네 줄이어야 창 하나에 두 분류쯤 보인다.
            MasonryLayout(columns: 4, spacing: 14) {
              ForEach(group.items) { card in cardView(card) }
            }
          }
        }
      }
    }
  }

  private func cardView(_ card: SketchCard) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Color.clear
        .aspectRatio(card.aspect, contentMode: .fit)
        .overlay {
          if let image = app.thumbnail(card.ref) {
            Image(uiImage: image).resizable().scaledToFill()
          } else {
            Theme.raised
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
    .onTapGesture { onChoose(.open(card.ref)) }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { onChoose(.open(card.ref)) }
  }

  private var form: some View {
    VStack(alignment: .leading, spacing: 22) {
      VStack(alignment: .leading, spacing: 8) {
        Text("이름").font(.subheadline).foregroundStyle(Theme.secondaryText)
        TextField("이름", text: $name)
          .font(.title3)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .padding(.horizontal, 14)
          .frame(height: 48)
          .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised))
          .submitLabel(.done)
          .onSubmit(create)
      }
      ObjectFields(category: $category, size: $size)
      HStack {
        Spacer()
        Button("취소") { creating = false }
          .buttonStyle(PillButtonStyle())
        Button("만들기", action: create)
          .buttonStyle(PillButtonStyle(prominent: true))
          .disabled(SceneDocument.cleanedName(name) == nil)
      }
    }
    .onAppear {
      if name.isEmpty {
        name = DesignDocument.defaultName(existing: app.contents.objects.map(\.name))
      }
    }
  }

  private func create() {
    guard let cleaned = SceneDocument.cleanedName(name) else { return }
    onChoose(.create(name: cleaned, category: category, size: size ?? category.defaultSize))
  }
}

/// 물건 편집 화면 「⋯ › 놓이는 곳」 창: 그 책의 미술 설정을 골라 켜고 끈다(명세 8단계).
struct PlacesSheet: View {
  @Bindable var app: AppModel
  @Bindable var editor: EditorModel
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let worlds = app.contents.worlds
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        HStack(alignment: .top) {
          VStack(alignment: .leading, spacing: 6) {
            Text("놓이는 곳").font(.title2.weight(.bold)).foregroundStyle(Theme.text)
            Text("「\(editor.design?.name ?? "")」이 놓이는 미술 설정을 고릅니다. 미술 설정 쪽 「이 장소의 물건」에 보입니다.")
              .font(.subheadline).foregroundStyle(Theme.secondaryText)
              .fixedSize(horizontal: false, vertical: true)
          }
          Spacer(minLength: 12)
          Button("완료") { dismiss() }
            .buttonStyle(PillButtonStyle(prominent: true))
        }
        if worlds.isEmpty {
          Text("이 책에 아직 미술 설정이 없습니다.")
            .font(.subheadline).foregroundStyle(Theme.secondaryText)
            .padding(.vertical, 20)
        } else {
          VStack(spacing: 8) {
            ForEach(worlds) { world in row(world) }
          }
        }
      }
      .padding(28)
    }
    .scrollBounceBehavior(.basedOnSize)
    .frame(width: 560)
    .background(Theme.surface)
    .presentationBackground(Theme.surface)
  }

  private func row(_ world: SketchCard) -> some View {
    let id: String = if case .world(let id) = world.ref { id } else { "" }
    let placed = editor.design?.isPlaced(in: id) ?? false
    return Button {
      editor.setDesignPlaced(
        !placed, in: id, bookWorldIDs: app.currentBook?.worldIDs ?? [])
    } label: {
      HStack(spacing: 14) {
        Color.clear
          .frame(width: 96, height: 54)
          .overlay {
            if let image = app.thumbnail(world.ref) {
              Image(uiImage: image).resizable().scaledToFill()
            } else {
              Theme.raised
            }
          }
          .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        Text(world.name).font(.body).foregroundStyle(Theme.text).lineLimit(1)
        Spacer(minLength: 8)
        Image(systemName: placed ? "checkmark.circle.fill" : "circle")
          .font(.title2)
          .foregroundStyle(placed ? Color.white : Theme.tertiaryText)
      }
      .padding(10)
      .background(RoundedRectangle(cornerRadius: 12).fill(placed ? Theme.raised : Color.clear))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(world.name)
    .accessibilityAddTraits(placed ? .isSelected : [])
  }
}
