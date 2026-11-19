import FolioCore
import SwiftUI

/// 위쪽 줄 왼쪽(명세 「화면 구성」): 「‹ 책 이름」(책으로 돌아가기)과 지금 스케치 이름.
/// 캐릭터 바꾸기·장면 목록은 책 안 갤러리가 맡고, 캐릭터 설정화에서만 그 캐릭터의 장면으로 바로 가는 메뉴를 둔다.
struct SketchTitle: View {
  @Bindable var model: EditorModel
  let backTitle: String
  let onBack: () async -> Void
  @State private var leaving = false
  @State private var showingScenes = demoPopover("scenes")

  var body: some View {
    HStack(spacing: 6) {
      Button {
        guard !leaving else { return }
        leaving = true
        Task {
          await onBack()
          leaving = false
        }
      } label: {
        HStack(spacing: 4) {
          Image(systemName: "chevron.left").font(.body.weight(.semibold))
          Text(backTitle).lineLimit(1)
        }
        .foregroundStyle(Theme.secondaryText)
        .frame(height: 36)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .layoutPriority(1)
      .disabled(leaving || model.isSwitching)
      .accessibilityLabel("\(backTitle)(으)로 돌아가기")
      .accessibilityHint("저장하고 책으로 돌아갑니다")
      Text("/").foregroundStyle(Theme.tertiaryText)
      if model.isSheet {
        sheetName
      } else {
        HStack(spacing: 6) {
          Text(model.pageName).fontWeight(.semibold).foregroundStyle(Theme.text)
          if let scene = model.scene {
            Text(scene.characterID).font(.caption).foregroundStyle(Theme.tertiaryText)
          }
        }
        .lineLimit(1)
        .layoutPriority(2)
      }
    }
    .font(.subheadline)
  }

  /// 설정화: 캐릭터 이름을 누르면 그 캐릭터의 장면 목록이 뜬다.
  private var sheetName: some View {
    Button {
      showingScenes = true
    } label: {
      HStack(spacing: 5) {
        Text(model.character.id).fontWeight(.semibold).foregroundStyle(Theme.text)
        Text("설정화").font(.caption).foregroundStyle(Theme.tertiaryText)
        Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
          .foregroundStyle(Theme.secondaryText)
      }
      .lineLimit(1)
      .frame(height: 36)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .layoutPriority(2)
    .disabled(model.isSwitching)
    .accessibilityLabel("\(model.character.id) 설정화, 장면으로 가기")
    .popover(isPresented: $showingScenes) {
      SceneJumpList(model: model) { showingScenes = false }
    }
  }
}

/// 설정화에서 그 캐릭터의 장면으로 바로 가는 목록.
private struct SceneJumpList: View {
  @Bindable var model: EditorModel
  let dismiss: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("\(model.character.id)의 장면").font(.headline).foregroundStyle(Theme.text)
      if model.scenes.isEmpty {
        Text("아직 장면이 없습니다. 책의 「스토리 스케치」에서 이 캐릭터로 만듭니다.")
          .font(.callout)
          .foregroundStyle(Theme.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
      } else {
        ScrollView {
          VStack(spacing: 4) {
            ForEach(model.scenes) { scene in
              Button {
                dismiss()
                Task { await model.openScene(scene.id) }
              } label: {
                HStack {
                  Text(scene.name).foregroundStyle(Theme.text).lineLimit(1)
                  Spacer()
                  Text(scene.settings.aspect.label).font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.tertiaryText)
                  Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.tertiaryText)
                }
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.raised))
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
            }
          }
        }
        .frame(maxHeight: 360)
      }
    }
    .padding(16)
    .frame(width: 320)
  }
}
