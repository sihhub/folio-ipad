import FolioCore
import SwiftUI

/// 그림 레이어와 세 가지 보기(명세 9단계): 고친 그림 · 내 펜슬만 · 원본+내 펜슬. 보기는 화면에만 쓰이고(내보내기는 ②로),
/// 세 보기 모두에서 그리고 지운다. 문서마다 마지막 보기를 문서에 저장한다(앱 내부 형식).
extension EditorModel {
  /// 지금 보기 — 전환이 없는 문서는 늘 ①.
  var pictureView: PictureView {
    PictureView.resolved(
      page.pictureView, layers: page.layers, outsideOriginal: study?.hasOriginal == true)
  }

  /// 위쪽 가운데에 세 가지 보기가 있는지: 그림 레이어가 있는 문서와 트레이싱·모작 시절의 그림 문서(명세 「화면 구성」).
  var showsPictureViews: Bool {
    PictureView.isAvailable(layers: page.layers, outsideOriginal: study?.hasOriginal == true)
  }

  /// 보기를 바꾼다. 되돌리기 기록에는 넣지 않는다(그림을 바꾸지 않는 문서 설정이다).
  func setPictureView(_ view: PictureView) {
    guard showsPictureViews, pictureView != view else { return }
    page.pictureView = view
    documentChanged()
  }
}

/// 위쪽 가운데: 「고친 그림 | 내 펜슬만 | 원본+내 펜슬」. 놓기 동안은 흐리게 두고 누르지 못한다(명세 「놓기 상태」).
struct PictureViewPicker: View {
  @Bindable var model: EditorModel
  let compact: Bool
  @Namespace private var selection

  var body: some View {
    let current = model.pictureView
    HStack(spacing: 2) {
      ForEach(PictureView.allCases, id: \.self) { view in
        let selected = current == view
        Button {
          model.setPictureView(view)
        } label: {
          HStack(spacing: 5) {
            if !compact { Image(systemName: view.icon) }
            Text(view.label)
          }
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(selected ? Color.black : Theme.secondaryText)
          .padding(.horizontal, compact ? 11 : 16)
          .frame(height: 32)
          .background {
            if selected {
              Capsule().fill(Color.white)
                .matchedGeometryEffect(id: "selected", in: selection)
            }
          }
          .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(view.label) 보기")
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
    .lineLimit(1)
    .fixedSize()
    .padding(3)
    .background(Capsule().fill(Theme.raised))
    .opacity(model.isPlacing ? 0.35 : 1)
    .disabled(model.isPlacing)
    .animation(.spring(response: 0.3, dampingFraction: 0.85), value: current)
  }
}

extension PictureView {
  var icon: String {
    switch self {
    case .edited: "photo"
    case .pencil: "pencil.tip"
    case .originalAndPencil: "square.2.layers.3d"
    }
  }
}
