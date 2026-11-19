import FolioCore
import SwiftUI

/// 레이어 팝오버 맨 아래, 가이드 줄처럼 두는 「참고 구도」·「참고 그림」 줄(명세 6단계 「이 구도로 시작하기」).
/// 참고 그림 밑깔림은 맨 아래에 잠겨 있어 그 위에 그리지 않는다 — 보이기·불투명도만 바꾼다.
struct ReferenceLayerRows: View {
  @Bindable var model: EditorModel

  var body: some View {
    // 원근 격자(명세 5단계)는 가이드 그림에 함께 그려져 가이드 줄을 숨기면 같이 숨는다.
    if model.canEditPerspective, let grid = model.perspectiveGrid {
      HStack(spacing: 10) {
        eyeButton(grid.isVisible, name: "원근 격자") {
          model.changePerspective { $0.isVisible.toggle() }
        }
        VStack(alignment: .leading, spacing: 1) {
          Text("원근 격자").fontWeight(.semibold).foregroundStyle(Theme.text)
          Text("\(grid.kind.label) 투시 · 원근선 \(grid.density)").font(.caption2)
            .foregroundStyle(.secondary)
        }
        Spacer()
        Button("고치기") { model.setEditingPerspective(true) }
          .buttonStyle(PillButtonStyle())
          .fixedSize()
      }
      .disabled(!model.page.guideVisible)
    }
    if let guide = model.referenceGuide {
      HStack(spacing: 10) {
        eyeButton(guide.isVisible, name: "참고 구도") {
          model.setReferenceGuideVisible(!guide.isVisible)
        }
        VStack(alignment: .leading, spacing: 1) {
          Text("참고 구도").fontWeight(.semibold).foregroundStyle(Theme.text)
          Text(guide.name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer()
        Text("추출 안 함").font(.caption).foregroundStyle(.secondary)
      }
      .disabled(!model.page.guideVisible)
    }
    if let underlay = model.underlay {
      HStack(spacing: 10) {
        eyeButton(underlay.isVisible, name: "참고 그림") {
          model.setUnderlayVisible(!underlay.isVisible)
        }
        Text("참고 그림").fontWeight(.semibold).foregroundStyle(Theme.text)
        Image(systemName: "lock.fill")
          .font(.caption)
          .foregroundStyle(.secondary)
          .accessibilityLabel("잠김")
        Spacer()
        Text("맨 아래 · 추출 안 함").font(.caption).foregroundStyle(.secondary)
      }
      VStack(alignment: .leading, spacing: 2) {
        HStack {
          Text("참고 그림 불투명도").font(.caption).foregroundStyle(.secondary)
          Spacer()
          Text("\(Int((underlay.opacity * 100).rounded()))%").font(.caption.monospacedDigit())
            .foregroundStyle(Theme.text)
        }
        Slider(
          value: Binding(get: { underlay.opacity }, set: { model.setUnderlayOpacity($0) }),
          in: 0...1
        ) { Text("참고 그림 불투명도") }
      }
      .disabled(!underlay.isVisible)
    }
  }

  private func eyeButton(_ visible: Bool, name: String, toggle: @escaping () -> Void) -> some View {
    Button(action: toggle) {
      Label(
        visible ? "「\(name)」 숨기기" : "「\(name)」 보이기", systemImage: visible ? "eye.fill" : "eye.slash"
      )
    }
    .buttonStyle(IconButtonStyle(selected: visible, size: 34))
  }
}
