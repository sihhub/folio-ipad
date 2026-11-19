import FolioCore
import SwiftUI
import UIKit

/// 장면에서 위쪽에 두는 장면 조절 줄(명세 4단계 「고르는 것」). 설정화의 등신·기초선 자리를 대신한다.
struct SceneBar: View {
  @Bindable var model: EditorModel

  private static let yawPresets: [(label: String, degrees: Double)] = [
    ("정면", 0), ("3/4", 45), ("옆", 90), ("뒤", 180),
  ]

  var body: some View {
    // 가로 화면에서는 한 줄, 좁으면 두 줄, 그래도 좁으면(화면 나누기) 가로로 밀어 본다.
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 14) {
        cameraControls
        divider
        frameControls
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 6)
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 14) { cameraControls }
        HStack(spacing: 14) { frameControls }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 6)
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 14) {
          cameraControls
          divider
          frameControls
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// 마네킹과 카메라: 모션·샷·앵글·방향.
  @ViewBuilder private var cameraControls: some View {
    let yaw = model.sceneSettings.yaw
    choice("모션", \.motion, Motion.allCases, label: \.label)
    choice("샷", \.shot, ShotSize.allCases, label: \.label)
    choice("앵글", \.angle, CameraAngle.allCases, label: \.label)
    divider
    HStack(spacing: 6) {
      Text("방향").font(.caption)
      Slider(value: setting(\.yaw), in: 0...360).frame(width: 140)
      Text("\(Int(yaw.rounded()))°").font(.caption.monospacedDigit())
        .frame(width: 36, alignment: .trailing)
      ForEach(Self.yawPresets, id: \.degrees) { preset in
        Button(preset.label) { model.updateSceneSettings { $0.yaw = preset.degrees } }
          .buttonStyle(.bordered)
          .controlSize(.small)
          .tint(abs(yaw - preset.degrees) < 0.5 ? .accentColor : .secondary)
      }
    }
  }

  /// 화면: 기울기·구도선·바닥 원근선·구도 가이드 보이기.
  @ViewBuilder private var frameControls: some View {
    HStack(spacing: 6) {
      Text("기울기").font(.caption)
      Slider(value: setting(\.dutch), in: SceneSettings.dutchRange).frame(width: 110)
      Text("\(Int(model.sceneSettings.dutch.rounded()))°").font(.caption.monospacedDigit())
        .frame(width: 36, alignment: .trailing)
    }
    divider
    choice("구도선", \.composition, CompositionGrid.allCases, label: \.label)
    Toggle("바닥 원근선", isOn: setting(\.showsFloor)).toggleStyle(.button)
    Toggle(
      "구도 가이드",
      isOn: Binding(get: { model.page.guideVisible }, set: { model.setGuideVisible($0) })
    )
    .toggleStyle(.button)
  }

  private var divider: some View { Divider().frame(height: 22) }

  private func setting<T>(_ key: WritableKeyPath<SceneSettings, T>) -> Binding<T> {
    Binding(
      get: { model.sceneSettings[keyPath: key] },
      set: { value in model.updateSceneSettings { $0[keyPath: key] = value } })
  }

  private func choice<T: Hashable>(
    _ title: String, _ key: WritableKeyPath<SceneSettings, T>, _ options: [T],
    label: KeyPath<T, String>
  ) -> some View {
    Menu {
      Picker(title, selection: setting(key)) {
        ForEach(options, id: \.self) { Text($0[keyPath: label]).tag($0) }
      }
    } label: {
      HStack(spacing: 4) {
        Text(title).font(.caption).foregroundStyle(.secondary)
        Text(model.sceneSettings[keyPath: key][keyPath: label])
      }
    }
  }
}

/// 위쪽 줄의 「설정화 / 장면 이름」 버튼. 누르면 그 캐릭터의 설정화와 장면 목록이 뜬다.
struct PageButton: View {
  @Bindable var model: EditorModel
  #if DEBUG
    // 시뮬레이터에서는 누를 수가 없어, 목록 화면을 실행 인자로 바로 띄워 확인한다.
    @State private var showing = CommandLine.arguments.contains("-demoSceneList")
  #else
    @State private var showing = false
  #endif

  var body: some View {
    Button {
      showing = true
    } label: {
      HStack(spacing: 4) {
        Label(
          model.scene?.name ?? "설정화",
          systemImage: model.isScene ? "film" : "person.crop.rectangle.stack")
        Image(systemName: "chevron.down").font(.caption2)
      }
      .lineLimit(1)
    }
    .disabled(model.isSwitching)
    .popover(isPresented: $showing) {
      SceneList(model: model) { showing = false }
        .frame(width: 360, height: 480)
    }
  }
}

private struct SceneList: View {
  @Bindable var model: EditorModel
  let dismiss: () -> Void
  @State private var renaming: SceneDocument?
  @State private var renameText = ""
  @State private var deleting: SceneDocument?

  var body: some View {
    NavigationStack {
      List {
        Section {
          row("설정화", detail: "정면 · 옆 · 뒤", selected: !model.isScene) {
            dismiss()
            Task { await model.openSheet() }
          }
        }
        Section("장면") {
          ForEach(model.scenes) { scene in
            row(
              scene.name, detail: scene.settings.aspect.label,
              selected: model.scene?.id == scene.id
            ) {
              dismiss()
              Task { await model.openScene(scene.id) }
            }
            .contextMenu {
              Button("이름 바꾸기", systemImage: "pencil") {
                renameText = scene.name
                renaming = scene
              }
              Button("삭제", systemImage: "trash", role: .destructive) { deleting = scene }
            }
            .swipeActions {
              Button("삭제", systemImage: "trash", role: .destructive) { deleting = scene }
              Button("이름 바꾸기", systemImage: "pencil") {
                renameText = scene.name
                renaming = scene
              }
            }
          }
          NavigationLink {
            NewSceneForm(model: model, done: dismiss)
          } label: {
            Label("새 장면", systemImage: "plus")
          }
        }
      }
      .navigationTitle(model.character.id)
      .navigationBarTitleDisplayMode(.inline)
    }
    .alert(
      "장면 이름",
      isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    ) {
      TextField("이름", text: $renameText)
      Button("바꾸기") {
        guard let scene = renaming else { return }
        let name = renameText
        Task {
          if let error = await model.renameScene(scene.id, to: name) { model.message = error }
        }
      }
      Button("취소", role: .cancel) {}
    }
    .alert(
      "「\(deleting?.name ?? "")」을 지울까요?",
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    ) {
      Button("장면 삭제", role: .destructive) {
        guard let scene = deleting else { return }
        Task { await model.deleteScene(scene.id) }
      }
      Button("취소", role: .cancel) {}
    } message: {
      Text("그린 그림도 함께 지워지고 되돌릴 수 없습니다.")
    }
  }

  private func row(
    _ title: String, detail: String, selected: Bool, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack {
        Text(title).lineLimit(1)
        Spacer()
        Text(detail).font(.caption).foregroundStyle(.secondary)
        Image(systemName: "checkmark").opacity(selected ? 1 : 0)
      }
      .contentShape(Rectangle())
    }
    .foregroundStyle(.primary)
  }
}

private struct NewSceneForm: View {
  @Bindable var model: EditorModel
  let done: () -> Void
  @State private var name = ""
  @State private var aspect: FrameAspect = .wide
  @State private var error: String?

  var body: some View {
    Form {
      Section("이름") {
        TextField("장면 이름", text: $name)
      }
      Section {
        Picker("화면 비율", selection: $aspect) {
          ForEach(FrameAspect.allCases, id: \.self) { option in
            aspectRow(option).tag(option)
          }
        }
        .pickerStyle(.inline)
        .labelsHidden()
      } header: {
        Text("화면 비율")
      } footer: {
        Text("화면 비율은 만든 뒤에 바꿀 수 없습니다.")
      }
      if let error {
        Text(error).foregroundStyle(.red)
      }
    }
    .navigationTitle("새 장면")
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button("만들기") { create() }
      }
    }
    .onAppear {
      if name.isEmpty { name = SceneDocument.defaultName(existing: model.scenes.map(\.name)) }
    }
  }

  private func aspectRow(_ option: FrameAspect) -> some View {
    let size = option.canvasSize
    return HStack(spacing: 12) {
      // 고르기 전에 모양을 볼 수 있게 비율대로 작은 틀을 그린다.
      RoundedRectangle(cornerRadius: 2)
        .stroke(.secondary, lineWidth: 1.5)
        .aspectRatio(CGFloat(size.width) / CGFloat(size.height), contentMode: .fit)
        .frame(width: 28, height: 28)
      Text(option.label)
      Spacer()
      Text("\(size.width) × \(size.height)").font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
    }
  }

  private func create() {
    guard SceneDocument.cleanedName(name) != nil else {
      error = "장면 이름을 적어 주세요"
      return
    }
    let (name, aspect) = (name, aspect)
    done()
    Task {
      if let error = await model.createScene(name: name, aspect: aspect) { model.message = error }
    }
  }
}

/// 공유 시트(UIActivityViewController)를 이 뷰 자리에 붙여 띄운다 — iPad에서는 팝오버라 기준 위치가 있어야 한다.
struct ShareSheetAnchor: UIViewRepresentable {
  @Binding var url: URL?

  final class Coordinator {
    var presented: URL?
  }

  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeUIView(context: Context) -> UIView {
    let view = UIView()
    view.isUserInteractionEnabled = false
    return view
  }

  func updateUIView(_ view: UIView, context: Context) {
    guard let url, context.coordinator.presented != url else { return }
    let coordinator = context.coordinator
    let binding = $url
    coordinator.presented = url
    // 화면을 고치는 도중에 다른 화면을 띄우지 않게 다음 차례로 미룬다.
    Task {
      guard var top = view.window?.rootViewController else {
        coordinator.presented = nil
        binding.wrappedValue = nil
        return
      }
      while let next = top.presentedViewController { top = next }
      let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
      sheet.popoverPresentationController?.sourceView = view
      sheet.popoverPresentationController?.sourceRect = view.bounds
      sheet.completionWithItemsHandler = { _, _, _, _ in
        coordinator.presented = nil
        binding.wrappedValue = nil
      }
      top.present(sheet, animated: true)
    }
  }
}
