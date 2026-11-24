import FolioCore
import SwiftUI
import UIKit

/// 「이 그림 고치기」로 만들 그림 문서(명세 9단계). 이름은 그림 이름이고, 겹치면 번호를 붙인다.
struct StudyRequest: Sendable {
  var bookID: String
  var referenceID: String
  var kind: ReferenceKind
  var name: String
  /// 그림 가로 ÷ 세로(방향을 바로 세운 크기).
  var aspect: Double
}

/// 참고 스케치의 큰 그림(명세 6단계 「참고 스케치」). 두 손가락으로 키우고 옮긴다. 위쪽 「이 그림 고치기」로 그 그림을 그림 레이어로
/// 넣은 그림 문서를 창 없이 바로 만든다(명세 9단계). 다른 탭의 그림을 만드는 버튼은 두지 않는다.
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
        Button("이 그림 고치기", systemImage: "pencil.and.scribble", action: start)
          .buttonStyle(PillButtonStyle(prominent: true))
          .disabled(model.display == nil)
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
  private func start() {
    onStudy(
      StudyRequest(
        bookID: model.bookID, referenceID: model.image.id, kind: model.kind,
        name: model.image.name, aspect: model.image.aspect))
  }
}

/// 끌어 옮기고 두 손가락으로 키우는 큰 그림(`ZoomableImageView`).
struct ZoomableImage: UIViewRepresentable {
  let image: UIImage

  func makeUIView(context: Context) -> ZoomableImageView {
    ZoomableImageView(image: image)
  }

  func updateUIView(_ view: ZoomableImageView, context: Context) {
    view.show(image)
  }
}

/// 그림을 키우고 옮기는 판. UIScrollView의 끌기는 펜슬도 받으므로 펜슬로 끌어도 옮긴다.
final class ZoomableImageView: UIScrollView, UIScrollViewDelegate {
  private let imageView = UIImageView()
  private var fitted = false
  private var lastSize = CGSize.zero

  init(image: UIImage) {
    super.init(frame: .zero)
    delegate = self
    showsHorizontalScrollIndicator = false
    showsVerticalScrollIndicator = false
    bouncesZoom = true
    contentInsetAdjustmentBehavior = .never
    imageView.contentMode = .scaleToFill
    addSubview(imageView)
    show(image)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  func show(_ image: UIImage) {
    guard imageView.image !== image else { return }
    imageView.image = image
    imageView.frame = CGRect(origin: .zero, size: image.size)
    contentSize = image.size
    fitted = false
    setNeedsLayout()
  }

  /// 판 안쪽 여백. 편집 화면의 화면 맞추기처럼 가장자리에서 조금 띄운다.
  private static let margin: CGFloat = 24

  private var fitScale: CGFloat {
    let size = imageView.image?.size ?? .zero
    let area = bounds.insetBy(dx: Self.margin, dy: Self.margin)
    guard size.width > 0, size.height > 0, area.width > 0, area.height > 0 else { return 1 }
    return min(area.width / size.width, area.height / size.height)
  }

  private func fit() {
    let scale = fitScale
    minimumZoomScale = scale * 0.5
    maximumZoomScale = max(scale * 8, 4)
    setZoomScale(scale, animated: false)
    center()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard bounds.width > 0, bounds.height > 0 else { return }
    // 처음과 판 크기가 바뀔 때(돌리기) 판에 맞춘다.
    if !fitted || bounds.size != lastSize {
      fitted = true
      lastSize = bounds.size
      fit()
    }
    center()
  }

  /// 판보다 작으면 가운데에 둔다.
  private func center() {
    let content = imageView.frame.size
    let x = max((bounds.width - content.width) / 2, 0)
    let y = max((bounds.height - content.height) / 2, 0)
    let inset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
    if contentInset != inset { contentInset = inset }
  }

  func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

  func scrollViewDidZoom(_ scrollView: UIScrollView) { center() }
}
