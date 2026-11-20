import FolioCore
import SwiftUI

/// 편집 화면의 상태(명세 「화면 구성」). 설정화는 그리기 | 비율, 장면·미술 설정은 구도 | 그리기, 메카·소품 설정은 그리기만.
/// 상태마다 펜슬이 하는 일과 보이는 조절이 다르다.
enum EditorMode: Hashable {
  /// `perspective`: 세계관 스케치의 원근 격자 고치기(명세 5단계 「원근 격자」).
  case drawing, proportions, framing, perspective
}

extension EditorModel {
  var mode: EditorMode {
    if isScene { return isFramingScene ? .framing : .drawing }
    if isWorld {
      if isFramingWorld { return .framing }
      return isEditingPerspective ? .perspective : .drawing
    }
    return editsProportions ? .proportions : .drawing
  }
}

/// 편집 화면. 왼쪽 위 「‹ 책 이름」으로 책으로 돌아간다(돌아갈 때 저장을 마친다).
struct EditorScreen: View {
  @Bindable var model: EditorModel
  let backTitle: String
  let onBack: () async -> Void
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
    .background(Theme.background)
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
        guard let heads = pendingHeads else { return }
        if model.isScene { model.setSceneHeads(heads) } else { model.setHeads(heads) }
      }
      Button("취소", role: .cancel) {}
    } message: {
      Text("등신을 바꾸면 그 등신의 기본 비율로 다시 깝니다. 비율은 되돌리기로 돌아오지 않습니다.")
    }
    .alert("구도를 다시 잡을까요?", isPresented: $confirmingReframe) {
      Button("구도 다시 잡기", role: .destructive) { reframe() }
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

  /// 위쪽 한 줄: 책으로 돌아가기와 스케치 이름 · 상태 전환(가운데) · 도구.
  private func topBar(compact: Bool) -> some View {
    CenteredBarLayout(spacing: compact ? 8 : 12) {
      SketchTitle(model: model, backTitle: backTitle, onBack: onBack)
      // 메카·소품 설정은 상태 전환 없이 그리기만 한다(명세 「화면 구성」). 가운데 자리는 비워 둔다.
      if model.isDesign {
        Color.clear.frame(width: 0, height: 0)
      } else {
        ModeSwitch(model: model, compact: compact, requestFraming: requestFraming)
      }
      TopBarTools(model: model, compact: compact) { pick(.exchangeFolder) }
    }
    .padding(.horizontal, EditorLayout.edge)
    .padding(.vertical, 8)
    .background {
      Theme.background
        .overlay(alignment: .bottom) { Theme.hairline.frame(height: 1) }
        .ignoresSafeArea(edges: .top)
    }
  }

  private var canvasArea: some View {
    let mode = model.mode
    return CanvasView(model: model)
      // 세계관 스케치의 구도 상태는 캔버스 대신 3D 세계를 보인다(명세 5단계).
      .overlay {
        if let framing = model.worldFraming, model.isFramingWorld {
          WorldFramingView(
            model: framing, insets: EditorLayout.canvasInsets,
            overlay: model.world.map { worldGuide($0).strokes } ?? []
          )
          .id(ObjectIdentifier(framing))
        }
      }
      // 원근 격자를 고치는 동안은 캔버스 위 손동작이 지평선·소실점을 끈다(그리지 않는다).
      .overlay {
        if mode == .perspective { PerspectiveHandles(model: model) }
      }
      // 그리기가 아닐 때는 테두리를 강조색으로 둘러 「지금은 그리지 않는다」를 알린다.
      .overlay {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
          .strokeBorder(Theme.signal.opacity(0.85), lineWidth: 3)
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
            if model.isWorld {
              WorldFramingBar(model: model)
            } else {
              FramingBar(model: model, requestHeads: requestHeads)
            }
          case .proportions:
            ProportionBar(model: model, requestHeads: requestHeads) { pick(.proportions) }
          case .perspective:
            PerspectiveBar(model: model)
          case .drawing:
            EmptyView()
          }
        }
        .padding(.bottom, EditorLayout.edge)
        .transition(.move(edge: .bottom).combined(with: .opacity))
      }
      .overlay(alignment: .bottomTrailing) {
        if mode == .drawing, model.canEditPerspective {
          PerspectiveEntry(model: model)
            .padding(.trailing, EditorLayout.edge + 8)
            .padding(.bottom, EditorLayout.edge + 8)
            .transition(.opacity)
        }
      }
      .animation(.spring(response: 0.35, dampingFraction: 0.85), value: mode)
  }

  private func pick(_ target: PickTarget) {
    pickTarget = target
    picking = true
  }

  /// 설정화의 등신 ▾와 장면의 몸 ▾가 함께 쓴다 — 고친 비율을 버리게 되면 먼저 묻는다.
  private func requestHeads(_ heads: Double) {
    if let scene = model.scene {
      guard heads != scene.proportions.heads else { return }
      if model.sceneHeadsChangeDiscardsEdits {
        pendingHeads = heads
      } else {
        model.setSceneHeads(heads)
      }
      return
    }
    guard heads != model.character.heads else { return }
    if model.headsChangeDiscardsEdits {
      pendingHeads = heads
    } else {
      model.setHeads(heads)
    }
  }

  /// 장면·세계관에서 그리기 → 구도. 그린 그림은 움직이지 않으므로, 그림이 있으면 먼저 묻는다.
  private func requestFraming() {
    if model.sceneHasDrawing() {
      confirmingReframe = true
    } else {
      reframe()
    }
  }

  private func reframe() {
    if model.isWorld { model.reframeWorld() } else { model.reframeScene() }
  }

  private var toast: some View {
    // 아래 막대가 떠 있으면 그 위에 띄운다.
    Toast(
      message: $model.message,
      bottomPadding: model.mode == .drawing ? 24 : EditorLayout.barHeight + EditorLayout.edge * 2)
  }
}

/// 상태 전환 하나. 설정화는 「그리기 | 비율」, 장면·세계관은 「구도 | 그리기」.
private struct ModeSwitch: View {
  @Bindable var model: EditorModel
  let compact: Bool
  let requestFraming: () -> Void
  @Namespace private var selection

  private var options: [(mode: EditorMode, title: String, icon: String)] {
    model.isScene || model.isWorld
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
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(selected ? Color.black : Theme.secondaryText)
          .padding(.horizontal, compact ? 14 : 18)
          .frame(height: 32)
          .background {
            if selected {
              Capsule().fill(Color.white)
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
    .background(Capsule().fill(Theme.raised))
    .animation(.spring(response: 0.3, dampingFraction: 0.85), value: current)
  }

  private func choose(_ mode: EditorMode) {
    guard mode != model.mode else { return }
    // 원근 격자를 고치다 상태를 바꾸면 고치기를 먼저 마친다.
    if model.isEditingPerspective { model.setEditingPerspective(false) }
    guard mode != model.mode else { return }
    switch mode {
    case .drawing:
      if model.isScene {
        model.startDrawingScene()
      } else if model.isWorld {
        model.startDrawingWorld()
      } else {
        model.setEditingProportions(false)
      }
    case .proportions:
      model.setEditingProportions(true)
    case .framing:
      requestFraming()
    case .perspective:
      model.setEditingPerspective(true)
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
    case .perspective:
      return ("지평선·소실점을 끌어 옮깁니다", "perspective")
    case .framing:
      if let framing = model.worldFraming, model.isWorld {
        return (framing.navigation.line, framing.navigation.icon)
      }
      return ("끌어서 카메라를 돌립니다", "rotate.3d")
    case .drawing:
      let erasing = model.tool == .eraser
      let who = model.fingerDrawing ? "펜슬·손가락으로" : "펜슬로"
      let text =
        "\(who) \(erasing ? "지웁니다" : "그립니다")"
        + (model.isScene || model.world?.blockWorld != nil ? " · 카메라 고정" : "")
      return (text, erasing ? "eraser" : "pencil.tip")
    }
  }

  private var gestureHint: String {
    if let framing = model.worldFraming, model.isWorld { return framing.navigation.gestureHint }
    return "두 손가락으로 가까이·옮기기·기울이기"
  }

  var body: some View {
    let mode = model.mode
    let drawing = mode == .drawing
    VStack(spacing: 6) {
      Label(line.text, systemImage: line.icon)
        .font(.footnote.weight(.medium))
        .foregroundStyle(drawing ? Theme.text : Color.black)
        .padding(.horizontal, 14)
        .frame(height: 30)
        .background(Capsule().fill(drawing ? Theme.surface.opacity(0.92) : Theme.signal))
        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
      if mode == .framing, showsGestureHint {
        Text(gestureHint)
          .font(.caption.weight(.medium))
          .foregroundStyle(Theme.text)
          .padding(.horizontal, 12)
          .padding(.vertical, 5)
          .floatingPanel(cornerRadius: 14)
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
        .buttonStyle(IconButtonStyle())
        .disabled(!model.canUndo)
      Button("다시 하기", systemImage: "arrow.uturn.forward") { model.redo() }
        .buttonStyle(IconButtonStyle())
        .disabled(!model.canRedo)
      gap
      Button("레이어", systemImage: "square.3.layers.3d") { showingLayers = true }
        .buttonStyle(IconButtonStyle(selected: showingLayers))
        .popover(isPresented: $showingLayers) { LayerPopover(model: model) }
      Button("브러시", systemImage: "paintbrush.pointed") { showingBrushes = true }
        .buttonStyle(IconButtonStyle(selected: showingBrushes))
        .popover(isPresented: $showingBrushes) { BrushPopover(model: model) }
      ColorPicker("색", selection: $model.color, supportsOpacity: false)
        .labelsHidden()
        .frame(width: 40, height: 40)
      gap
      exportButton
      Menu {
        Button("화면에 맞추기", systemImage: "arrow.up.left.and.arrow.down.right") {
          model.canvasView?.fit()
        }
        Toggle(isOn: $model.fingerDrawing) {
          Label("손가락으로 그리기", systemImage: "hand.draw")
        }
        if let design = model.design {
          // 기초선만 다시 깐다 — 그린 그림은 그대로다(명세 8단계).
          Picker(
            selection: Binding(get: { design.size }, set: { model.setDesignSize($0) })
          ) {
            ForEach(DesignSize.options, id: \.self) { Text(DesignSize.label($0)).tag($0) }
          } label: {
            Label("크기 바꾸기", systemImage: "ruler")
          }
          .pickerStyle(.menu)
        }
        Button("교환 폴더 바꾸기…", systemImage: "folder") { pickExchangeFolder() }
      } label: {
        Label("더보기", systemImage: "ellipsis")
          .labelStyle(.iconOnly)
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(Theme.text)
          .frame(width: 40, height: 40)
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
    .background(ShareSheetAnchor(urls: $model.shareFiles))
    if compact {
      button.buttonStyle(IconButtonStyle(selected: true))
    } else {
      button.buttonStyle(PillButtonStyle(prominent: true))
    }
  }
}
