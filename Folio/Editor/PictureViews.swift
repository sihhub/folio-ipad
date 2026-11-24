import FolioCore
import SwiftUI

/// 그림 레이어와 세 가지 보기(명세 9단계): 고친 그림 · 내 펜슬만 · 원본+내 펜슬. 보기는 화면에만 쓰이고(추출은 ②로),
/// 세 보기 모두에서 그리고 지운다. 문서마다 마지막 보기를 문서에 저장한다(앱 내부 형식).
extension EditorModel {
  /// 지금 보기 — 그림 레이어가 없는 문서는 늘 ①.
  var pictureView: PictureView { PictureView.resolved(page.pictureView, layers: page.layers) }

  /// 보기를 바꾼다. 되돌리기 기록에는 넣지 않는다(그림을 바꾸지 않는 문서 설정이다).
  func setPictureView(_ view: PictureView) {
    guard page.layers.contains(where: \.isPicture), pictureView != view else { return }
    page.pictureView = view
    documentChanged()
  }

  /// 위쪽 가운데에 상태 전환이 있는 문서인지. 물건 설정과 따라 그리기 문서(「이 그림으로 그리기」로 만든 미술·장면)는 그리기만 한다.
  var hasModeSwitch: Bool {
    if let scene { return !scene.isTracing }
    if let world { return !world.isTracing }
    // 모작 문서는 「트레이싱 | 모작」(명세 11단계).
    if isStudy { return true }
    return isSheet
  }

  /// 세 가지 보기 전환이 놓이는 자리. 그림 레이어가 없으면 nil.
  var pictureViewSwitch: PictureViewSwitch? {
    PictureViewSwitch.placement(hasModeSwitch: hasModeSwitch, layers: page.layers)
  }

  /// 그리기 상태에서 카메라가 고정된 문서인지(구도가 있는 장면, 3D로 구도를 잡은 미술 설정) — 펜슬 줄에 적는다.
  var drawsOverFixedCamera: Bool {
    if let scene { return !scene.isTracing }
    return world?.blockWorld != nil
  }
}

/// 상태 전환이 없는 문서의 위쪽 가운데: 「고친 그림 | 내 펜슬만 | 원본+내 펜슬」.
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
    .animation(.spring(response: 0.3, dampingFraction: 0.85), value: current)
  }
}

/// 상태 전환이 있는 문서: 상태 전환 오른쪽의 작은 「보기 ▾」. ①이 아닐 때는 흰 캡슐로 바뀌어 다른 보기임을 알린다.
struct PictureViewMenu: View {
  @Bindable var model: EditorModel

  var body: some View {
    let current = model.pictureView
    let other = current != .edited
    Menu {
      ForEach(PictureView.allCases, id: \.self) { view in
        Button {
          model.setPictureView(view)
        } label: {
          checkLabel(view.label, view == current)
        }
      }
    } label: {
      HStack(spacing: 5) {
        Text("보기")
        Image(systemName: "chevron.down").font(.caption2.weight(.bold))
      }
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(other ? Color.black : Theme.secondaryText)
      .padding(.horizontal, 14)
      .frame(height: 38)
      .background(Capsule().fill(other ? Color.white : Theme.raised))
      .contentShape(Capsule())
    }
    .fixedSize()
    .accessibilityLabel("보기, \(current.label)")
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
