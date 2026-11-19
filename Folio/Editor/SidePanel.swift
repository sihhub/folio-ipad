import FolioCore
import SwiftUI

struct SidePanel: View {
  @Bindable var model: EditorModel
  let importProportions: () -> Void
  @State private var renaming: LayerInfo?
  @State private var renameText = ""
  @State private var deleting: LayerInfo?
  @State private var editingBrush = false

  var body: some View {
    if model.editsProportions {
      ProportionPanel(model: model, importFile: importProportions)
    } else {
      drawingPanel
    }
  }

  private var drawingPanel: some View {
    VStack(spacing: 0) {
      header("레이어") {
        Button("레이어 추가", systemImage: "plus") { model.addLayer() }.labelStyle(.iconOnly)
      }
      ScrollView {
        VStack(spacing: 2) {
          ForEach(model.page.layers.reversed()) { layerRow($0) }
          guideRow
        }
        .padding(8)
      }
      if let active = model.activeLayer {
        sliderRow(
          "불투명도",
          Binding(
            get: { active.opacity },
            set: { value in model.updateLayer(active.id) { $0.opacity = value } }), 0...1
        ) { "\(Int(($0 * 100).rounded()))%" }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
      }
      Divider()
      header("브러시") {
        Button("브러시 고치기", systemImage: "slider.horizontal.3") { editingBrush = true }
          .labelStyle(.iconOnly)
        Button("새 브러시", systemImage: "plus") { model.addBrush() }.labelStyle(.iconOnly)
      }
      ScrollView {
        VStack(spacing: 2) {
          ForEach(model.brushes) { brushRow($0) }
        }
        .padding(8)
      }
    }
    .background(Color(uiColor: .systemBackground))
    .sheet(isPresented: $editingBrush) { BrushEditor(model: model) }
    .alert(
      "레이어 이름",
      isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    ) {
      TextField("이름", text: $renameText)
      Button("바꾸기") {
        if let layer = renaming { model.updateLayer(layer.id) { $0.name = renameText } }
      }
      Button("취소", role: .cancel) {}
    }
    .confirmationDialog(
      "「\(deleting?.name ?? "")」을 지울까요?",
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
      titleVisibility: .visible
    ) {
      Button("레이어 삭제", role: .destructive) {
        if let layer = deleting { model.deleteLayer(layer.id) }
      }
    }
  }

  private func header(_ title: String, @ViewBuilder buttons: () -> some View) -> some View {
    HStack {
      Text(title).font(.headline)
      Spacer()
      buttons()
    }
    .padding(.horizontal, 12)
    .padding(.top, 12)
    .padding(.bottom, 4)
  }

  private func layerRow(_ layer: LayerInfo) -> some View {
    let selected = layer.id == model.page.activeLayerID
    return HStack(spacing: 10) {
      Button(layer.isVisible ? "숨기기" : "보이기", systemImage: layer.isVisible ? "eye" : "eye.slash") {
        model.updateLayer(layer.id) { $0.isVisible.toggle() }
      }
      .labelStyle(.iconOnly)
      .buttonStyle(.plain)
      .foregroundStyle(layer.isVisible ? .primary : .secondary)
      Text(layer.name).lineLimit(1)
      Spacer()
      Text("\(Int((layer.opacity * 100).rounded()))%").font(.caption).foregroundStyle(.secondary)
    }
    .padding(10)
    .background(
      selected ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 8)
    )
    .contentShape(Rectangle())
    .onTapGesture { model.selectLayer(layer.id) }
    .contextMenu {
      Button("이름 바꾸기", systemImage: "pencil") {
        renameText = layer.name
        renaming = layer
      }
      Button("위로", systemImage: "arrow.up") { model.moveLayer(layer.id, by: 1) }
      Button("아래로", systemImage: "arrow.down") { model.moveLayer(layer.id, by: -1) }
      Button("삭제", systemImage: "trash", role: .destructive) { deleting = layer }
        .disabled(model.page.layers.count < 2)
    }
  }

  private var guideRow: some View {
    HStack(spacing: 10) {
      Image(systemName: model.page.guideVisible ? "eye" : "eye.slash")
        .foregroundStyle(.secondary)
      Text(model.isScene ? "구도 가이드" : "기초선").foregroundStyle(.secondary)
      Spacer()
      Text("추출 안 함").font(.caption).foregroundStyle(.secondary)
    }
    .padding(10)
  }

  private func brushRow(_ brush: Brush) -> some View {
    let selected = brush.id == model.brushID
    return HStack {
      Text(brush.name).lineLimit(1)
      Spacer()
      Text("\(Int(brush.size.rounded())) px").font(.caption).foregroundStyle(.secondary)
    }
    .padding(10)
    .background(
      selected ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 8)
    )
    .contentShape(Rectangle())
    .onTapGesture { model.selectBrush(brush.id) }
  }
}
