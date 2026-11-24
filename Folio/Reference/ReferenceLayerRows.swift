import FolioCore
import SwiftUI

/// 레이어 팝오버 맨 아래, 예전 장면·미술 문서의 밑깔림(잠긴 참고 그림) 줄(명세 9단계 「놓기」 끝).
/// 맨 아래에 잠겨 있어 그 위에 그리지 않는다 — 보이기·불투명도만 바꾼다.
struct ReferenceLayerRows: View {
  @Bindable var model: EditorModel

  var body: some View {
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
        Text("맨 아래 · 내보내지 않음").font(.caption).foregroundStyle(.secondary)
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
