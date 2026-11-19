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
          if args.contains("-demoProportions") {
            await m.runProportionsDemo(reportTo: demoFolder)
          } else if args.contains("-demoProportionsHandles") {
            await m.showProportionHandlesForDemo()
          } else if args.contains("-demoProportionsDrag") {
            await m.holdProportionDragForDemo()
          } else if args.contains("-demoProportionsScene") {
            await m.showProportionSceneForDemo(edited: !args.contains("-demoDefaultCharacter"))
          } else if args.contains("-demoSceneFraming") {
            await m.runSceneFramingDemo(
              reportTo: demoFolder, pose: args.contains("-demoJumpReady"),
              draw: args.contains("-demoSceneDraw"))
          } else if args.contains("-demoEmptyScenes") {
            await m.openFreshDemoCharacter("시연-빈목록")
          } else if let i = args.firstIndex(of: "-demoSceneSetup"), i + 1 < args.count {
            await m.runSceneSetupDemo(args[i + 1])
          } else if args.contains("-demoScene") {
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
  /// 파일 고르기는 한 곳에서만 띄운다 — 한 화면에 여러 개를 달면 SwiftUI가 하나만 띄우는 일이 있어서.
  @State private var picking = false
  /// 고르기가 닫힌 뒤에 결과가 오므로 `picking`과 따로 둔다.
  @State private var pickTarget = PickTarget.exchangeFolder
  @State private var importError: String?
  /// 고친 비율을 버리게 되는 등신 바꾸기 — 확인을 받을 때까지 들고 있는다.
  @State private var pendingHeads: Double?

  private enum PickTarget {
    case exchangeFolder, proportions
  }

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
          .overlay(alignment: .top) { framingHint }
        Divider()
        SidePanel(model: model) { pick(.proportions) }.frame(width: 300)
      }
    }
    .background(paper)
    .overlay(alignment: .bottom) { toast }
    .fileImporter(
      isPresented: $picking,
      allowedContentTypes: pickTarget == .proportions ? [.json] : [.folder]
    ) { result in
      guard case .success(let url) = result else { return }
      switch pickTarget {
      case .proportions: importError = model.importProportions(from: url)
      case .exchangeFolder: Task { await model.setExchangeFolder(url) }
      }
    }
    .alert(
      "비율을 불러오지 못했습니다",
      isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })
    ) {
      Button("확인", role: .cancel) {}
    } message: {
      Text(importError ?? "")
    }
    .alert(
      "고친 비율이 기본값으로 돌아갑니다",
      isPresented: Binding(get: { pendingHeads != nil }, set: { if !$0 { pendingHeads = nil } })
    ) {
      Button("\(formatHeight(pendingHeads ?? 0))등신으로 바꾸기", role: .destructive) {
        if let heads = pendingHeads { model.setHeads(heads) }
      }
      Button("취소", role: .cancel) {}
    } message: {
      Text("등신을 바꾸면 그 등신의 기본 비율로 다시 깝니다. 비율은 되돌리기로 돌아오지 않습니다.")
    }
    .onChange(of: model.needsExchangeFolder) {
      guard model.needsExchangeFolder else { return }
      model.needsExchangeFolder = false
      model.message = "추출할 교환 폴더를 고르세요"
      pick(.exchangeFolder)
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
            selection: Binding(get: { model.character.heads }, set: { requestHeads($0) })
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

        Toggle(
          "비율 고치기",
          isOn: Binding(
            get: { model.isEditingProportions }, set: { model.setEditingProportions($0) })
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
        Button("교환 폴더 바꾸기…", systemImage: "folder") { pick(.exchangeFolder) }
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

  private func pick(_ target: PickTarget) {
    pickTarget = target
    picking = true
  }

  private func requestHeads(_ heads: Double) {
    guard heads != model.character.heads else { return }
    if model.headsChangeDiscardsEdits {
      pendingHeads = heads
    } else {
      model.setHeads(heads)
    }
  }

  /// 좁은 화면(11인치 세로)에서도 잘리지 않게 이름 칸과 슬라이더가 줄어든다. 넓으면 원래 크기로 둔다.
  private var toolBar: some View {
    HStack(spacing: 14) {
      Picker("도구", selection: $model.tool) {
        ForEach(Tool.allCases) { Text($0.label).tag($0) }
      }
      .pickerStyle(.segmented)
      .frame(minWidth: 130, maxWidth: 180)
      .fixedSize(horizontal: true, vertical: false)
      Text(model.currentBrush.name).font(.headline).lineLimit(1)
        .frame(minWidth: 48, maxWidth: 120, alignment: .leading)
      sliderRow("크기", brushValue(\.size), Brush.sizeRange) { "\(Int($0.rounded())) px" }
      sliderRow("불투명도", brushValue(\.opacity), 0.01...1) { "\(Int(($0 * 100).rounded()))%" }
      ColorPicker("색", selection: $model.color, supportsOpacity: false)
        .labelsHidden()
        .fixedSize()
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 6)
  }

  /// 구도 잡기 중에는 캔버스 위에 조작을 짧게 띄운다 — 펜슬로 그리려다 카메라가 돌아 놀라지 않게.
  @ViewBuilder private var framingHint: some View {
    if model.isFramingScene {
      Text("구도 잡기 — 끌어서 돌기 · 두 손가락으로 가까이·옮기기·기울이기")
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule())
        .padding(.top, 10)
        .allowsHitTesting(false)
    }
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
    Text(label).font(.caption).fixedSize()
    Slider(value: value, in: range).frame(minWidth: 70, maxWidth: 150)
    Text(format(value.wrappedValue)).font(.caption.monospacedDigit()).frame(
      width: 52, alignment: .trailing)
  }
}
