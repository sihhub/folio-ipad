import FolioCore
import SwiftUI

/// 그리기 상태에서 왼쪽 가장자리에 붙는 막대: 브러시·지우개, 크기·불투명도 세로 슬라이더, 지금 브러시 이름.
struct DrawingRail: View {
  @Bindable var model: EditorModel

  var body: some View {
    VStack(spacing: 10) {
      toolButton(.brush, systemImage: "paintbrush.pointed.fill")
      toolButton(.eraser, systemImage: "eraser.fill")
      Capsule().fill(Theme.accent.opacity(0.15)).frame(width: 28, height: 2)
      // 작은 크기를 자주 쓰므로 아래쪽을 촘촘하게(제곱) 둔다 — 1~500 px를 고르게 펴면 몇 px짜리를 고르기 어렵다.
      VerticalSlider(
        title: "크기", value: brushValue(\.size), range: Brush.sizeRange, exponent: 2
      ) { "\(Int($0.rounded()))px" }
      VerticalSlider(title: "불투명도", value: brushValue(\.opacity), range: 0.01...1) {
        "\(Int(($0 * 100).rounded()))%"
      }
      Text(model.currentBrush.name)
        .font(.caption2.weight(.semibold))
        .foregroundStyle(Theme.accent)
        .multilineTextAlignment(.center)
        .lineLimit(2)
        .minimumScaleFactor(0.8)
        .frame(width: EditorLayout.railWidth - 8)
        .accessibilityLabel("지금 브러시 \(model.currentBrush.name)")
    }
    .padding(.vertical, 12)
    .frame(width: EditorLayout.railWidth)
    .glassPanel(cornerRadius: 28)
  }

  private func toolButton(_ tool: Tool, systemImage: String) -> some View {
    Button {
      model.tool = tool
    } label: {
      Label(tool.label, systemImage: systemImage)
    }
    .buttonStyle(BubbleButtonStyle(selected: model.tool == tool, size: 44))
    .accessibilityAddTraits(model.tool == tool ? .isSelected : [])
  }

  private func brushValue(_ key: WritableKeyPath<Brush, Double>) -> Binding<Double> {
    Binding(
      get: { model.currentBrush[keyPath: key] },
      set: {
        var brush = model.currentBrush
        brush[keyPath: key] = $0
        model.currentBrush = brush
      })
  }
}

/// 세로 슬라이더. 위가 큰 값. `exponent`가 1보다 크면 아래쪽(작은 값)을 더 촘촘하게 고른다.
struct VerticalSlider: View {
  let title: String
  @Binding var value: Double
  let range: ClosedRange<Double>
  var exponent: Double = 1
  let format: (Double) -> String

  private static let width: CGFloat = 30

  private var fraction: Double {
    let span = range.upperBound - range.lowerBound
    guard span > 0 else { return 0 }
    let t = min(max((value - range.lowerBound) / span, 0), 1)
    return pow(t, 1 / exponent)
  }

  private func set(fraction t: Double) {
    let t = min(max(t, 0), 1)
    value = range.lowerBound + (range.upperBound - range.lowerBound) * pow(t, exponent)
  }

  var body: some View {
    VStack(spacing: 6) {
      Text(format(value))
        .font(.caption2.monospacedDigit().weight(.bold))
        .foregroundStyle(Theme.ink)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(width: EditorLayout.railWidth - 6)
      GeometryReader { geo in
        let w = geo.size.width
        let travel = max(geo.size.height - w, 1)
        let t = fraction
        ZStack(alignment: .bottom) {
          Capsule().fill(Theme.accent.opacity(0.12))
          Capsule()
            .fill(
              LinearGradient(
                colors: [Theme.accent.opacity(0.85), Theme.pink], startPoint: .bottom,
                endPoint: .top)
            )
            .frame(height: w + travel * t)
          Circle()
            .fill(.white)
            .overlay(Circle().strokeBorder(Theme.accent.opacity(0.6), lineWidth: 1.5))
            .shadow(color: Theme.accent.opacity(0.35), radius: 3, y: 1)
            .padding(3)
            .frame(width: w, height: w)
            .offset(y: -travel * t)
        }
        .contentShape(Rectangle())
        .gesture(
          DragGesture(minimumDistance: 0).onChanged { g in
            set(fraction: 1 - (g.location.y - w / 2) / travel)
          })
      }
      .frame(width: Self.width)
      .frame(minHeight: 90, maxHeight: 170)
      Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(1).fixedSize()
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(title)
    .accessibilityValue(format(value))
    .accessibilityAdjustableAction { direction in
      switch direction {
      case .increment: set(fraction: fraction + 0.05)
      case .decrement: set(fraction: fraction - 0.05)
      @unknown default: break
      }
    }
  }
}
