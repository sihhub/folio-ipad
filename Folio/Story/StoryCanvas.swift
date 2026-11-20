import FolioCore
import SwiftUI

/// 배치 좌표(pt) → 화면 좌표. 글자를 그림처럼 키우면 흐려지므로, 확대는 좌표와 글자 크기에 직접 곱한다.
struct StoryTransform {
  var scale: CGFloat
  var offset: CGPoint

  func point(_ p: CGPoint) -> CGPoint {
    CGPoint(x: p.x * scale + offset.x, y: p.y * scale + offset.y)
  }

  func rect(_ r: CGRect) -> CGRect {
    CGRect(origin: point(r.origin), size: CGSize(width: r.width * scale, height: r.height * scale))
  }

  func size(_ value: CGFloat) -> CGFloat { value * scale }
}

/// 두 손가락으로 확대·이동하는 판(명세 7단계 「보기」). 처음과 스토리가 바뀔 때 전체가 보이게 맞춘다.
struct StoryCanvas<Content: View>: View {
  /// 배치 좌표의 테두리.
  var bounds: CGRect
  /// 가운데로 옮길 배치 좌표와, 옮기라는 신호.
  var focus: (point: CGPoint, stamp: Int)?
  /// 가운데로 옮긴 뒤 — 같은 신호로 다시 옮기지 않게 모델이 지운다.
  var onFocused: () -> Void = {}
  /// 맞추기의 가장 작은 배율. 이보다 작아야 다 들어가면 글자를 읽을 수 있는 크기로 열고 앞(왼쪽)부터 보인다.
  var minFitScale: CGFloat = 0.5
  @ViewBuilder var content: (StoryTransform) -> Content

  @State private var scale: CGFloat = 1
  @State private var offset: CGPoint = .zero
  @State private var dragStart: CGPoint?
  @State private var pinchStart: (scale: CGFloat, offset: CGPoint)?
  @State private var fittedBounds: CGRect?
  @State private var viewSize: CGSize = .zero

  static var minScale: CGFloat { 0.2 }
  static var maxScale: CGFloat { 2.5 }

  var body: some View {
    GeometryReader { geo in
      content(StoryTransform(scale: scale, offset: offset))
        .frame(width: geo.size.width, height: geo.size.height)
        .contentShape(Rectangle())
        .clipped()
        .gesture(pan)
        .simultaneousGesture(pinch)
        .onAppear {
          viewSize = geo.size
          fit(animated: false)
          // 상세에서 돌아오며 새로 그려졌으면 맞춘 뒤 바로 그 포인트로 간다.
          if let focus {
            center(on: focus.point, animated: false)
            onFocused()
          }
        }
        .onChange(of: geo.size) { _, size in
          viewSize = size
          fit(animated: false)
        }
        .onChange(of: bounds) { _, _ in
          // 스토리가 바뀌어도 보던 자리를 지키되, 처음 맞춘 뒤로 아직 손대지 않았으면 다시 맞춘다.
          if fittedBounds != nil { fit(animated: true) }
        }
        .onChange(of: focus?.stamp) { _, _ in
          guard let focus else { return }
          center(on: focus.point)
          onFocused()
        }
        .overlay(alignment: .bottomLeading) {
          Button("전체 보기", systemImage: "arrow.up.left.and.arrow.down.right") {
            fittedBounds = nil
            fit(animated: true)
          }
          .labelStyle(.iconOnly)
          .buttonStyle(IconButtonStyle(size: 44))
          .floatingPanel(cornerRadius: 22)
          .padding(16)
          .accessibilityLabel("전체 보기")
        }
    }
  }

  private var pan: some Gesture {
    DragGesture(minimumDistance: 3)
      .onChanged { value in
        guard pinchStart == nil else { return }
        if dragStart == nil { dragStart = offset }
        offset = CGPoint(
          x: dragStart!.x + value.translation.width, y: dragStart!.y + value.translation.height)
        fittedBounds = nil
      }
      .onEnded { _ in dragStart = nil }
  }

  private var pinch: some Gesture {
    MagnifyGesture()
      .onChanged { value in
        if pinchStart == nil { pinchStart = (scale, offset) }
        let start = pinchStart!
        let next = min(max(start.scale * value.magnification, Self.minScale), Self.maxScale)
        // 손가락 사이 점이 그 자리에 머물게.
        let anchor = value.startLocation
        let ratio = next / start.scale
        scale = next
        offset = CGPoint(
          x: anchor.x - (anchor.x - start.offset.x) * ratio,
          y: anchor.y - (anchor.y - start.offset.y) * ratio)
        fittedBounds = nil
      }
      .onEnded { _ in
        pinchStart = nil
        dragStart = nil
      }
  }

  private var visibleWidth: CGFloat { max(viewSize.width, 100) }

  private func fit(animated: Bool) {
    guard viewSize.width > 0, bounds.width > 0 || bounds.height > 0 else { return }
    if let fittedBounds, fittedBounds == bounds { return }
    let margin: CGFloat = 48
    let fitScale = min(
      (visibleWidth - margin * 2) / max(bounds.width, 1),
      (viewSize.height - margin * 2) / max(bounds.height, 1))
    // 작은 이야기를 억지로 키우지는 않는다.
    let next = min(max(fitScale, minFitScale), 1)
    let overflows = bounds.width * next > visibleWidth - margin * 2
    let target = CGPoint(
      x: overflows ? margin - bounds.minX * next : visibleWidth / 2 - bounds.midX * next,
      y: viewSize.height / 2 - bounds.midY * next)
    withAnimation(animated ? .easeInOut(duration: 0.3) : nil) {
      scale = next
      offset = target
    }
    fittedBounds = bounds
  }

  private func center(on point: CGPoint, animated: Bool = true) {
    // 글자를 읽을 수 있을 만큼은 키운다.
    let next = max(scale, 0.8)
    withAnimation(animated ? .easeInOut(duration: 0.35) : nil) {
      scale = next
      offset = CGPoint(
        x: visibleWidth / 2 - point.x * next, y: viewSize.height / 2 - point.y * next)
    }
    fittedBounds = nil
  }
}

/// 장마다의 색. 갤러리 색감을 해치지 않게 표지 같은 낮은 채도의 빈티지 색만 쓴다(명세 7단계 「보기」).
enum StoryPalette {
  private static let colors: [Color] = [
    Color(red: 0.80, green: 0.50, blue: 0.36),  // 녹슨 주황
    Color(red: 0.60, green: 0.64, blue: 0.40),  // 올리브
    Color(red: 0.47, green: 0.60, blue: 0.78),  // 바랜 남색
    Color(red: 0.82, green: 0.74, blue: 0.54),  // 크림
    Color(red: 0.66, green: 0.52, blue: 0.70),  // 자두
    Color(red: 0.42, green: 0.66, blue: 0.62),  // 청록
    Color(red: 0.78, green: 0.56, blue: 0.60),  // 장미
  ]

  /// 「장 없음」은 회색이고, 이름 있는 장은 첫 장부터 차례로 색을 받는다.
  static func color(_ chapter: StoryChapter, in outline: StoryOutline) -> Color {
    guard !chapter.isUntitled else { return Color(white: 0.6) }
    let offset = outline.chapters.first?.isUntitled == true ? 1 : 0
    return colors[(chapter.id - offset) % colors.count]
  }
}
