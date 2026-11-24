import FolioCore
import SwiftUI

/// 위쪽 줄 왼쪽(명세 「화면 구성」): 「‹ 책 이름」(책으로 돌아가기)과 지금 스케치 이름.
/// 다른 스케치로 건너가는 메뉴는 두지 않는다 — 설정 탭(캐릭터·미술·물건)과 장면은 서로 떨어져 있다(명세 「서재와 책」).
struct SketchTitle: View {
  @Bindable var model: EditorModel
  let backTitle: String
  let onBack: () async -> Void
  @State private var leaving = false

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
      HStack(spacing: 6) {
        Text(model.pageName).fontWeight(.semibold).foregroundStyle(Theme.text)
        if model.isSheet {
          Text("설정화").font(.caption).foregroundStyle(Theme.tertiaryText)
        } else if model.isStudy {
          Text("모작").font(.caption).foregroundStyle(Theme.tertiaryText)
        } else if let design = model.design {
          // 분류·크기는 「⋯」에만 있어, 지금 값을 이름 옆에 적어 둔다.
          Text("\(design.category.label) · \(DesignSize.label(design.size))")
            .font(.caption).foregroundStyle(Theme.tertiaryText)
        }
      }
      .lineLimit(1)
      .frame(height: 36)
      .layoutPriority(2)
    }
    .font(.subheadline)
  }
}
