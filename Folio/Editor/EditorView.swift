import FolioCore
import SwiftUI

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

/// 편집 화면의 상태(명세 「화면 구성」). 설정화는 그리기 | 비율, 장면은 구도 | 그리기. 상태마다 펜슬이 하는 일과 보이는 조절이 다르다.
enum EditorMode: Hashable {
  case drawing, proportions, framing
}

extension EditorModel {
  var mode: EditorMode {
    if isScene { return isFramingScene ? .framing : .drawing }
    return editsProportions ? .proportions : .drawing
  }
}

private struct EditorScreen: View {
  @Bindable var model: EditorModel
  @Environment(\.scenePhase) private var scenePhase
  /// 파일 고르기는 한 곳에서만 띄운다 — 한 화면에 여러 개를 달면 SwiftUI가 하나만 띄우는 일이 있어서.
  @State private var picking = false
  /// 고르기가 닫힌 뒤에 결과가 오므로 `picking`과 따로 둔다.
  @State private var pickTarget = PickTarget.exchangeFolder
  @State private var importError: String?
  /// 고친 비율을 버리게 되는 등신 바꾸기 — 확인을 받을 때까지 들고 있는다.
  @State private var pendingHeads: Double?
  @State private var confirmingReframe = false

  private enum PickTarget {
    case exchangeFolder, proportions
  }

  var body: some View {
    GeometryReader { geo in
      // 11인치 세로(820pt)처럼 좁으면 위쪽 줄을 아이콘만으로 줄인다.
      let compact = geo.size.width < 960
      VStack(spacing: 0) {
        topBar(compact: compact)
        canvasArea
      }
    }
    .background(Theme.paper)
    .fontDesign(.rounded)
    .tint(Theme.accent)
    .preferredColorScheme(.light)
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
    .alert("구도를 다시 잡을까요?", isPresented: $confirmingReframe) {
      Button("구도 다시 잡기", role: .destructive) { model.reframeScene() }
      Button("취소", role: .cancel) {}
    } message: {
      Text("이미 그린 그림은 움직이지 않아 새 구도와 어긋날 수 있습니다.")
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
  }

  /// 위쪽 한 줄: 문서 메뉴 · 상태 전환(가운데) · 도구.
  private func topBar(compact: Bool) -> some View {
    TopBarLayout(spacing: compact ? 8 : 12) {
      DocumentMenuButton(model: model)
      ModeSwitch(model: model, compact: compact, requestFraming: requestFraming)
      TopBarTools(model: model, compact: compact) { pick(.exchangeFolder) }
    }
    .padding(.horizontal, EditorLayout.edge)
    .padding(.vertical, 8)
    .background {
      Color.white.opacity(0.55)
        .overlay(alignment: .bottom) { Theme.crystal.frame(height: 1.5).opacity(0.8) }
        .ignoresSafeArea(edges: .top)
    }
  }

  private var canvasArea: some View {
    let mode = model.mode
    return CanvasView(model: model)
      // 그리기가 아닐 때는 테두리를 강조색으로 둘러 「지금은 그리지 않는다」를 알린다.
      .overlay {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
          .strokeBorder(
            LinearGradient(
              colors: [
                Theme.accent.opacity(0.6), Theme.pink.opacity(0.5), Theme.accent.opacity(0.6),
              ],
              startPoint: .topLeading, endPoint: .bottomTrailing),
            lineWidth: 5
          )
          .padding(3)
          .opacity(mode == .drawing ? 0 : 1)
          .allowsHitTesting(false)
      }
      .overlay(alignment: .top) {
        PencilLine(model: model).padding(.top, 6)
      }
      .overlay(alignment: .leading) {
        if mode == .drawing {
          DrawingRail(model: model)
            .padding(.leading, EditorLayout.edge)
            .transition(.move(edge: .leading).combined(with: .opacity))
        }
      }
      .overlay(alignment: .bottom) {
        Group {
          switch mode {
          case .framing:
            FramingBar(model: model)
          case .proportions:
            ProportionBar(model: model, requestHeads: requestHeads) { pick(.proportions) }
          case .drawing:
            EmptyView()
          }
        }
        .padding(.bottom, EditorLayout.edge)
        .transition(.move(edge: .bottom).combined(with: .opacity))
      }
      .animation(.spring(response: 0.35, dampingFraction: 0.85), value: mode)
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

  /// 장면에서 그리기 → 구도. 그린 그림은 움직이지 않으므로, 그림이 있으면 먼저 묻는다.
  private func requestFraming() {
    if model.sceneHasDrawing() {
      confirmingReframe = true
    } else {
      model.reframeScene()
    }
  }

  @ViewBuilder
  private var toast: some View {
    if let message = model.message {
      Text(message)
        .font(.callout.weight(.medium))
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .glassPanel(cornerRadius: 20)
        // 아래 막대가 떠 있으면 그 위에 띄운다.
        .padding(
          .bottom, model.mode == .drawing ? 24 : EditorLayout.barHeight + EditorLayout.edge * 2
        )
        .task(id: message) {
          try? await Task.sleep(for: .seconds(4))
          if model.message == message { model.message = nil }
        }
    }
  }
}

/// 위쪽 줄 배치: 상태 전환을 화면 가운데에 두고, 오른쪽 도구와 겹치면 그만큼 왼쪽으로 민다. 문서 메뉴는 남은 자리에서 줄어든다.
private struct TopBarLayout: Layout {
  var spacing: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
    return CGSize(width: proposal.width ?? 800, height: height)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    guard subviews.count == 3 else { return }
    let (left, center, right) = (subviews[0], subviews[1], subviews[2])
    let middle = center.sizeThatFits(.unspecified)
    let tools = right.sizeThatFits(.unspecified)
    let x = min(bounds.midX, bounds.maxX - tools.width - spacing - middle.width / 2)
    let leftWidth = max(x - middle.width / 2 - spacing - bounds.minX, 0)
    left.place(
      at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
      proposal: ProposedViewSize(width: leftWidth, height: bounds.height))
    center.place(at: CGPoint(x: x, y: bounds.midY), anchor: .center, proposal: .unspecified)
    right.place(
      at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: .unspecified)
  }
}

/// 상태 전환 하나. 설정화는 「그리기 | 비율」, 장면은 「구도 | 그리기」.
private struct ModeSwitch: View {
  @Bindable var model: EditorModel
  let compact: Bool
  let requestFraming: () -> Void
  @Namespace private var selection

  private var options: [(mode: EditorMode, title: String, icon: String)] {
    model.isScene
      ? [(.framing, "구도", "camera.viewfinder"), (.drawing, "그리기", "pencil.tip")]
      : [(.drawing, "그리기", "pencil.tip"), (.proportions, "비율", "ruler")]
  }

  var body: some View {
    let current = model.mode
    HStack(spacing: 2) {
      ForEach(options, id: \.mode) { option in
        let selected = current == option.mode
        Button {
          choose(option.mode)
        } label: {
          HStack(spacing: 5) {
            if !compact { Image(systemName: option.icon) }
            Text(option.title)
          }
          .font(.subheadline.weight(.bold))
          .foregroundStyle(selected ? Color.white : Theme.ink)
          .padding(.horizontal, compact ? 14 : 18)
          .frame(height: 34)
          .background {
            if selected {
              Capsule().fill(Theme.candy)
                .shadow(color: Theme.accent.opacity(0.45), radius: 6, y: 2)
                .matchedGeometryEffect(id: "selected", in: selection)
            }
          }
          .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(option.title) 상태")
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
    .fixedSize()
    .padding(3)
    .background(Capsule().fill(Color.white.opacity(0.9)))
    .overlay(Capsule().strokeBorder(Theme.crystal, lineWidth: 1.5))
    .animation(.spring(response: 0.32, dampingFraction: 0.72), value: current)
  }

  private func choose(_ mode: EditorMode) {
    guard mode != model.mode else { return }
    switch mode {
    case .drawing:
      if model.isScene { model.startDrawingScene() } else { model.setEditingProportions(false) }
    case .proportions:
      model.setEditingProportions(true)
    case .framing:
      requestFraming()
    }
  }
}

/// 상태 전환 아래, 펜슬이 지금 하는 일을 한 줄로. 구도 상태에 들어가면 손동작 안내를 몇 초 더 보인다.
private struct PencilLine: View {
  @Bindable var model: EditorModel
  @State private var showsGestureHint = false

  private var line: (text: String, icon: String) {
    switch model.mode {
    case .proportions:
      return ("선을 끌어 비율을 고칩니다", "ruler")
    case .framing:
      return ("끌어서 카메라를 돌립니다", "rotate.3d")
    case .drawing:
      let erasing = model.tool == .eraser
      let who = model.fingerDrawing ? "펜슬·손가락으로" : "펜슬로"
      let text = "\(who) \(erasing ? "지웁니다" : "그립니다")" + (model.isScene ? " · 카메라 고정" : "")
      return (text, erasing ? "eraser" : "pencil.tip")
    }
  }

  var body: some View {
    let mode = model.mode
    let drawing = mode == .drawing
    VStack(spacing: 6) {
      Label(line.text, systemImage: line.icon)
        .font(.footnote.weight(.semibold))
        .foregroundStyle(drawing ? Theme.ink : Color.white)
        .padding(.horizontal, 14)
        .frame(height: 30)
        .background {
          Capsule().fill(
            drawing ? AnyShapeStyle(Color.white.opacity(0.88)) : AnyShapeStyle(Theme.candy))
        }
        .overlay(Capsule().strokeBorder(Theme.crystal.opacity(0.7), lineWidth: 1))
        .shadow(color: Theme.accent.opacity(0.2), radius: 6, y: 2)
      if mode == .framing, showsGestureHint {
        Text("두 손가락으로 가까이·옮기기·기울이기")
          .font(.caption.weight(.medium))
          .foregroundStyle(Theme.ink)
          .padding(.horizontal, 12)
          .padding(.vertical, 5)
          .glassPanel(cornerRadius: 14)
          .transition(.opacity)
      }
    }
    .allowsHitTesting(false)
    .animation(.easeInOut(duration: 0.25), value: line.text)
    .task(id: mode) {
      guard mode == .framing else {
        showsGestureHint = false
        return
      }
      showsGestureHint = true
      try? await Task.sleep(for: .seconds(5))
      withAnimation(.easeOut(duration: 0.6)) { showsGestureHint = false }
    }
  }
}

/// 위쪽 줄 오른쪽: 되돌리기 · 다시 하기 · 레이어 · 브러시 · 색 · 추출 · 더보기.
private struct TopBarTools: View {
  @Bindable var model: EditorModel
  let compact: Bool
  let pickExchangeFolder: () -> Void
  @State private var showingLayers = demoPopover("layers")
  @State private var showingBrushes = demoPopover("brushes") || demoPopover("brushEditor")

  var body: some View {
    HStack(spacing: compact ? 4 : 8) {
      Button("되돌리기", systemImage: "arrow.uturn.backward") { model.undo() }
        .buttonStyle(BubbleButtonStyle())
        .disabled(!model.canUndo)
      Button("다시 하기", systemImage: "arrow.uturn.forward") { model.redo() }
        .buttonStyle(BubbleButtonStyle())
        .disabled(!model.canRedo)
      gap
      Button("레이어", systemImage: "square.3.layers.3d") { showingLayers = true }
        .buttonStyle(BubbleButtonStyle(selected: showingLayers))
        .popover(isPresented: $showingLayers) { LayerPopover(model: model) }
      Button("브러시", systemImage: "paintbrush.pointed") { showingBrushes = true }
        .buttonStyle(BubbleButtonStyle(selected: showingBrushes))
        .popover(isPresented: $showingBrushes) { BrushPopover(model: model) }
      ColorPicker("색", selection: $model.color, supportsOpacity: false)
        .labelsHidden()
        .frame(width: 40, height: 40)
        .background(BubbleFill())
      gap
      exportButton
      Menu {
        Button("화면에 맞추기", systemImage: "arrow.up.left.and.arrow.down.right") {
          model.canvasView?.fit()
        }
        Toggle(isOn: $model.fingerDrawing) {
          Label("손가락으로 그리기", systemImage: "hand.draw")
        }
        Button("교환 폴더 바꾸기…", systemImage: "folder") { pickExchangeFolder() }
      } label: {
        Label("더보기", systemImage: "ellipsis")
          .labelStyle(.iconOnly)
          .font(.system(size: 17, weight: .bold, design: .rounded))
          .foregroundStyle(Theme.ink)
          .frame(width: 40, height: 40)
          .background(BubbleFill())
          .contentShape(Circle())
      }
    }
    .fixedSize()
  }

  private var gap: some View { Color.clear.frame(width: compact ? 2 : 6, height: 1) }

  @ViewBuilder private var exportButton: some View {
    let button = Button {
      Task { await model.export() }
    } label: {
      Label("추출", systemImage: "square.and.arrow.up")
    }
    .disabled(model.isExporting || model.isSwitching)
    .background(ShareSheetAnchor(url: $model.shareURL))
    if compact {
      button.buttonStyle(BubbleButtonStyle(selected: true))
    } else {
      button.buttonStyle(PillButtonStyle(prominent: true))
    }
  }
}
