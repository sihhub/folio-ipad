import FolioCore
import SwiftUI

private let paper = Color(red: 0.957, green: 0.945, blue: 0.918)

struct EditorView: View {
  @State private var model: EditorModel?
  @State private var failure: String?

  var body: some View {
    Group {
      if let model {
        EditorScreen(model: model)
      } else if let failure {
        Text(failure).padding()
      } else {
        ProgressView()
      }
    }
    .task {
      guard model == nil else { return }
      do {
        let m = EditorModel(renderer: try Renderer())
        await m.load()
        model = m
        #if DEBUG
          let args = CommandLine.arguments
          let demoFolder = URL.documentsDirectory.appending(path: "DemoExport")
          if args.contains("-demoScene") {
            await m.runSceneDemo(exportTo: args.contains("-demoSceneExport") ? demoFolder : nil)
            if args.contains("-demoSceneShare") { await m.export() }
          } else if args.contains("-demoUndo") {
            await m.runUndoDemo(reportTo: demoFolder)
          } else if args.contains("-demoPencil") {
            await m.runPencilDemo(reportTo: demoFolder)
          } else if args.contains("-demo") {
            await m.runDemo(exportTo: args.contains("-demoExport") ? demoFolder : nil)
          }
        #endif
      } catch {
        failure = "그리기 엔진(Metal)을 시작하지 못했습니다: \(error)"
      }
    }
  }
}

private struct EditorScreen: View {
  @Bindable var model: EditorModel
  @Environment(\.scenePhase) private var scenePhase
  @State private var showNewCharacter = false
  @State private var newCharacterName = ""
  @State private var showFolderPicker = false

  var body: some View {
    VStack(spacing: 0) {
      topBar
      Divider()
      if model.isScene {
        SceneBar(model: model)
        Divider()
      }
      toolBar
      Divider()
      HStack(spacing: 0) {
        CanvasView(model: model)
        Divider()
        SidePanel(model: model).frame(width: 300)
      }
    }
    .background(paper)
    .overlay(alignment: .bottom) { toast }
    .fileImporter(isPresented: $showFolderPicker, allowedContentTypes: [.folder]) { result in
      if case .success(let url) = result { Task { await model.setExchangeFolder(url) } }
    }
    .onChange(of: model.needsExchangeFolder) {
      guard model.needsExchangeFolder else { return }
      model.needsExchangeFolder = false
      model.message = "추출할 교환 폴더를 고르세요"
      showFolderPicker = true
    }
    .onChange(of: scenePhase) { _, phase in
      if phase != .active { Task { await model.saveInBackground() } }
    }
    .alert("새 캐릭터", isPresented: $showNewCharacter) {
      TextField("캐릭터 id", text: $newCharacterName)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
      Button("만들기") {
        Task {
          if let error = await model.newCharacter(newCharacterName) { model.message = error }
        }
      }
      Button("취소", role: .cancel) {}
    } message: {
      Text("교환 폴더 안의 캐릭터 폴더 이름이 됩니다.")
    }
  }

  private var topBar: some View {
    HStack(spacing: 16) {
      Menu {
        ForEach(model.characterIDs, id: \.self) { id in
          Button {
            Task { await model.switchCharacter(id) }
          } label: {
            if id == model.character.id { Label(id, systemImage: "checkmark") } else { Text(id) }
          }
        }
        Divider()
        Button("새 캐릭터…", systemImage: "plus") {
          newCharacterName = ""
          showNewCharacter = true
        }
      } label: {
        Label(model.character.id, systemImage: "person.crop.rectangle").font(.headline)
      }
      .disabled(model.isSwitching)

      PageButton(model: model)

      if !model.isScene {
        Menu {
          Picker(
            "등신",
            selection: Binding(get: { model.character.heads }, set: { model.setHeads($0) })
          ) {
            ForEach(Format.headsOptions, id: \.self) { Text("\(formatHeight($0))등신").tag($0) }
          }
        } label: {
          Text("\(formatHeight(model.character.heads))등신")
        }

        Toggle(
          "기초선",
          isOn: Binding(get: { model.page.guideVisible }, set: { model.setGuideVisible($0) })
        )
        .toggleStyle(.button)
      }

      Spacer()

      Button("되돌리기", systemImage: "arrow.uturn.backward") { model.undo() }
        .labelStyle(.iconOnly)
        .disabled(!model.canUndo)
      Button("다시 하기", systemImage: "arrow.uturn.forward") { model.redo() }
        .labelStyle(.iconOnly)
        .disabled(!model.canRedo)
      Button("화면에 맞추기", systemImage: "arrow.up.left.and.arrow.down.right") {
        model.canvasView?.fit()
      }
      .labelStyle(.iconOnly)
      Menu {
        Toggle("손가락으로 그리기", isOn: $model.fingerDrawing)
        Button("교환 폴더 바꾸기…", systemImage: "folder") { showFolderPicker = true }
      } label: {
        Label("설정", systemImage: "gearshape").labelStyle(.iconOnly)
      }
      Button {
        Task { await model.export() }
      } label: {
        Label("추출", systemImage: "square.and.arrow.up")
      }
      .buttonStyle(.borderedProminent)
      .disabled(model.isExporting || model.isSwitching)
      .background(ShareSheetAnchor(url: $model.shareURL))
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 8)
  }

  private var toolBar: some View {
    HStack(spacing: 20) {
      Picker("도구", selection: $model.tool) {
        ForEach(Tool.allCases) { Text($0.label).tag($0) }
      }
      .pickerStyle(.segmented)
      .frame(width: 180)
      Text(model.currentBrush.name).font(.headline).lineLimit(1).frame(
        width: 120, alignment: .leading)
      sliderRow("크기", brushValue(\.size), Brush.sizeRange) { "\(Int($0.rounded())) px" }
      sliderRow("불투명도", brushValue(\.opacity), 0.01...1) { "\(Int(($0 * 100).rounded()))%" }
      ColorPicker("색", selection: $model.color, supportsOpacity: false)
        .labelsHidden()
      Spacer()
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 6)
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

  @ViewBuilder
  private var toast: some View {
    if let message = model.message {
      Text(message)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .padding(.bottom, 24)
        .task(id: message) {
          try? await Task.sleep(for: .seconds(4))
          if model.message == message { model.message = nil }
        }
    }
  }
}

func sliderRow(
  _ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
  format: @escaping (Double) -> String
) -> some View {
  HStack(spacing: 8) {
    Text(label).font(.caption)
    Slider(value: value, in: range).frame(width: 150)
    Text(format(value.wrappedValue)).font(.caption.monospacedDigit()).frame(
      width: 52, alignment: .trailing)
  }
}
