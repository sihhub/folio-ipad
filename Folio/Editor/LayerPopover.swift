import FolioCore
import SwiftUI

/// 레이어 팝오버. 맨 위 「그림 넣기 ▾」(명세 9단계), 그 아래 레이어 목록(위가 맨 위 레이어). 맨 아래 가이드 줄에서
/// 기초선·구도 가이드를 보이고 숨기고 불투명도를 바꾼다.
struct LayerPopover: View {
  @Bindable var model: EditorModel
  /// 「그림 넣기 ▾」에서 고른 길. 팝오버를 닫고 편집 화면이 고르기를 띄운다.
  let insertPicture: (PictureSource) -> Void
  @State private var renaming: LayerInfo?
  @State private var renameText = ""
  @State private var deleting: LayerInfo?

  private static let rowHeight: CGFloat = 52

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      insertMenu
      HStack {
        Text("레이어").font(.headline).foregroundStyle(Theme.text)
        Spacer()
        Button("레이어 추가", systemImage: "plus") { model.addLayer() }
          .buttonStyle(IconButtonStyle(size: 34))
      }
      ScrollView {
        VStack(spacing: 4) {
          ForEach(model.page.layers.reversed()) { layerRow($0) }
        }
      }
      .frame(height: min(CGFloat(model.page.layers.count) * (Self.rowHeight + 4), 300))
      if let active = model.activeLayer {
        percentSlider(
          "「\(active.name)」 불투명도",
          Binding(
            get: { active.opacity },
            set: { value in model.updateLayer(active.id) { $0.opacity = value } }))
      }
      // 모작 문서에는 가이드가 없다(명세 11단계). 원본은 레이어가 아니라 여기에 두지 않는다.
      if !model.isStudy {
        Divider()
        guideSection
      }
      if model.referenceGuide != nil || model.underlay != nil || model.canEditPerspective {
        Divider()
        ReferenceLayerRows(model: model)
      }
    }
    .padding(16)
    .frame(width: 340)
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
    .alert(
      "「\(deleting?.name ?? "")」을 지울까요?",
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    ) {
      Button("레이어 삭제", role: .destructive) {
        if let layer = deleting { model.deleteLayer(layer.id) }
      }
      Button("취소", role: .cancel) {}
    } message: {
      Text("되돌리기로 다시 살릴 수 있습니다.")
    }
  }

  /// 따라 그릴 그림을 넣는다 — 지금 레이어 바로 위에 그림 레이어로 들어간다(「놓기」에서 자리를 잡은 뒤).
  private var insertMenu: some View {
    Menu {
      Button("참고 스케치에서", systemImage: "photo.stack") { insertPicture(.reference) }
      Button("사진 앱에서", systemImage: "photo.on.rectangle") { insertPicture(.photos) }
      Button("파일 앱에서", systemImage: "folder") { insertPicture(.files) }
      Button("붙여넣기", systemImage: "doc.on.clipboard") { insertPicture(.paste) }
    } label: {
      ChipLabel(title: "그림 넣기", value: nil, systemImage: "photo.badge.plus")
    }
    .disabled(model.isPlacing)
  }

  private func layerRow(_ layer: LayerInfo) -> some View {
    let selected = layer.id == model.page.activeLayerID
    return HStack(spacing: 10) {
      eyeButton(layer.isVisible, name: layer.name) {
        model.updateLayer(layer.id) { $0.isVisible.toggle() }
      }
      // 그림 레이어(명세 9단계): 원본과 펜슬 자리를 기억하는 레이어.
      if layer.isPicture {
        Image(systemName: "photo")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(layer.isVisible ? Theme.secondaryText : Theme.tertiaryText)
          .accessibilityLabel("그림 레이어")
      }
      Text(layer.name).lineLimit(1)
        .fontWeight(selected ? .semibold : .regular)
        .foregroundStyle(layer.isVisible ? Theme.text : .secondary)
      Spacer()
      Text("\(Int((layer.opacity * 100).rounded()))%").font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
      Menu {
        layerActions(layer)
      } label: {
        Label("「\(layer.name)」 더 보기", systemImage: "ellipsis")
          .labelStyle(.iconOnly)
          .foregroundStyle(Theme.secondaryText)
          .frame(width: 32, height: 32)
          .contentShape(Rectangle())
      }
    }
    .padding(.horizontal, 8)
    .frame(height: Self.rowHeight)
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(selected ? Theme.raised : Color.clear)
    )
    .contentShape(Rectangle())
    .onTapGesture { model.selectLayer(layer.id) }
    .contextMenu { layerActions(layer) }
    .accessibilityElement(children: .contain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  @ViewBuilder private func layerActions(_ layer: LayerInfo) -> some View {
    Button("이름 바꾸기", systemImage: "pencil") {
      renameText = layer.name
      renaming = layer
    }
    Button("위로", systemImage: "arrow.up") { model.moveLayer(layer.id, by: 1) }
    Button("아래로", systemImage: "arrow.down") { model.moveLayer(layer.id, by: -1) }
    Button("삭제", systemImage: "trash", role: .destructive) { deleting = layer }
      .disabled(model.page.layers.count < 2)
  }

  /// 기초선(설정화·물건 설정)·구도 가이드(장면·미술 설정). 추출에는 넣지 않는다. 장면이면 구도선·바닥 원근선도 여기서 바꾼다 —
  /// 마네킹을 옮기지 않으므로 그리는 중에도 바꿀 수 있어야 한다. 미술 설정은 구도선 종류를 고른다.
  @ViewBuilder private var guideSection: some View {
    let name = model.isSheet || model.isDesign ? "기초선" : "구도 가이드"
    HStack(spacing: 10) {
      eyeButton(model.page.guideVisible, name: name) {
        model.setGuideVisible(!model.page.guideVisible)
      }
      Text(name).fontWeight(.semibold).foregroundStyle(Theme.text)
      Spacer()
      Text("추출 안 함").font(.caption).foregroundStyle(.secondary)
    }
    percentSlider(
      "\(name) 불투명도",
      Binding(get: { model.page.guideOpacity }, set: { model.setGuideOpacity($0) })
    )
    .disabled(!model.page.guideVisible)
    if let world = model.world {
      Menu {
        Picker(
          "구도선 종류",
          selection: Binding(
            get: { world.composition }, set: { model.setWorldComposition($0) })
        ) {
          ForEach(CompositionGrid.allCases, id: \.self) { Text($0.label).tag($0) }
        }
      } label: {
        ChipLabel(
          title: "구도선 종류", value: world.composition.label,
          systemImage: "squareshape.split.3x3")
      }
    }
    if let scene = model.scene, scene.isTracing {
      // 따라 그리기 장면은 카메라가 없어 구도선만 고른다(명세 9단계).
      Menu {
        Picker("구도선", selection: sceneSetting(\.composition)) {
          ForEach(CompositionGrid.allCases, id: \.self) { Text($0.label).tag($0) }
        }
      } label: {
        ChipLabel(
          title: "구도선", value: model.sceneSettings.composition.label,
          systemImage: "squareshape.split.3x3")
      }
    } else if model.isScene {
      HStack(spacing: 8) {
        Menu {
          Picker("구도선", selection: sceneSetting(\.composition)) {
            ForEach(CompositionGrid.allCases, id: \.self) { Text($0.label).tag($0) }
          }
        } label: {
          ChipLabel(
            title: "구도선", value: model.sceneSettings.composition.label,
            systemImage: "squareshape.split.3x3")
        }
        Toggle(isOn: sceneSetting(\.showsFloor)) {
          Label("바닥 원근선", systemImage: "perspective")
        }
        .toggleStyle(.button)
        .buttonStyle(PillButtonStyle(prominent: model.sceneSettings.showsFloor))
        .fixedSize()
      }
      if let camera = model.sceneCamera {
        Text(
          "카메라 — 방향 \(degrees(camera.direction)) · 높이각 \(degrees(camera.pitch)) · 기울기 \(degrees(camera.roll))"
        )
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.secondary)
      }
    }
  }

  private func eyeButton(_ visible: Bool, name: String, toggle: @escaping () -> Void) -> some View {
    Button(action: toggle) {
      Label(
        visible ? "「\(name)」 숨기기" : "「\(name)」 보이기", systemImage: visible ? "eye.fill" : "eye.slash"
      )
    }
    .buttonStyle(IconButtonStyle(selected: visible, size: 34))
  }

  private func percentSlider(_ title: String, _ value: Binding<Double>) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        Spacer()
        Text("\(Int((value.wrappedValue * 100).rounded()))%").font(.caption.monospacedDigit())
          .foregroundStyle(Theme.text)
      }
      Slider(value: value, in: 0...1) { Text(title) }
    }
  }

  private func sceneSetting<T>(_ key: WritableKeyPath<SceneSettings, T>) -> Binding<T> {
    Binding(
      get: { model.sceneSettings[keyPath: key] },
      set: { value in model.updateSceneSettings { $0[keyPath: key] = value } })
  }

  private func degrees(_ value: Double) -> String { "\(Int(value.rounded()))°" }
}
