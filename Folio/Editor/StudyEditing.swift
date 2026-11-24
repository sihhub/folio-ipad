import FolioCore
import SwiftUI
import UIKit

/// 모작 문서(명세 11단계): 「트레이싱 | 모작」 상태, 트레이싱의 원본 막대, 모작의 원본 판.
/// 원본은 레이어가 아니라 되돌리기 기록에 들지 않는다. 상태·원본 켜기·불투명도는 문서에 저장한다(문서마다 기억한다).
extension EditorModel {
  /// 원본을 풀어 둘 긴 변(px). 13인치 화면의 원본 판을 채우고도 남고, 캔버스(긴 변 2400)보다 크다.
  nonisolated static let studyOriginalSide = 2732

  var studyMode: StudyMode? { study?.mode }

  /// 트레이싱의 원본 막대가 뜨는지(그리기 중일 때).
  var showsTraceBar: Bool { study?.mode == .trace && mode == .drawing }

  func setStudyMode(_ mode: StudyMode) {
    guard let current = study, current.mode != mode, !isPlacing else { return }
    settleStroke()
    study?.mode = mode
    // 캔버스 판의 폭이 바뀌므로 바뀐 판에 다시 맞춘다(명세 「처음에는 두 판 모두 그 판에 다 들어오게」).
    canvasView?.fitAfterResize()
    documentChanged()
  }

  func setOriginalVisible(_ visible: Bool) {
    guard study != nil, study?.originalVisible != visible else { return }
    study?.originalVisible = visible
    documentChanged()
  }

  func setOriginalOpacity(_ opacity: Double) {
    let value = min(max(opacity, 0), 1)
    guard study != nil, study?.originalOpacity != value else { return }
    study?.originalOpacity = value
    documentChanged()
  }
}

#if DEBUG
  extension EditorModel {
    /// 시뮬레이터에는 펜슬이 없어, 같은 엔진 경로로 캔버스 크기에 맞춘 획 몇 개(머리 둘레·몸통·팔)를 긋는다.
    func drawStudyStrokesForDemo() {
      let size = renderer.canvasSize
      func point(_ x: Double, _ y: Double, _ pressure: Double = 0.8) -> StrokeInput {
        StrokeInput(location: CGPoint(x: x * size.width, y: y * size.height), pressure: pressure)
      }
      let head = (0...90).map { i -> StrokeInput in
        let t = Double(i) / 90 * 2 * .pi
        return point(0.5 + cos(t) * 0.09, 0.2 + sin(t) * 0.11, 0.5 + 0.4 * sin(t / 2))
      }
      helperDemoStroke(brush: 1, color: .black, head)
      let body = (0...80).map { i -> StrokeInput in
        let t = Double(i) / 80
        return point(0.5 + sin(t * .pi) * 0.03, 0.32 + t * 0.4, 0.3 + 0.6 * sin(t * .pi))
      }
      helperDemoStroke(brush: 1, color: .black, body)
      for side in [-1.0, 1.0] {
        let arm = (0...60).map { i -> StrokeInput in
          let t = Double(i) / 60
          return point(0.5 + side * t * 0.22, 0.38 + t * t * 0.18, 0.9 - 0.5 * t)
        }
        helperDemoStroke(brush: 1, color: .blue, arm)
      }
      tool = .brush
    }
  }
#endif

/// 위쪽 가운데 「트레이싱 | 모작」. 둘 다 그리는 상태다. 놓기 동안은 흐리게 두고 누르지 못한다.
struct StudyModeSwitch: View {
  @Bindable var model: EditorModel
  let compact: Bool
  @Namespace private var selection

  private func icon(_ mode: StudyMode) -> String {
    switch mode {
    case .trace: "square.2.layers.3d.bottom.filled"
    case .copy: "rectangle.split.2x1"
    }
  }

  var body: some View {
    let current = model.studyMode
    HStack(spacing: 2) {
      ForEach(StudyMode.allCases, id: \.self) { mode in
        let selected = current == mode
        Button {
          model.setStudyMode(mode)
        } label: {
          HStack(spacing: 5) {
            if !compact { Image(systemName: icon(mode)) }
            Text(mode.label)
          }
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(selected ? Color.black : Theme.secondaryText)
          .padding(.horizontal, compact ? 14 : 18)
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
        .accessibilityLabel("\(mode.label) 상태")
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
    .fixedSize()
    .padding(3)
    .background(Capsule().fill(Theme.raised))
    .opacity(model.isPlacing ? 0.35 : 1)
    .disabled(model.isPlacing)
    .animation(.spring(response: 0.3, dampingFraction: 0.85), value: current)
  }
}

/// 트레이싱의 아래 작은 막대: 「원본」 켜기·끄기와 원본 불투명도.
struct StudyTraceBar: View {
  @Bindable var model: EditorModel

  var body: some View {
    if let study = model.study {
      let on = study.originalVisible
      HStack(spacing: 12) {
        Button {
          model.setOriginalVisible(!on)
        } label: {
          Label("원본", systemImage: on ? "eye.fill" : "eye.slash")
        }
        .buttonStyle(PillButtonStyle(prominent: on))
        .accessibilityLabel(on ? "원본 숨기기" : "원본 보이기")
        Slider(
          value: Binding(get: { study.originalOpacity }, set: { model.setOriginalOpacity($0) }),
          in: 0...1
        ) {
          Text("원본 불투명도")
        }
        .frame(width: 160)
        .disabled(!on)
        Text("\(Int((study.originalOpacity * 100).rounded()))%")
          .font(.footnote.monospacedDigit())
          .foregroundStyle(on ? Theme.text : Theme.tertiaryText)
          .frame(width: 40, alignment: .trailing)
      }
      .padding(.leading, 6)
      .padding(.trailing, 16)
      .frame(height: EditorLayout.barHeight)
      .floatingPanel(cornerRadius: EditorLayout.barHeight / 2)
      .fixedSize()
    }
  }
}

/// 모작의 왼쪽 원본 판. 펜슬도 손가락도 그리지 않는다 — 끌면 옮기고 두 손가락으로 키운다. 구석의 「맞추기」로 판에 맞춘다.
struct StudyOriginalPanel: View {
  @Bindable var model: EditorModel
  @State private var fitRequest = 0

  var body: some View {
    ZStack(alignment: .bottomLeading) {
      Theme.background
      if let image = model.studyOriginal {
        OriginalScrollView(image: image, fitRequest: fitRequest)
          .accessibilityLabel("원본")
      } else {
        Text("원본 그림을 찾지 못했습니다")
          .font(.subheadline).foregroundStyle(Theme.secondaryText)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      Button("맞추기", systemImage: "arrow.up.left.and.arrow.down.right") { fitRequest += 1 }
        .buttonStyle(PillButtonStyle())
        .padding(EditorLayout.edge + 4)
        .disabled(model.studyOriginal == nil)
    }
    .clipped()
  }
}

/// 원본 그림을 키우고 옮기는 판. UIScrollView의 끌기는 펜슬도 받으므로 펜슬로 끌어도 옮긴다.
private struct OriginalScrollView: UIViewRepresentable {
  let image: UIImage
  /// 바뀔 때마다 판에 맞춘다.
  let fitRequest: Int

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

final class OriginalPanelView: UIScrollView, UIScrollViewDelegate {
  private let imageView = UIImageView()
  private var fitted = false
  private var lastSize = CGSize.zero
  var fitRequest = 0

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

  /// 판 안쪽 여백. 캔버스 판의 화면 맞추기처럼 가장자리에서 조금 띄운다.
  private static let margin: CGFloat = 24

  private var fitScale: CGFloat {
    let size = imageView.image?.size ?? .zero
    let area = bounds.insetBy(dx: Self.margin, dy: Self.margin)
    guard size.width > 0, size.height > 0, area.width > 0, area.height > 0 else { return 1 }
    return min(area.width / size.width, area.height / size.height)
  }

  func fit(animated: Bool) {
    let scale = fitScale
    minimumZoomScale = scale * 0.5
    maximumZoomScale = max(scale * 8, 4)
    setZoomScale(scale, animated: animated)
    center()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard bounds.width > 0, bounds.height > 0 else { return }
    // 처음과 판 크기가 바뀔 때(돌리기·상태 바꾸기) 판에 맞춘다.
    if !fitted || bounds.size != lastSize {
      fitted = true
      lastSize = bounds.size
      fit(animated: false)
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
