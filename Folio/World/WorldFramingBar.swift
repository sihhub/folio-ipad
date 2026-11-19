import FolioCore
import SwiftUI

/// 세계관 스케치의 구도 상태에서만 아래에 떠 있는 막대(명세 5단계·「화면 구성」):
/// 걷기 | 돌기 · 렌즈 ▾ · 구도 ▾(추천 구도·저장한 구도) · 구도 저장 · 「이 구도로 그리기」.
/// 카메라는 화면 위 조이스틱·손동작으로 움직이므로 여기에는 움직이는 방법과 출발점(구도)만 둔다.
struct WorldFramingBar: View {
  @Bindable var model: EditorModel
  @State private var naming: Naming?
  @State private var name = ""

  /// 「구도 저장」과 저장한 구도 이름 바꾸기가 같은 이름 칸을 쓴다.
  private enum Naming: Equatable {
    case save
    case rename(String)
  }

  var body: some View {
    if let framing = model.worldFraming {
      // 넓으면 제목까지, 좁으면(11인치 세로) 아이콘과 값만, 그래도 좁으면 아이콘만.
      ViewThatFits(in: .horizontal) {
        bar(framing, .full)
        bar(framing, .compact)
        bar(framing, .iconOnly)
      }
      .padding(.horizontal, EditorLayout.edge)
      .alert(
        naming == .save ? "구도 저장" : "구도 이름 바꾸기",
        isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })
      ) {
        TextField("이름", text: $name)
        Button(naming == .save ? "저장" : "바꾸기") { finishNaming(framing) }
        Button("취소", role: .cancel) {}
      } message: {
        if naming == .save {
          Text("지금 카메라의 자리·방향·렌즈를 이름을 붙여 남깁니다. 「구도」 메뉴에서 다시 부릅니다.")
        }
      }
    }
  }

  private enum Density { case full, compact, iconOnly }

  private func bar(_ framing: WorldFramingModel, _ density: Density) -> some View {
    HStack(spacing: density == .full ? 10 : 6) {
      NavigationSwitch(framing: framing, compact: density != .full)
      lensMenu(framing, density)
      shotMenu(framing, density)
      Button {
        name = framing.state.defaultShotName
        naming = .save
      } label: {
        Label("구도 저장", systemImage: "bookmark")
          .labelStyle(IconOrTitle(iconOnly: density != .full))
      }
      .buttonStyle(PillButtonStyle())
      .fixedSize()
      .accessibilityLabel("구도 저장")
      Button {
        model.startDrawingWorld()
      } label: {
        Label("이 구도로 그리기", systemImage: "pencil.tip")
          .labelStyle(IconOrTitle(iconOnly: density == .iconOnly))
      }
      .buttonStyle(PillButtonStyle(prominent: true))
      .fixedSize()
      .accessibilityLabel("이 구도로 그리기")
    }
    .padding(.horizontal, 10)
    .frame(height: EditorLayout.barHeight)
    .floatingPanel(cornerRadius: EditorLayout.barHeight / 2)
    .fixedSize()
  }

  private func chip(_ title: String, _ value: String?, _ icon: String, _ density: Density)
    -> some View
  {
    ChipLabel(
      title: title, value: density == .iconOnly ? nil : value, systemImage: icon,
      compact: density != .full)
  }

  private func lensMenu(_ framing: WorldFramingModel, _ density: Density) -> some View {
    let lens = framing.lens
    return Menu {
      ForEach(Lens.allCases, id: \.self) { option in
        Button {
          framing.setLens(option)
        } label: {
          checkLabel(option.label, option == lens)
        }
      }
    } label: {
      chip("렌즈", lens.label, "camera.aperture", density)
    }
  }

  /// 추천 구도는 누르면 카메라가 그 자리로 부드럽게 옮겨 간다. 저장한 구도는 옮겨 가기·이름 바꾸기·지우기.
  private func shotMenu(_ framing: WorldFramingModel, _ density: Density) -> some View {
    let saved = framing.state.savedShots
    return Menu {
      Section("추천 구도 · \(framing.world.name)") {
        ForEach(framing.world.shots) { shot in
          Button(shot.name) { framing.go(to: shot) }
        }
      }
      if !saved.isEmpty {
        Section("저장한 구도") {
          ForEach(saved) { shot in
            Menu(shot.name) {
              Button("이 구도로 가기", systemImage: "arrow.forward.circle") { framing.go(to: shot) }
              Button("이름 바꾸기…", systemImage: "pencil") {
                name = shot.name
                naming = .rename(shot.id)
              }
              Button("지우기", systemImage: "trash", role: .destructive) {
                framing.removeShot(shot.id)
              }
            }
          }
        }
      }
    } label: {
      chip("구도", framing.world.name, "camera.viewfinder", density)
    }
  }

  private func finishNaming(_ framing: WorldFramingModel) {
    switch naming {
    case .save: framing.saveShot(named: name)
    case .rename(let id): framing.renameShot(id, to: name)
    case nil: break
    }
    naming = nil
  }
}

/// 걷기 | 돌기. 상태 전환과 같은 모양의 작은 두 칸.
private struct NavigationSwitch: View {
  let framing: WorldFramingModel
  let compact: Bool

  var body: some View {
    HStack(spacing: 2) {
      ForEach(WorldNavigation.allCases, id: \.self) { option in
        let selected = framing.navigation == option
        Button {
          framing.setNavigation(option)
        } label: {
          HStack(spacing: 4) {
            Image(systemName: option.icon)
            if !compact { Text(option.label) }
          }
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(selected ? Color.black : Theme.secondaryText)
          .padding(.horizontal, compact ? 10 : 14)
          .frame(height: 30)
          .background(Capsule().fill(selected ? Color.white : Color.clear))
          .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
    .fixedSize()
    .padding(3)
    .background(Capsule().fill(Theme.raised))
  }
}

/// 좁을 때는 아이콘만, 넓을 때는 아이콘과 글자.
private struct IconOrTitle: LabelStyle {
  let iconOnly: Bool

  func makeBody(configuration: Configuration) -> some View {
    if iconOnly {
      configuration.icon
    } else {
      HStack(spacing: 6) {
        configuration.icon
        configuration.title
      }
    }
  }
}
