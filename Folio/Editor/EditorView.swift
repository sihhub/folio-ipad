import FolioCore
import PhotosUI
import SwiftUI

/// 편집 화면의 상태(명세 「화면 구성」). 그리기와, 넣은 그림의 자리를 잡는 놓기(명세 9단계) 둘뿐이다 — 트레이싱 · 모작은
/// 둘 다 그리는 상태다(명세 11단계).
enum EditorMode: Hashable {
  case drawing, placing
}

extension EditorModel {
  var mode: EditorMode { isPlacing ? .placing : .drawing }
}

/// 편집 화면. 왼쪽 위 「‹ 책 이름」으로 책으로 돌아간다(돌아갈 때 저장을 마친다).
struct EditorScreen: View {
  @Bindable var model: EditorModel
  /// 「그림 넣기 ▾ › 참고 스케치에서」가 보이는 지금 책의 참고 그림.
  let references: ReferenceLibraryModel
  let backTitle: String
  let onBack: () async -> Void
  @Environment(\.scenePhase) private var scenePhase
  @State private var picking = false
  @State private var pickingReference = false
  @State private var pickingPhoto = false
  @State private var photoItem: PhotosPickerItem?

  var body: some View {
    GeometryReader { geo in
      // 11인치 세로(820pt)처럼 좁으면 위쪽 줄을 아이콘만으로 줄인다.
      let compact = geo.size.width < 960
      VStack(spacing: 0) {
        topBar(compact: compact)
        // 모작 상태(명세 11단계): 왼쪽 반은 원본 판, 오른쪽 반은 캔버스. 세로 화면에서도 좌우로 나눈다.
        HStack(spacing: 0) {
          if model.study?.isCopying == true {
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
    // 「그림 넣기 ▾ › 파일 앱에서」.
    .fileImporter(isPresented: $picking, allowedContentTypes: [.image]) { result in
      guard case .success(let url) = result else { return }
      Task { await model.insertPicture(fileAt: url) }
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
    .onChange(of: scenePhase) { _, phase in
      if phase != .active { Task { await model.saveInBackground() } }
    }
  }

  /// 위쪽 한 줄: 책으로 돌아가기와 그림 이름 · 가운데 전환 · 도구.
  private func topBar(compact: Bool) -> some View {
    CenteredBarLayout(spacing: compact ? 8 : 12) {
      SketchTitle(model: model, backTitle: backTitle, onBack: onBack)
      // 원본이 있는 그림은 「트레이싱 | 모작」과 그 오른쪽 「보기 ▾」, 그 밖에는 그림 레이어가 있을 때만 세 가지 보기
      // (명세 9단계 「전환 자리」).
      if model.hasModeSwitch {
        HStack(spacing: 8) {
          StudyModeSwitch(model: model, compact: compact)
          if model.pictureViewSwitch == .menu { PictureViewMenu(model: model) }
        }
      } else if model.pictureViewSwitch == .center {
        PictureViewPicker(model: model, compact: compact)
      } else {
        Color.clear.frame(width: 0, height: 0)
      }
      TopBarTools(model: model, compact: compact, insertPicture: insertPicture)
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
      // 그리기가 아닐 때(놓기)는 테두리를 강조색으로 둘러 「지금은 그리지 않는다」를 알린다.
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
      .animation(.spring(response: 0.35, dampingFraction: 0.85), value: mode)
  }

  /// 「그림 넣기 ▾」. 레이어 팝오버가 다 닫힌 뒤에 고르기를 띄운다 — 닫히는 팝오버 위에 띄우면 뜨지 않는 일이 있어서.
  private func insertPicture(_ source: PictureSource) {
    Task {
      try? await Task.sleep(for: .milliseconds(350))
      switch source {
      case .reference: pickingReference = true
      case .photos: pickingPhoto = true
      case .files: picking = true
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

  private var toast: some View {
    // 아래 막대가 떠 있으면 그 위에 띄운다.
    Toast(
      message: $model.message,
      bottomPadding: model.mode == .drawing && !model.showsTraceBar
        ? 24 : EditorLayout.barHeight + EditorLayout.edge * 2)
  }
}

/// 가운데 전환 아래, 펜슬이 지금 하는 일을 한 줄로. 놓기에 들어가면 손동작 안내를 몇 초 더 보인다.
private struct PencilLine: View {
  @Bindable var model: EditorModel
  @State private var showsGestureHint = false

  private var line: (text: String, icon: String) {
    switch model.mode {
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
        // 「보기 ▾」는 작아서, ①이 아닌 보기면 여기에도 적는다.
        + (model.pictureViewSwitch == .menu && model.pictureView != .edited
          ? " · \(model.pictureView.label)" : "")
      return (text, icon)
    }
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
      if mode == .placing, showsGestureHint {
        Text("두 손가락으로 키우고 돌립니다")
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
      guard mode == .placing else {
        showsGestureHint = false
        return
      }
      showsGestureHint = true
      try? await Task.sleep(for: .seconds(5))
      withAnimation(.easeOut(duration: 0.6)) { showsGestureHint = false }
    }
  }
}

/// 위쪽 줄 오른쪽: 되돌리기 · 다시 하기 · 레이어 · 브러시 · 색 · 내보내기 · 더보기.
private struct TopBarTools: View {
  @Bindable var model: EditorModel
  let compact: Bool
  /// 레이어 팝오버의 「그림 넣기 ▾」. 팝오버를 닫은 뒤 편집 화면이 고르기를 띄운다.
  let insertPicture: (PictureSource) -> Void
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
      Label("내보내기", systemImage: "square.and.arrow.up")
    }
    .disabled(model.isExporting || model.isSwitching || model.isPlacing)
    .background(ShareSheetAnchor(urls: $model.shareFiles))
    if compact {
      button.buttonStyle(IconButtonStyle(selected: true))
    } else {
      button.buttonStyle(PillButtonStyle(prominent: true))
    }
  }
}
