import FolioCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// 책 안 「참고」 탭(명세 6단계 「참고 보드」): 담은 그림이 다른 탭처럼 엇갈린 카드로 쌓인다.
/// 끌어다 놓기는 보드 어디서나 되고, 붙여넣기는 위쪽 줄의 붙여넣기 단추로 한다(시스템 단추라 붙여넣기 허락을 묻지 않는다).
struct ReferenceBoardView: View {
  @Bindable var app: AppModel
  @State private var photoItems: [PhotosPickerItem] = []
  @State private var renaming: ReferenceImage?
  @State private var renameText = ""
  @State private var deleting: ReferenceImage?
  @State private var viewing: ReferenceViewerModel?
  @State private var pendingStart: ReferenceStartRequest?
  @State private var dropTargeted = false

  private var board: ReferenceBoardModel { app.references }

  var body: some View {
    dialogs(sources(gallery))
      .fullScreenCover(
        item: $viewing,
        onDismiss: {
          // 보기 화면이 다 닫힌 뒤에 새 스케치를 연다 — 덮개가 열린 채로 화면이 편집으로 바뀌지 않게.
          guard let request = pendingStart else { return }
          pendingStart = nil
          Task { if let error = await app.startSketch(request) { app.message = error } }
        }
      ) { viewer in
        ReferenceViewer(
          app: app, model: viewer,
          onClose: { viewing = nil },
          onStart: { request in
            pendingStart = request
            viewing = nil
          })
      }
  }

  private var gallery: some View {
    GeometryReader { geo in
      ScrollView {
        if board.images.isEmpty {
          empty
            .frame(width: geo.size.width)
            .padding(.top, geo.size.height * 0.2)
        } else {
          cards(width: geo.size.width)
        }
      }
      .scrollIndicators(.hidden)
    }
    .overlay {
      if dropTargeted {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
          .strokeBorder(
            Color.white.opacity(0.7), style: SwiftUI.StrokeStyle(lineWidth: 2, dash: [8, 6])
          )
          .padding(12)
          .allowsHitTesting(false)
      }
      if board.isAdding {
        ProgressView("담는 중…")
          .padding(20)
          .floatingPanel(cornerRadius: 16)
      }
    }
  }

  private func cards(width: CGFloat) -> some View {
    let columns = max(2, Int((width - 48 + 20) / 230))
    let images: [ReferenceImage] = board.images
    return MasonryLayout(columns: columns, spacing: 20) {
      ForEach(images) { image in
        cardView(image)
      }
    }
    .padding(.horizontal, 24)
    .padding(.top, 12)
    .padding(.bottom, 40)
  }

  /// 담는 길: 끌어다 놓기 · 사진 · 파일.
  private func sources(_ content: some View) -> some View {
    content
      .onDrop(of: [.image], isTargeted: $dropTargeted) { providers in
        add { await board.add(providers: providers) }
        return true
      }
      .photosPicker(
        isPresented: Binding(get: { board.pickingPhotos }, set: { board.pickingPhotos = $0 }),
        selection: $photoItems, maxSelectionCount: nil, matching: .images
      )
      .onChange(of: photoItems) {
        let items = photoItems
        guard !items.isEmpty else { return }
        photoItems = []
        add { await board.add(photos: items) }
      }
      .fileImporter(
        isPresented: Binding(get: { board.pickingFiles }, set: { board.pickingFiles = $0 }),
        allowedContentTypes: [.image], allowsMultipleSelection: true
      ) { result in
        guard case .success(let urls) = result, !urls.isEmpty else { return }
        add { await board.add(files: urls) }
      }
  }

  private func dialogs(_ content: some View) -> some View {
    content
      .alert(
        "참고 그림 이름",
        isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
      ) {
        TextField("이름", text: $renameText)
        Button("바꾸기") {
          guard let image = renaming else { return }
          let name = renameText
          Task { if let error = await board.rename(image, to: name) { app.message = error } }
        }
        Button("취소", role: .cancel) {}
      }
      .alert(
        "「\(deleting?.name ?? "")」을 지울까요?",
        isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
      ) {
        Button("삭제", role: .destructive) {
          guard let image = deleting else { return }
          Task { if let error = await board.delete(image) { app.message = error } }
        }
        Button("취소", role: .cancel) {}
      } message: {
        Text("이 책의 참고 보드에서 지워지고 되돌릴 수 없습니다. 이 그림으로 시작한 스케치는 그대로 남습니다.")
      }
  }

  private func add(_ work: @escaping () async -> String?) {
    Task { if let text = await work() { app.message = text } }
  }

  private func cardView(_ image: ReferenceImage) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      Color.clear
        .aspectRatio(image.aspect, contentMode: .fit)
        .overlay {
          if let thumbnail = board.thumbnail(image.id) {
            Image(uiImage: thumbnail).resizable().scaledToFill()
          } else {
            Theme.surface
          }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
      Text(image.name).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
    }
    .contentShape(Rectangle())
    .onTapGesture { open(image) }
    .contextMenu {
      Button("이름 바꾸기", systemImage: "pencil") {
        renameText = image.name
        renaming = image
      }
      Button("삭제", systemImage: "trash", role: .destructive) { deleting = image }
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { open(image) }
  }

  private func open(_ image: ReferenceImage) {
    guard let bookID = board.bookID else { return }
    viewing = ReferenceViewerModel(
      image: image, bookID: bookID, store: board.store, placeholder: board.thumbnail(image.id))
  }

  private var empty: some View {
    VStack(spacing: 12) {
      Text("아직 참고 그림이 없습니다").font(.headline).foregroundStyle(Theme.text)
      Text(
        "그리기 전에 볼 그림을 이 책에 모읍니다. 사진·파일에서 고르거나, 붙여넣거나, 끌어다 놓으세요.\n파일 앱의 「Folio › 가져오기」 폴더에 넣은 그림은 다음에 앱을 열 때 마지막으로 연 책으로 들어옵니다."
      )
      .font(.subheadline).foregroundStyle(Theme.secondaryText)
      .multilineTextAlignment(.center)
      HStack(spacing: 10) {
        Button("사진에서 고르기", systemImage: "photo.on.rectangle") { board.pickingPhotos = true }
          .buttonStyle(PillButtonStyle(prominent: true))
        Button("파일에서 고르기", systemImage: "folder") { board.pickingFiles = true }
          .buttonStyle(PillButtonStyle())
      }
      .padding(.top, 8)
    }
    .padding(.horizontal, 40)
  }
}

/// 책 위쪽 줄 오른쪽, 참고 탭의 「담기」 메뉴와 붙여넣기 단추.
struct ReferenceAddMenu: View {
  @Bindable var app: AppModel

  var body: some View {
    HStack(spacing: 8) {
      PasteButton(supportedContentTypes: [.image]) { providers in
        Task { @MainActor in
          if let text = await app.references.add(providers: providers) { app.message = text }
        }
      }
      .labelStyle(.iconOnly)
      .buttonBorderShape(.capsule)
      .tint(Theme.raised)
      Menu {
        Button("사진에서 고르기", systemImage: "photo.on.rectangle") {
          app.references.pickingPhotos = true
        }
        Button("파일에서 고르기", systemImage: "folder") { app.references.pickingFiles = true }
      } label: {
        Label("담기", systemImage: "plus")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(Color.black)
          .padding(.horizontal, 16)
          .frame(height: 36)
          .background(Capsule().fill(Color.white))
          .contentShape(Capsule())
      }
    }
    .fixedSize()
  }
}
