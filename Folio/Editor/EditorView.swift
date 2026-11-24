import FolioCore
import PhotosUI
import SwiftUI

/// 편집 화면의 상태(명세 「화면 구성」). 설정화는 그리기 | 비율, 장면·미술 설정은 구도 | 그리기, 물건 설정은 그리기만.
/// 상태마다 펜슬이 하는 일과 보이는 조절이 다르다.
enum EditorMode: Hashable {
  /// `perspective`: 세계관 스케치의 원근 격자 고치기(명세 5단계 「원근 격자」).
  /// `placing`: 넣은 그림의 자리를 잡는 동안(명세 9단계 「놓기」) — 어느 문서든 그 동안만.
  case drawing, proportions, framing, perspective, placing
}

extension EditorModel {
  var mode: EditorMode {
    if isPlacing { return .placing }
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
  /// 「그림 넣기 ▾ › 참고 스케치에서」가 보이는 지금 책의 참고 그림.
  let references: ReferenceLibraryModel
  let backTitle: String
  let onBack: () async -> Void
  /// 물건과 미술 설정을 잇는 「⋯」 항목(명세 8단계 「놓이는 곳」). 창은 앱이 띄운다.
  var places = PlaceLinks()
  @Environment(\.scenePhase) private var scenePhase
  /// 파일 고르기는 한 곳에서만 띄운다 — 한 화면에 여러 개를 달면 SwiftUI가 하나만 띄우는 일이 있어서.
  @State private var picking = false
  /// 고르기가 닫힌 뒤에 결과가 오므로 `picking`과 따로 둔다.
  @State private var pickTarget = PickTarget.exchangeFolder
  @State private var importError: String?
  /// 고친 비율을 버리게 되는 등신 바꾸기 — 확인을 받을 때까지 들고 있는다.
  @State private var pendingHeads: Double?
  @State private var confirmingReframe = false
  @State private var pickingReference = false
  @State private var pickingPhoto = false
  @State private var photoItem: PhotosPickerItem?

  private enum PickTarget {
    /// `picture`: 「그림 넣기 ▾ › 파일 앱에서」.
    case exchangeFolder, proportions, picture

    var contentTypes: [UTType] {
      switch self {
      case .proportions: [.json]
      case .exchangeFolder: [.folder]
      case .picture: [.image]
      }
    }
  }

  var body: some View {
    GeometryReader { geo in
      // 11인치 세로(820pt)처럼 좁으면 위쪽 줄을 아이콘만으로 줄인다.
      let compact = geo.size.width < 960
      VStack(spacing: 0) {
        topBar(compact: compact)
        // 모작 상태(명세 11단계): 왼쪽 반은 원본 판, 오른쪽 반은 캔버스. 세로 화면에서도 좌우로 나눈다.
        HStack(spacing: 0) {
          if model.studyMode == .copy {
            StudyOriginalPanel(model: model)
              .frame(width: (geo.size.width / 2).rounded(.down))
              .overlay(alignment: .trailing) { Theme.hairline.frame(width: 1) }
          }
          canvasArea
        }
      }
    }
    .background(Theme.background)
    .overlay(alignment: .bottom) { toast }
    .fileImporter(isPresented: $picking, allowedContentTypes: pickTarget.contentTypes) { result in
      guard case .success(let url) = result else { return }
      switch pickTarget {
      case .proportions: importError = model.importProportions(from: url)
      case .exchangeFolder: Task { await model.setExchangeFolder(url) }
      case .picture: Task { await model.insertPicture(fileAt: url) }
      }
    }
    .photosPicker(isPresented: $pickingPhoto, selection: $photoItem, matching: .images)
    .onChange(of: photoItem) {
      guard let item = photoItem else { return }
      photoItem = nil
      Task {
        guard let data = try? await item.loadTransferable(type: Data.self) else {
          model.message = "사진을 읽지 못했습니다"
          return
        }
        await model.insertPicture(data: data, name: "사진")
      }
    }
    .sheet(isPresented: $pickingReference) {
      ReferencePickSheet(library: references, kind: model.referenceKind) { image in
        insertReference(image)
      }
    }
    // 다른 상태로 가면 두른 올가미는 사라진다 — 막대가 없는 상태에 보이지 않는 올가미가 남지 않게.
    .onChange(of: model.mode) {
      if model.mode != .drawing { model.cancelLasso() }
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
      // 물건 설정과 따라 그리기 문서는 상태 전환 없이 그리기만 한다(명세 「화면 구성」). 그림 레이어가 있으면 그 자리에
      // 세 가지 보기를, 상태 전환이 있으면 그 오른쪽에 「보기 ▾」를 둔다(명세 9단계 「전환 자리」).
      if model.hasModeSwitch {
        HStack(spacing: 8) {
          if model.isStudy {
            StudyModeSwitch(model: model, compact: compact)
          } else {
            ModeSwitch(model: model, compact: compact, requestFraming: requestFraming)
          }
          if model.pictureViewSwitch == .menu { PictureViewMenu(model: model) }
        }
      } else if model.pictureViewSwitch == .center {
        PictureViewPicker(model: model, compact: compact)
      } else {
        Color.clear.frame(width: 0, height: 0)
      }
      TopBarTools(
        model: model, compact: compact, pickExchangeFolder: { pick(.exchangeFolder) },
        insertPicture: insertPicture, places: places)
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
          case .placing:
            PlacementBar(model: model)
          case .drawing:
            if model.showsTraceBar { StudyTraceBar(model: model) }
          }
        }
        .padding(.bottom, EditorLayout.edge)
        .transition(.move(edge: .bottom).combined(with: .opacity))
      }
      // 닫힌 올가미 옆의 작은 막대(명세 9·10단계).
      .overlay {
        if mode == .drawing, model.lasso != nil, let frame = model.lassoFrame {
          GeometryReader { geo in
            LassoBar(model: model, frame: frame, area: geo.size)
          }
          .transition(.opacity)
        }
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

  /// 「그림 넣기 ▾」. 레이어 팝오버가 다 닫힌 뒤에 고르기를 띄운다 — 닫히는 팝오버 위에 띄우면 뜨지 않는 일이 있어서.
  private func insertPicture(_ source: PictureSource) {
    Task {
      try? await Task.sleep(for: .milliseconds(350))
      switch source {
      case .reference: pickingReference = true
      case .photos: pickingPhoto = true
      case .files: pick(.picture)
      case .paste: await model.pastePicture()
      }
    }
  }

  /// 「참고 스케치에서」 고른 그림 — 원본 그림 전체를 넣는다.
  private func insertReference(_ image: ReferenceImage) {
    Task {
      guard let bookID = references.bookID,
        let url = await references.store.originalURL(bookID: bookID, id: image.id)
      else {
        model.message = "참고 그림 파일을 찾지 못했습니다"
        return
      }
      await model.insertPicture(fileAt: url, name: image.name)
    }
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
      bottomPadding: model.mode == .drawing && !model.showsTraceBar
        ? 24 : EditorLayout.barHeight + EditorLayout.edge * 2)
  }
}

/// 상태 전환 하나. 설정화는 「그리기 | 비율」, 장면·세계관은 「구도 | 그리기」. 놓기 동안은 흐리게 두고 누르지 못한다.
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
    .opacity(model.isPlacing ? 0.35 : 1)
    .disabled(model.isPlacing)
    .animation(.spring(response: 0.3, dampingFraction: 0.85), value: current)
  }

  private func choose(_ mode: EditorMode) {
    guard mode != model.mode, !model.isPlacing else { return }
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
    case .placing:
      break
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
    case .placing:
      return ("그림을 끌어 자리를 잡습니다", "arrow.up.and.down.and.arrow.left.and.right")
    case .drawing:
      let who = model.fingerDrawing ? "펜슬·손가락으로" : "펜슬로"
      let (action, icon) =
        switch model.tool {
        case .brush: ("그립니다", "pencil.tip")
        case .eraser: ("지웁니다", "eraser")
        case .lasso: ("올가미를 두릅니다", "lasso")
        }
      let text =
        "\(who) \(action)"
        + (model.drawsOverFixedCamera ? " · 카메라 고정" : "")
        // 「보기 ▾」는 작아서, ①이 아닌 보기면 여기에도 적는다.
        + (model.pictureViewSwitch == .menu && model.pictureView != .edited
          ? " · \(model.pictureView.label)" : "")
      return (text, icon)
    }
  }

  private var gestureHint: String {
    if model.isPlacing { return "두 손가락으로 키우고 돌립니다" }
    if let framing = model.worldFraming, model.isWorld { return framing.navigation.gestureHint }
    return "두 손가락으로 가까이·옮기기·기울이기"
  }

  var body: some View {
    let mode = model.mode
    let drawing = mode == .drawing
    VStack(spacing: 6) {
      HStack(spacing: 8) {
        Label(line.text, systemImage: line.icon)
          .font(.footnote.weight(.medium))
          .foregroundStyle(drawing ? Theme.text : Color.black)
          .padding(.horizontal, 14)
          .frame(height: 30)
          .background(Capsule().fill(drawing ? Theme.surface.opacity(0.92) : Theme.signal))
          .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
          .allowsHitTesting(false)
        // 칠할 영역이 있는 동안(명세 10단계): 「영역 안에만 그립니다」와 「풀기」. 이 단추만 눌린다.
        if drawing, model.paintRegion != nil {
          HStack(spacing: 8) {
            Label("영역 안에만 그립니다", systemImage: "square.dashed")
              .font(.footnote.weight(.medium))
              .foregroundStyle(Theme.text)
            Button("풀기") { model.releaseRegion() }
              .font(.footnote.weight(.semibold))
              .foregroundStyle(Color.black)
              .padding(.horizontal, 12)
              .frame(height: 24)
              .background(Capsule().fill(Color.white))
              .contentShape(Capsule())
              .buttonStyle(.plain)
          }
          .padding(.leading, 14)
          .padding(.trailing, 3)
          .frame(height: 30)
          .background(Capsule().fill(Theme.surface.opacity(0.92)))
          .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
          .transition(.opacity)
        }
      }
      if mode == .framing || mode == .placing, showsGestureHint {
        Text(gestureHint)
          .font(.caption.weight(.medium))
          .foregroundStyle(Theme.text)
          .padding(.horizontal, 12)
          .padding(.vertical, 5)
          .floatingPanel(cornerRadius: 14)
          .transition(.opacity)
          .allowsHitTesting(false)
      }
    }
    .animation(.easeInOut(duration: 0.25), value: line.text)
    .animation(.easeInOut(duration: 0.25), value: model.paintRegion != nil)
    .task(id: mode) {
      guard mode == .framing || mode == .placing else {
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
  /// 레이어 팝오버의 「그림 넣기 ▾」. 팝오버를 닫은 뒤 편집 화면이 고르기를 띄운다.
  let insertPicture: (PictureSource) -> Void
  let places: PlaceLinks
  @State private var showingLayers = demoPopover("layers")
  @State private var showingBrushes = demoPopover("brushes") || demoPopover("brushEditor")

  var body: some View {
    // 놓는 동안 되돌리면 놓을 자리(지금 레이어 위)가 바뀌어 헷갈리므로, 놓기를 마치거나 취소한 뒤에 되돌린다.
    let placing = model.isPlacing
    HStack(spacing: compact ? 4 : 8) {
      Button("되돌리기", systemImage: "arrow.uturn.backward") { model.undo() }
        .buttonStyle(IconButtonStyle())
        .disabled(!model.canUndo || placing)
      Button("다시 하기", systemImage: "arrow.uturn.forward") { model.redo() }
        .buttonStyle(IconButtonStyle())
        .disabled(!model.canRedo || placing)
      gap
      Button("레이어", systemImage: "square.3.layers.3d") { showingLayers = true }
        .buttonStyle(IconButtonStyle(selected: showingLayers))
        .popover(isPresented: $showingLayers) {
          LayerPopover(model: model) { source in
            showingLayers = false
            insertPicture(source)
          }
        }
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
        // 펜슬을 떼지 않고 멈추면 반듯한 모양으로 바꾼다(명세 10단계).
        Toggle(isOn: $model.shapeSnapping) {
          Label("모양 그리기", systemImage: "square.on.circle")
        }
        if let design = model.design {
          Picker(
            selection: Binding(get: { design.category }, set: { model.setDesignCategory($0) })
          ) {
            ForEach(ObjectCategory.allCases) { Text($0.label).tag($0) }
          } label: {
            Label("분류 바꾸기", systemImage: "square.grid.2x2")
          }
          .pickerStyle(.menu)
          // 기초선만 다시 깐다 — 그린 그림은 그대로다(명세 8단계).
          Picker(
            selection: Binding(get: { design.size }, set: { model.setDesignSize($0) })
          ) {
            ForEach(DesignSize.options, id: \.self) { Text(DesignSize.label($0)).tag($0) }
          } label: {
            Label("크기 바꾸기", systemImage: "ruler")
          }
          .pickerStyle(.menu)
          Button("놓이는 곳…", systemImage: "mappin.and.ellipse") { places.showPlaces() }
        }
        if model.isWorld {
          Button("이 장소의 물건", systemImage: "shippingbox") { places.showPlacedObjects() }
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
