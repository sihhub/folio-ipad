import FolioCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// 탭마다의 「참고 스케치」(명세 6단계): 그 탭의 가이드 선이 이미 그려진 실제 그림 카드의 엇갈린 갤러리.
/// - 캐릭터: 그림 속 사람 하나가 카드 하나. 가장 가까운 포즈의 분류별로 놓고, 위쪽 「포즈 ▾」로 한 포즈만 걸러 본다.
/// - 미술·장면: 그림 전체가 카드 하나. 담은 순서로 놓는다.
/// - 메카·소품: 그림 전체가 카드 하나, 선은 긋지 않는다(아직 읽지 않는다). 카드 아래는 그림 이름.
/// 끌어다 놓기는 어디서나 되고 지금 탭으로 들어간다. 카드를 길게 눌러 이름 바꾸기 · 옮기기 · 삭제.
struct ReferenceSketchesView: View {
  @Bindable var app: AppModel
  let kind: ReferenceKind
  @State private var photoItems: [PhotosPickerItem] = []
  @State private var renaming: ReferenceImage?
  @State private var renameText = ""
  @State private var deleting: ReferenceImage?
  @State private var viewing: ReferenceViewerModel?
  @State private var pendingAction: ReferenceAction?
  @State private var dropTargeted = false
  @State private var filter = demoPoseFilter()

  private var library: ReferenceLibraryModel { app.references }

  var body: some View {
    dialogs(sources(content))
      .onAppear { library.startReading(prioritizing: kind) }
      .fullScreenCover(
        item: $viewing,
        onDismiss: {
          // 보기 화면이 다 닫힌 뒤에 새 스케치·캐릭터를 연다 — 덮개가 열린 채로 화면이 편집으로 바뀌지 않게.
          guard let action = pendingAction else { return }
          pendingAction = nil
          Task { if let error = await app.perform(action) { app.message = error } }
        }
      ) { viewer in
        ReferenceViewer(
          app: app, model: viewer,
          onClose: { close(viewer) },
          onAction: { action in
            pendingAction = action
            close(viewer)
          })
      }
  }

  private var content: some View {
    VStack(spacing: 0) {
      header
      GeometryReader { geo in
        ScrollView {
          // 캐릭터 카드는 사람 하나라 작아도 몸이 읽힌다: 11인치 세로에서 네 줄, 13인치 가로에서 여섯 줄.
          // 미술·메카·소품·장면은 그림 전체라 다른 탭의 스케치 카드와 같은 폭.
          let width = kind == .character ? 186.0 : 230
          let columns = max(2, Int((geo.size.width - 48 + 16) / width))
          if isEmpty {
            empty.frame(width: geo.size.width).padding(.top, geo.size.height * 0.2)
          } else if kind == .character {
            figureGallery(columns: columns)
          } else {
            LazyMasonry(
              items: library.pictures(kind), columns: columns, spacing: 20,
              aspect: { $0.aspect }
            ) { image in
              pictureCard(image)
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 40)
          }
        }
        .scrollIndicators(.hidden)
        .referenceScreenDemo(library: library, kind: kind, filter: filter, viewing: $viewing)
      }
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
      if library.isAdding {
        ProgressView("담는 중…")
          .padding(20)
          .floatingPanel(cornerRadius: 16)
      }
    }
  }

  private var isEmpty: Bool {
    kind == .character ? library.figureCards.isEmpty : library.pictures(kind).isEmpty
  }

  // MARK: 위쪽 줄

  /// 「그림 N장 중 M장 읽음」과 캐릭터의 「포즈 ▾」.
  private var header: some View {
    HStack(spacing: 12) {
      if kind == .character { poseMenu }
      Spacer(minLength: 0)
      if let progress = library.progress {
        HStack(spacing: 8) {
          ProgressView().controlSize(.small)
          Text("그림 \(progress.total)장 중 \(progress.read)장 읽음")
            .font(.footnote.monospacedDigit()).foregroundStyle(Theme.secondaryText)
        }
      }
    }
    .frame(minHeight: 36)
    .padding(.horizontal, 24)
    .padding(.bottom, 4)
  }

  private var poseMenu: some View {
    let cards = library.figureCards
    func count(_ f: DrawnPoseFilter) -> Int { cards.filter { f.includes($0.figure) }.count }
    return Menu {
      Picker("포즈", selection: $filter) {
        Text("모든 포즈 \(cards.count)").tag(DrawnPoseFilter.all)
        ForEach(MotionCategory.allCases) { category in
          Section(category.label) {
            ForEach(category.motions, id: \.self) { motion in
              Text("\(motion.label) \(count(.motion(motion)))").tag(DrawnPoseFilter.motion(motion))
            }
          }
        }
        Text("\(DrawnPoseGroup.other.label) \(count(.other))").tag(DrawnPoseFilter.other)
      }
    } label: {
      ChipLabel(title: "포즈", value: filterLabel, systemImage: "figure.stand")
    }
  }

  private var filterLabel: String {
    switch filter {
    case .all: "모든 포즈"
    case .motion(let motion): motion.label
    case .other: DrawnPoseGroup.other.label
    }
  }

  // MARK: 카드

  private func figureGallery(columns: Int) -> some View {
    let cards = library.figureCards.filter { filter.includes($0.figure) }
    let groups = drawnPoseGallery(cards) { $0.figure }
    return LazyVStack(alignment: .leading, spacing: 28) {
      ForEach(groups, id: \.group) { group in
        VStack(alignment: .leading, spacing: 12) {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(group.group.label).font(.title3.weight(.bold)).foregroundStyle(Theme.text)
            Text("\(group.items.count)").font(.subheadline).foregroundStyle(Theme.tertiaryText)
          }
          LazyMasonry(items: group.items, columns: columns, spacing: 16, aspect: { $0.aspect }) {
            card in
            figureCard(card)
          }
        }
      }
    }
    .padding(.horizontal, 24)
    .padding(.top, 8)
    .padding(.bottom, 40)
  }

  private func figureCard(_ card: ReferenceLibraryModel.FigureCard) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      ReferenceCardImage(
        url: library.cardURL(card.image, figure: card.index),
        stamp: library.cardStamps[card.image.id] ?? 0, aspect: card.aspect)
      VStack(alignment: .leading, spacing: 2) {
        Text(card.figure.motion.label).font(.footnote)
          .foregroundStyle(card.figure.isOther ? Theme.tertiaryText : Theme.secondaryText)
          .lineLimit(1)
        Text(figureDetail(card)).font(.caption2).foregroundStyle(Theme.tertiaryText).lineLimit(1)
      }
    }
    .contentShape(Rectangle())
    .onTapGesture { open(card.image, person: card.index) }
    .contextMenu { menu(card.image) }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { open(card.image, person: card.index) }
  }

  /// 「뒤 160° · 약 7등신」. 등신은 큰 그림에서 눈금을 끌어 잰 사람만 쓴다 — 관절로 짐작한 등신은 아이를 8등신으로 읽을 만큼
  /// 틀려서 카드에 두지 않는다(`PoseReading.measuredHeads`).
  private func figureDetail(_ card: ReferenceLibraryModel.FigureCard) -> String {
    var parts = [directionLabel(card.figure.direction)]
    if let heads = card.heads { parts.append("약 \(formatHeight((heads * 2).rounded() / 2))등신") }
    return parts.joined(separator: " · ")
  }

  private func pictureCard(_ image: ReferenceImage) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      ReferenceCardImage(
        url: library.cardURL(image), stamp: library.cardStamps[image.id] ?? 0,
        aspect: image.aspect
      )
      .padding(.bottom, 3)
      if let line = summary(image) {
        Text(line).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
        Text(image.name).font(.caption2).foregroundStyle(Theme.tertiaryText).lineLimit(1)
      } else {
        // 읽은 한 줄이 없는 카드(메카·소품)는 그림 이름이 그 자리에 온다.
        Text(image.name).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
      }
    }
    .contentShape(Rectangle())
    .onTapGesture { open(image) }
    .contextMenu { menu(image) }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { open(image) }
  }

  /// 카드 아래 한 줄: 미술 「1점 투시 · 하이 앵글」, 장면 「3분할 · 로우 앵글 · 인물 2」. 메카·소품은 읽지 않아 없다.
  private func summary(_ image: ReferenceImage) -> String? {
    guard kind.isRead, let reading = library.readings[image.id] else { return nil }
    return kind == .world
      ? reading.perspectiveSummary
      : reading.current.sceneSummary(people: library.figures[image.id]?.people.count ?? 0)
  }

  @ViewBuilder private func menu(_ image: ReferenceImage) -> some View {
    Button("이름 바꾸기", systemImage: "pencil") {
      renameText = image.name
      renaming = image
    }
    // 다섯 가지를 다 보이고, 지금 탭은 표시만 한다.
    Menu("옮기기", systemImage: "arrow.right.square") {
      ForEach(ReferenceKind.allCases) { target in
        Button {
          Task { if let error = await library.move(image, to: target) { app.message = error } }
        } label: {
          if target == kind {
            Label(target.label, systemImage: "checkmark")
          } else {
            Text(target.label)
          }
        }
        .disabled(target == kind)
      }
    }
    Button("삭제", systemImage: "trash", role: .destructive) { deleting = image }
  }

  private func open(_ image: ReferenceImage, person: Int? = nil) {
    guard let bookID = library.bookID else { return }
    viewing = ReferenceViewerModel(
      image: image, bookID: bookID, store: library.store, figures: library.figures[image.id],
      person: person)
  }

  /// 손으로 고쳤으면 저장을 마친 뒤 카드의 선을 다시 그린다 — 끌던 값이 저장되기 전에 그리지 않게.
  private func close(_ viewer: ReferenceViewerModel) {
    viewing = nil
    Task {
      await viewer.saveNow()
      if viewer.edited { library.didEdit(viewer.image.id) }
    }
  }

  // MARK: 담기

  /// 담는 길: 끌어다 놓기 · 사진 · 파일. 모두 지금 탭으로 들어간다.
  private func sources(_ content: some View) -> some View {
    content
      .onDrop(of: [.image], isTargeted: $dropTargeted) { providers in
        add { await library.add(providers: providers, kind: kind) }
        return true
      }
      .photosPicker(
        isPresented: Binding(get: { library.pickingPhotos }, set: { library.pickingPhotos = $0 }),
        selection: $photoItems, maxSelectionCount: nil, matching: .images
      )
      .onChange(of: photoItems) {
        let items = photoItems
        guard !items.isEmpty else { return }
        photoItems = []
        add { await library.add(photos: items, kind: kind) }
      }
      .fileImporter(
        isPresented: Binding(get: { library.pickingFiles }, set: { library.pickingFiles = $0 }),
        allowedContentTypes: [.image], allowsMultipleSelection: true
      ) { result in
        guard case .success(let urls) = result, !urls.isEmpty else { return }
        add { await library.add(files: urls, kind: kind) }
      }
  }

  private func add(_ work: @escaping () async -> String?) {
    Task { if let text = await work() { app.message = text } }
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
          Task { if let error = await library.rename(image, to: name) { app.message = error } }
        }
        Button("취소", role: .cancel) {}
      }
      .alert(
        "「\(deleting?.name ?? "")」을 지울까요?",
        isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
      ) {
        Button("삭제", role: .destructive) {
          guard let image = deleting else { return }
          Task { if let error = await library.delete(image) { app.message = error } }
        }
        Button("취소", role: .cancel) {}
      } message: {
        Text(
          kind == .character
            ? "이 그림과 그림 속 사람 카드가 모두 지워지고 되돌릴 수 없습니다. 이 그림으로 만든 스케치는 그대로 남습니다."
            : "이 책의 참고 그림에서 지워지고 되돌릴 수 없습니다. 이 그림으로 시작한 스케치는 그대로 남습니다.")
      }
  }

  private var empty: some View {
    VStack(spacing: 12) {
      if library.progress != nil {
        Text("그림을 읽는 중입니다").font(.headline).foregroundStyle(Theme.text)
        Text("읽은 카드부터 나타납니다. 다른 화면으로 가도 이어서 읽습니다.")
          .font(.subheadline).foregroundStyle(Theme.secondaryText)
      } else {
        Text("아직 \(kind.label) 참고 그림이 없습니다").font(.headline).foregroundStyle(Theme.text)
        Text(emptyLine)
          .font(.subheadline).foregroundStyle(Theme.secondaryText)
          .multilineTextAlignment(.center)
        HStack(spacing: 10) {
          Button("사진에서 고르기", systemImage: "photo.on.rectangle") { library.pickingPhotos = true }
            .buttonStyle(PillButtonStyle(prominent: true))
          Button("파일에서 고르기", systemImage: "folder") { library.pickingFiles = true }
            .buttonStyle(PillButtonStyle())
        }
        .padding(.top, 8)
      }
    }
    .padding(.horizontal, 40)
  }

  private var emptyLine: String {
    let what =
      switch kind {
      case .character: "그림 속 사람마다 자세 뼈대·행동선·등신 눈금을 그려 가장 가까운 포즈별로 모읍니다."
      case .world: "그림마다 지평선·소실점·원근선·건물 선을 그려 둡니다."
      case .mecha: "탈것·기계 그림을 그대로 모아 크게 봅니다. 선은 긋지 않습니다."
      case .prop: "소품 그림을 그대로 모아 크게 봅니다. 선은 긋지 않습니다."
      case .story: "그림마다 구도선·지평선·주인공 자리·사람 뼈대를 그려 둡니다."
      }
    return what
      + "\n사진·파일에서 고르거나 붙여넣거나 끌어다 놓으세요. 파일 앱의 「Folio › 가져오기 › \(kind.importFolderName)」 폴더에 넣어도 이 탭으로 들어옵니다."
  }
}

/// 책 위쪽 줄 오른쪽, 참고 스케치의 「담기 ▾」 메뉴와 붙여넣기 단추. 담은 그림은 지금 탭으로 들어간다.
/// 맨 아래 「이 탭의 참고 그림 모두 지우기」는 그림 수를 보이고 확인을 받은 뒤 지운다(명세 「담기」).
struct ReferenceAddMenu: View {
  @Bindable var app: AppModel
  let kind: ReferenceKind
  /// 확인 창에 보일 그림 수 — 메뉴를 고른 때의 수.
  @State private var clearing: Int?

  var body: some View {
    HStack(spacing: 8) {
      PasteButton(supportedContentTypes: [.image]) { providers in
        Task { @MainActor in
          if let text = await app.references.add(providers: providers, kind: kind) {
            app.message = text
          }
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
        Divider()
        Button("이 탭의 참고 그림 모두 지우기", systemImage: "trash", role: .destructive) {
          clearing = app.references.count(kind)
        }
        .disabled(app.references.count(kind) == 0)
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
    .alert(
      "\(kind.label) 참고 그림 \(clearing ?? 0)장을 모두 지울까요?",
      isPresented: Binding(get: { clearing != nil }, set: { if !$0 { clearing = nil } })
    ) {
      Button("\(clearing ?? 0)장 모두 지우기", role: .destructive) {
        Task { @MainActor in
          if let line = await app.references.deleteAll(kind) { app.message = line }
        }
      }
      Button("취소", role: .cancel) {}
    } message: {
      Text("그림 파일과 읽기 결과(손으로 고친 값 포함)가 함께 지워지고 되돌릴 수 없습니다. 다른 탭의 그림과, 이 그림들로 시작한 스케치는 그대로 남습니다.")
    }
  }
}

/// 높이가 다른 카드를 가장 짧은 줄에 차례로 쌓는다(`MasonryLayout`과 같은 배치). 그림 수백 장이라 줄마다 화면에 든 카드만
/// 만든다 — 카드 비율을 미리 알아 어느 줄에 놓일지 먼저 정한다.
struct LazyMasonry<Item: Identifiable, Cell: View>: View {
  let items: [Item]
  let columns: Int
  let spacing: CGFloat
  /// 카드 그림의 가로 ÷ 세로.
  let aspect: (Item) -> Double
  @ViewBuilder let cell: (Item) -> Cell

  /// 카드 아래 글자 줄 높이를 카드 폭에 견준 몫(폭 200pt쯤에 글자 두 줄).
  private static var footer: Double { 0.2 }

  var body: some View {
    let lanes = distribute()
    HStack(alignment: .top, spacing: spacing) {
      ForEach(lanes.indices, id: \.self) { lane in
        LazyVStack(spacing: spacing) {
          ForEach(lanes[lane]) { item in cell(item) }
        }
        .frame(maxWidth: .infinity, alignment: .top)
      }
    }
  }

  private func distribute() -> [[Item]] {
    let count = max(1, columns)
    var lanes = [[Item]](repeating: [], count: count)
    var heights = [Double](repeating: 0, count: count)
    for item in items {
      let index = heights.indices.min { heights[$0] < heights[$1] } ?? 0
      lanes[index].append(item)
      heights[index] += 1 / max(aspect(item), 0.05) + Self.footer
    }
    return lanes
  }
}

/// 카드 그림. 화면에서 벗어나면 놓아 메모리를 아끼고, 다시 보이면 캐시에서 바로 꺼낸다.
struct ReferenceCardImage: View {
  let url: URL?
  /// 카드를 다시 그리면 바뀐다.
  let stamp: Int
  let aspect: Double
  @State private var image: UIImage?

  var body: some View {
    Color.clear
      .aspectRatio(aspect > 0 ? aspect : 1, contentMode: .fit)
      .overlay {
        if let image {
          Image(uiImage: image).resizable().scaledToFill()
        } else {
          Theme.surface
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
      .task(id: "\(url?.path ?? "")#\(stamp)") {
        guard let url else { return }
        image = await ReferenceCardCache.shared.image(url, stamp: stamp)
      }
      .onDisappear { image = nil }
  }
}

/// 최근 본 카드 그림. 수백 장을 모두 풀어 두면 메모리가 모자라 개수를 묶는다.
final class ReferenceCardCache {
  static let shared = ReferenceCardCache()
  private let cache: NSCache<NSString, UIImage> = {
    let cache = NSCache<NSString, UIImage>()
    cache.countLimit = 160
    return cache
  }()
  #if DEBUG
    /// 불러오는 중인 카드 그림 수 — 시연 화면(`ScreenDemo`)이 다 불러온 뒤에 찍으려고.
    private(set) var loading = 0
  #endif

  func image(_ url: URL, stamp: Int) async -> UIImage? {
    let key = "\(url.path)#\(stamp)" as NSString
    if let hit = cache.object(forKey: key) { return hit }
    #if DEBUG
      loading += 1
      defer { loading -= 1 }
    #endif
    let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
      guard let data = try? Data(contentsOf: url) else { return nil }
      return UIImage(data: data)?.preparingForDisplay()
    }.value
    if let loaded { cache.setObject(loaded, forKey: key) }
    return loaded
  }
}
