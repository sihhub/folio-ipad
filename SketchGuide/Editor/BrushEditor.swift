import SketchCore
import SwiftUI

/// 명세 「1단계 — 그리기」의 브러시 값을 고친다.
struct BrushEditor: View {
  @Bindable var model: EditorModel
  @Environment(\.dismiss) private var dismiss
  @State private var importing = false

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField(
            "이름",
            text: Binding(
              get: { model.currentBrush.name },
              set: { edit(\.name, $0) }))
        }
        Section("크기") {
          row("크기", \.size, Brush.sizeRange) { "\(Int($0.rounded())) px" }
          row("최소 크기 (필압 0)", \.minSize, 0...1, percent)
        }
        Section("농도") {
          row("불투명도 (한 획)", \.opacity, 0.01...1, percent)
          row("흐름 (점 하나)", \.flow, 0.01...1, percent)
          row("필압 → 흐름", \.pressureFlow, 0...1, percent)
        }
        Section("모양") {
          row("간격", \.spacing, Brush.spacingRange, percent)
          row("경도 (둥근 끝)", \.hardness, 0...1, percent)
          LabeledContent("끝 모양", value: tipName)
          Button("끝 모양 이미지 가져오기…") { importing = true }
          if case .image = model.currentBrush.tip {
            Button("둥근 끝으로 되돌리기") {
              var brush = model.currentBrush
              brush.tip = .round
              model.currentBrush = brush
            }
          }
        }
        Section("손떨림") {
          row("손떨림 보정", \.smoothing, 0...1, percent)
        }
        Section {
          Button("브러시 삭제", role: .destructive) {
            model.deleteBrush(model.brushID)
            dismiss()
          }
          .disabled(model.brushes.count < 2)
        }
      }
      .navigationTitle(model.currentBrush.name)
      .toolbar { Button("완료") { dismiss() } }
      .fileImporter(isPresented: $importing, allowedContentTypes: [.image]) { result in
        if case .success(let url) = result { Task { await model.importTip(from: url) } }
      }
    }
  }

  private var tipName: String {
    if case .image = model.currentBrush.tip { return "이미지" }
    return "둥근 끝"
  }

  private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }

  private func edit<T>(_ key: WritableKeyPath<Brush, T>, _ value: T) {
    var brush = model.currentBrush
    brush[keyPath: key] = value
    model.currentBrush = brush
  }

  private func row(
    _ label: String, _ key: WritableKeyPath<Brush, Double>, _ range: ClosedRange<Double>,
    _ format: @escaping (Double) -> String
  ) -> some View {
    VStack(alignment: .leading) {
      HStack {
        Text(label)
        Spacer()
        Text(format(model.currentBrush[keyPath: key])).monospacedDigit().foregroundStyle(.secondary)
      }
      Slider(
        value: Binding(get: { model.currentBrush[keyPath: key] }, set: { edit(key, $0) }),
        in: range)
    }
  }
}
