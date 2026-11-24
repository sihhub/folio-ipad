import FolioCore
import SwiftUI

/// 참고 그림 하나로 만들 원본이 있는 그림(명세 11단계). 이름은 그림 이름이고, 겹치면 번호를 붙인다.
struct StudyRequest: Sendable {
  var bookID: String
  var referenceID: String
  var kind: ReferenceKind
  var name: String
  /// 원본 가로 ÷ 세로(방향을 바로 세운 크기).
  var aspect: Double
  var mode: StudyMode
}

/// 참고 스케치의 큰 그림(명세 6단계 「참고 스케치」). 두 손가락으로 키우고 옮긴다. 위쪽 「트레이싱」 · 「모작하기」로 그 그림을
/// 원본으로 둔 그림 문서를 창 없이 바로 만든다(명세 11단계). 다른 탭의 그림을 만드는 버튼은 두지 않는다.
struct ReferenceViewer: View {
  @Bindable var model: ReferenceViewerModel
  let onClose: () -> Void
  let onStudy: (StudyRequest) -> Void

  var body: some View {
    VStack(spacing: 0) {
      // 아래 무대의 무엇이 위로 넘쳐도 막대가 늘 앞에 있게.
      topBar.zIndex(1)
      stage
    }
    .background(Theme.background)
    .task { await model.load() }
  }

  /// 장면 참고의 이름은 무슨 장면인지 적은 주제라 길다(명세 6단계) — 위쪽 줄에서 잘리지 않게 그 아래 한 줄을 따로 쓴다.
  private var showsNameRow: Bool { model.kind == .story }

  private var topBar: some View {
    VStack(alignment: .leading, spacing: 2) {
      CenteredBarLayout(spacing: 12) {
        HStack(spacing: 12) {
          Button(action: onClose) {
            HStack(spacing: 4) {
              Image(systemName: "chevron.left").font(.body.weight(.semibold))
              Text("참고 스케치")
            }
            .foregroundStyle(Theme.secondaryText)
            .frame(height: 36)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          if !showsNameRow {
            Text(model.image.name).font(.headline).foregroundStyle(Theme.text).lineLimit(1)
          }
        }
        Text("\(model.kind.label) 참고").font(.subheadline.weight(.semibold))
          .foregroundStyle(Theme.secondaryText)
        HStack(spacing: 8) {
          Button("트레이싱", systemImage: "square.2.layers.3d.bottom.filled") { start(.trace) }
            .buttonStyle(PillButtonStyle())
            .disabled(model.display == nil)
          Button("모작하기", systemImage: "rectangle.split.2x1") { start(.copy) }
            .buttonStyle(PillButtonStyle(prominent: true))
            .disabled(model.display == nil)
        }
        .fixedSize()
      }
      if showsNameRow {
        Text(model.image.name).font(.headline).foregroundStyle(Theme.text)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.bottom, 2)
      }
    }
    .padding(.horizontal, 24)
    .padding(.vertical, 12)
    .background {
      Theme.background
        .overlay(alignment: .bottom) { Theme.hairline.frame(height: 1) }
        .ignoresSafeArea(edges: .top)
    }
  }

  @ViewBuilder private var stage: some View {
    if let display = model.display {
      ZoomableImage(image: display)
        .accessibilityLabel(model.image.name)
    } else {
      ZStack {
        Theme.background
        if let failure = model.failure {
          Text(failure).font(.subheadline).foregroundStyle(Theme.secondaryText)
        } else {
          ProgressView()
        }
      }
    }
  }

  /// 그림 문서는 보기 화면이 닫힌 뒤에 만든다(`ReferenceSketchesView`) — 덮개가 열린 채로 화면이 편집으로 바뀌지 않게.
  private func start(_ mode: StudyMode) {
    onStudy(
      StudyRequest(
        bookID: model.bookID, referenceID: model.image.id, kind: model.kind,
        name: model.image.name, aspect: model.image.aspect, mode: mode))
  }
}

/// 원본 판과 참고 그림 큰 보기가 함께 쓰는, 끌어 옮기고 두 손가락으로 키우는 그림(`OriginalPanelView`).
/// `fitRequest`가 바뀔 때마다 판에 다시 맞춘다.
struct ZoomableImage: UIViewRepresentable {
  let image: UIImage
  var fitRequest = 0

  func makeUIView(context: Context) -> OriginalPanelView {
    OriginalPanelView(image: image)
  }

  func updateUIView(_ view: OriginalPanelView, context: Context) {
    view.show(image)
    if view.fitRequest != fitRequest {
      view.fitRequest = fitRequest
      view.fit(animated: true)
    }
  }
}
