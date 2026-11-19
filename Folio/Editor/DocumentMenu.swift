import FolioCore
import SwiftUI

/// 위쪽 줄 왼쪽의 문서 메뉴(「캐릭터 › 설정화 ▾」). 캐릭터 바꾸기·새 캐릭터와 그 캐릭터의 설정화·장면 목록을 한 곳에 모은다.
struct DocumentMenuButton: View {
  @Bindable var model: EditorModel
  @State private var showing = demoPopover("document")

  private var pageName: String { model.scene?.name ?? "설정화" }

  var body: some View {
    Button {
      showing = true
    } label: {
      HStack(spacing: 6) {
        Image(systemName: model.isScene ? "film" : "person.crop.rectangle.stack")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(.white)
          .frame(width: 30, height: 30)
          .background(Circle().fill(Theme.candy))
        Text(model.character.id).foregroundStyle(.secondary)
          .layoutPriority(1)
        Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
        Text(pageName).fontWeight(.semibold).foregroundStyle(Theme.ink)
          .layoutPriority(2)
        Image(systemName: "chevron.down").font(.caption2.weight(.bold))
          .foregroundStyle(Theme.accent)
      }
      .font(.subheadline)
      .lineLimit(1)
      .padding(.leading, 4)
      .padding(.trailing, 12)
      .frame(height: 38)
      .background(Capsule().fill(Color.white.opacity(0.9)))
      .overlay(Capsule().strokeBorder(Theme.crystal.opacity(0.7), lineWidth: 1))
      .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("문서: \(model.character.id), \(pageName)")
    .accessibilityHint("캐릭터와 설정화·장면을 바꿉니다")
    .disabled(model.isSwitching)
    .popover(isPresented: $showing) {
      DocumentMenu(model: model) { showing = false }
        .frame(width: 380, height: 540)
    }
  }
}

private struct DocumentMenu: View {
  @Bindable var model: EditorModel
  let dismiss: () -> Void
  @State private var renaming: SceneDocument?
  @State private var renameText = ""
  @State private var deleting: SceneDocument?
  @State private var showNewCharacter = false
  @State private var newCharacterName = ""

  var body: some View {
    NavigationStack {
      List {
        Section("캐릭터") {
          NavigationLink {
            CharacterList(model: model, dismiss: dismiss, newCharacter: askNewCharacter)
          } label: {
            HStack {
              Label(model.character.id, systemImage: "person.crop.circle")
                .foregroundStyle(Theme.ink)
              Spacer()
              Text("바꾸기").font(.caption).foregroundStyle(.secondary)
            }
          }
          Button("새 캐릭터…", systemImage: "plus") { askNewCharacter() }
        }
        Section {
          row(
            "설정화", detail: "정면 · 옆 · 뒤", systemImage: "person.crop.rectangle.stack",
            selected: !model.isScene
          ) {
            dismiss()
            Task { await model.openSheet() }
          }
        }
        Section("장면") {
          if model.scenes.isEmpty {
            Text("아직 장면이 없습니다. 「새 장면」으로 모션과 카메라 구도를 잡는 장면을 만듭니다.")
              .font(.callout)
              .foregroundStyle(.secondary)
          }
          ForEach(model.scenes) { scene in
            sceneRow(scene)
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
    .tint(Theme.accent)
    .alert("새 캐릭터", isPresented: $showNewCharacter) {
      TextField("캐릭터 id", text: $newCharacterName)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
      Button("만들기") {
        let name = newCharacterName
        dismiss()
        Task {
          if let error = await model.newCharacter(name) { model.message = error }
        }
      }
      Button("취소", role: .cancel) {}
    } message: {
      Text("교환 폴더 안의 캐릭터 폴더 이름이 됩니다.")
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

  private func askNewCharacter() {
    newCharacterName = ""
    showNewCharacter = true
  }

  private func sceneRow(_ scene: SceneDocument) -> some View {
    HStack(spacing: 8) {
      row(
        scene.name, detail: scene.settings.aspect.label, systemImage: "film",
        selected: model.scene?.id == scene.id
      ) {
        dismiss()
        Task { await model.openScene(scene.id) }
      }
      Menu {
        sceneActions(scene)
      } label: {
        Label("「\(scene.name)」 더 보기", systemImage: "ellipsis.circle")
          .labelStyle(.iconOnly)
          .foregroundStyle(Theme.accent)
          .frame(width: 32, height: 32)
          .contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
    }
    .contextMenu { sceneActions(scene) }
    .swipeActions {
      Button("삭제", systemImage: "trash", role: .destructive) { deleting = scene }
      Button("이름 바꾸기", systemImage: "pencil") { rename(scene) }
    }
  }

  @ViewBuilder private func sceneActions(_ scene: SceneDocument) -> some View {
    Button("이름 바꾸기", systemImage: "pencil") { rename(scene) }
    Button("삭제", systemImage: "trash", role: .destructive) { deleting = scene }
  }

  private func rename(_ scene: SceneDocument) {
    renameText = scene.name
    renaming = scene
  }

  private func row(
    _ title: String, detail: String, systemImage: String, selected: Bool,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack {
        Label(title, systemImage: systemImage).lineLimit(1)
        Spacer()
        Text(detail).font(.caption).foregroundStyle(.secondary)
        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
          .opacity(selected ? 1 : 0)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
    .foregroundStyle(Theme.ink)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

private struct CharacterList: View {
  @Bindable var model: EditorModel
  let dismiss: () -> Void
  let newCharacter: () -> Void

  var body: some View {
    List {
      Section {
        ForEach(model.characterIDs, id: \.self) { id in
          Button {
            dismiss()
            Task { await model.switchCharacter(id) }
          } label: {
            HStack {
              Label(id, systemImage: "person.crop.circle").foregroundStyle(Theme.ink)
              Spacer()
              Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                .opacity(id == model.character.id ? 1 : 0)
            }
            .contentShape(Rectangle())
          }
          .accessibilityAddTraits(id == model.character.id ? .isSelected : [])
        }
      }
      Section {
        Button("새 캐릭터…", systemImage: "plus") { newCharacter() }
      }
    }
    .navigationTitle("캐릭터 바꾸기")
    .navigationBarTitleDisplayMode(.inline)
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
      RoundedRectangle(cornerRadius: 3)
        .stroke(Theme.accent, lineWidth: 1.5)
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
