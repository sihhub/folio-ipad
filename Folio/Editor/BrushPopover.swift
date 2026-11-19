import FolioCore
import SwiftUI

/// 브러시 팝오버: 목록에서 고르고, 지금 브러시를 복사해 더하고, 값을 고친다(`BrushEditor`).
struct BrushPopover: View {
  @Bindable var model: EditorModel
  @State private var editingBrush = demoPopover("brushEditor")

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Text("브러시").font(.headline).foregroundStyle(Theme.text)
        Spacer()
        Button("브러시 고치기", systemImage: "slider.horizontal.3") { editingBrush = true }
          .buttonStyle(IconButtonStyle(size: 34))
        Button("새 브러시", systemImage: "plus") { model.addBrush() }
          .buttonStyle(IconButtonStyle(size: 34))
      }
      ScrollView {
        VStack(spacing: 4) {
          ForEach(model.brushes) { brushRow($0) }
        }
      }
      .frame(height: min(CGFloat(model.brushes.count) * 50, 360))
      Text("＋는 지금 브러시를 복사해 새 브러시를 만듭니다.")
        .font(.caption2).foregroundStyle(.secondary)
    }
    .padding(16)
    .frame(width: 320)
    .sheet(isPresented: $editingBrush) { BrushEditor(model: model) }
  }

  private func brushRow(_ brush: Brush) -> some View {
    let selected = brush.id == model.brushID
    return Button {
      model.selectBrush(brush.id)
    } label: {
      HStack(spacing: 10) {
        Circle()
          .fill(selected ? Color.white : Color.white.opacity(0.3))
          .frame(
            width: 10 + CGFloat(min(brush.size, 60)) / 5,
            height: 10 + CGFloat(min(brush.size, 60)) / 5
          )
          .frame(width: 26)
        Text(brush.name).lineLimit(1)
          .fontWeight(selected ? .semibold : .regular)
          .foregroundStyle(Theme.text)
        Spacer()
        Text("\(Int(brush.size.rounded())) px").font(.caption.monospacedDigit())
          .foregroundStyle(.secondary)
      }
      .padding(.horizontal, 10)
      .frame(height: 46)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(selected ? Theme.raised : Color.clear)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
