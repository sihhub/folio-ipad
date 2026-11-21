import SwiftUI

@main
struct FolioApp: App {
  var body: some Scene {
    WindowGroup {
      RootView()
        // 그림이 돋보이는 어두운 갤러리 색감 하나로 둔다(명세 「화면 구성」의 색). 시스템 창·메뉴도 어둡게 맞춘다.
        .preferredColorScheme(.dark)
    }
  }
}

/// 서재 → 책 → 편집 화면.
struct RootView: View {
  @State private var app = AppModel()
  @Environment(\.scenePhase) private var scenePhase
  /// 「이 장소의 물건」 창에서 고른 일 — 창이 다 닫힌 뒤에 한다. 창이 열린 채로 화면이 편집으로 바뀌지 않게.
  @State private var placeAction: (window: PlaceWindow, action: PlaceAction)?

  var body: some View {
    ZStack {
      Theme.background.ignoresSafeArea()
      if let failure = app.failure {
        Text(failure).foregroundStyle(Theme.text).padding()
      } else if !app.isReady {
        ProgressView()
      } else {
        switch app.route {
        case .library:
          LibraryView(app: app)
            .transition(.opacity)
        case .book:
          BookView(app: app)
            .transition(.opacity)
        case .editor:
          if let editor = app.editor {
            EditorScreen(
              model: editor, references: app.references, backTitle: app.editorBackTitle,
              onBack: { await app.closeEditor() },
              places: PlaceLinks(
                showPlaces: { app.showsPlaces = true },
                showPlacedObjects: {
                  guard let id = editor.world?.id else { return }
                  Task { await app.showPlacedObjects(id, from: .editor) }
                })
            )
            .transition(.opacity.combined(with: .scale(scale: 0.985)))
          }
        }
      }
    }
    // 물건과 미술 설정을 잇는 창(명세 8단계 「놓이는 곳」). 책과 편집 화면 어디서나 뜬다.
    .sheet(
      item: $app.placeWindow,
      onDismiss: {
        guard let (window, action) = placeAction else { return }
        placeAction = nil
        Task { await perform(action, from: window) }
      }
    ) { window in
      PlacedObjectsSheet(app: app, window: window) { action in
        placeAction = (window, action)
        app.placeWindow = nil
      }
    }
    .sheet(isPresented: $app.showsPlaces) {
      if let editor = app.editor { PlacesSheet(app: app, editor: editor) }
    }
    .tint(Theme.text)
    .overlay(alignment: .bottom) {
      // 편집 화면은 제 알림을 아래 막대 위에 따로 띄운다.
      if !app.isEditing { Toast(message: $app.message) }
    }
    .animation(.easeInOut(duration: 0.28), value: app.route)
    .task {
      await app.start()
      #if DEBUG
        await runDemo(app)
      #endif
    }
    // 명세 6단계: 다른 앱의 「Folio로 열기」와, 앱이 앞으로 올 때 「가져오기」 폴더에 들어와 있는 그림.
    .onOpenURL { url in
      Task { await app.importOpened(url) }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { Task { await app.importIncoming() } }
      // 메모는 쓰는 동안 저장을 잠시 모은다 — 앱을 떠나기 전에 써 둔다.
      if phase == .background { Task { await app.story.flush() } }
    }
  }

  private func perform(_ action: PlaceAction, from window: PlaceWindow) async {
    switch action {
    case .open(let ref):
      await app.open(ref, returnTo: window)
    case .create(let name, let category, let size):
      if let error = await app.createObject(
        named: name, category: category, size: size, from: window)
      {
        app.notify(error)
      }
    }
  }
}

/// 아래에 몇 초 떴다 사라지는 알림.
struct Toast: View {
  @Binding var message: String?
  var bottomPadding: CGFloat = 24

  var body: some View {
    if let message {
      Text(message)
        .font(.callout.weight(.medium))
        .foregroundStyle(Theme.text)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .floatingPanel(cornerRadius: 18)
        .padding(.horizontal, 24)
        .padding(.bottom, bottomPadding)
        .task(id: message) {
          try? await Task.sleep(for: .seconds(4))
          if self.message == message { self.message = nil }
        }
    }
  }
}

/// 위쪽 한 줄 배치: 가운데 것을 화면 가운데에 두고, 오른쪽과 겹치면 그만큼 왼쪽으로 민다. 왼쪽 것은 남은 자리에서 줄어든다.
struct CenteredBarLayout: Layout {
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
