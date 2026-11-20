import FolioCore
import SwiftUI
import UniformTypeIdentifiers

/// 책 안의 스토리 탭(명세 7단계). 위쪽 줄 아래 전체를 쓴다. 포인트 상세는 이 위에 화면 전체로 덮인다(`StoryPointDetail`).
struct StoryScreen: View {
  @Bindable var app: AppModel
  @Bindable var story: StoryModel

  /// 받는 파일: 마크다운과 일반 글.
  static let contentTypes: [UTType] = [
    UTType("net.daringfireball.markdown"), .plainText,
  ].compactMap { $0 }

  var body: some View {
    VStack(spacing: 0) {
      statusRow
      if story.view == .scenes { sceneShelfPicker }
      content
    }
    .fileImporter(isPresented: $story.picking, allowedContentTypes: Self.contentTypes) { result in
      guard case .success(let url) = result else { return }
      Task { await story.importFile(url) }
    }
  }

  private var workTitle: String { story.story.title ?? app.currentBook?.title ?? "스토리" }

  @ViewBuilder private var content: some View {
    if !story.isLoaded {
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      switch story.view {
      case .mindMap, .flow:
        if story.story.isEmpty {
          StoryEmptyView(app: app, story: story)
        } else {
          let outlined = story.story.outlined(fallbackTitle: workTitle)
          if story.view == .mindMap {
            StoryMindMapView(
              outlined: outlined, title: workTitle, story: story, thumbnail: app.firstSceneThumbnail
            )
          } else {
            StoryFlowView(outlined: outlined, story: story, thumbnail: app.firstSceneThumbnail)
          }
        }
      case .scenes:
        if story.showsReferenceScenes {
          ReferenceSketchesView(app: app, kind: .story)
        } else {
          StorySceneCollection(app: app, story: story)
        }
      }
    }
  }

  // MARK: 위쪽 둘째 줄

  private var statusRow: some View {
    HStack(spacing: 12) {
      Picker("보기", selection: $story.view) {
        ForEach(StoryViewKind.allCases) { Text($0.title).tag($0) }
      }
      .pickerStyle(.segmented)
      .fixedSize()
      Spacer(minLength: 8)
      if !story.problems.isEmpty {
        Button {
          story.showsProblems = true
        } label: {
          Label("형식 점검 \(story.problems.count)", systemImage: "exclamationmark.triangle")
            .font(.footnote.weight(.semibold))
        }
        .buttonStyle(PillButtonStyle())
        .popover(isPresented: $story.showsProblems) {
          StoryProblemsList(problems: story.problems)
        }
      }
      if story.view != .scenes {
        Button("＋ 장") {
          story.promptText = story.story.newChapterTitle
          story.prompt = .newChapter
        }
        .buttonStyle(PillButtonStyle())
        .fixedSize()
      }
    }
    .padding(.horizontal, 24)
    .padding(.bottom, 6)
  }

  /// 장면 모음 아래 「내 장면 | 참고 스케치」(명세 6단계 장면 참고).
  private var sceneShelfPicker: some View {
    Picker("장면 보기", selection: $story.showsReferenceScenes) {
      Text("내 장면").tag(false)
      Text("참고 스케치").tag(true)
    }
    .pickerStyle(.segmented)
    .fixedSize()
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 24)
    .padding(.bottom, 4)
  }
}

/// 위쪽 줄 오른쪽(다른 탭의 「새로 만들기」 자리): 「⋯」 · 「＋ 포인트」. 장면 참고를 보는 중이면 「담기 ▾」.
struct StoryToolbar: View {
  @Bindable var app: AppModel
  @Bindable var story: StoryModel

  var body: some View {
    Group {
      if story.view == .scenes && story.showsReferenceScenes {
        ReferenceAddMenu(app: app, kind: .story)
      } else {
        HStack(spacing: 8) {
          moreMenu
          Button("＋ 포인트") { story.addPoint() }
            .buttonStyle(PillButtonStyle(prominent: true))
            .fixedSize()
        }
      }
    }
    .background(ShareSheetAnchor(url: $story.exportURL))
  }

  private var moreMenu: some View {
    Menu {
      Button("글 파일 가져오기", systemImage: "square.and.arrow.down") { story.picking = true }
      Button("글 파일로 내보내기", systemImage: "square.and.arrow.up") {
        story.exportStory(fallbackTitle: app.currentBook?.title ?? "스토리")
      }
      .disabled(story.story.isEmpty)
      Button("형식 예시 내보내기", systemImage: "doc.text") { story.exportExample() }
    } label: {
      Image(systemName: "ellipsis")
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(Theme.text)
        .frame(width: 40, height: 36)
        .background(Capsule().fill(Theme.raised))
        .contentShape(Capsule())
    }
    .accessibilityLabel("스토리 더보기")
  }
}

/// 빈 스토리: 「첫 포인트 만들기」 · 「글 파일 가져오기」.
struct StoryEmptyView: View {
  @Bindable var app: AppModel
  @Bindable var story: StoryModel

  var body: some View {
    let loose = app.looseScenes.count
    VStack(spacing: 14) {
      Text("아직 포인트가 없습니다").font(.headline).foregroundStyle(Theme.text)
      Text("이야기를 포인트로 나누고, 포인트마다 장면을 그려 넣습니다. 글은 쓰고 싶을 때만 씁니다.")
        .font(.subheadline).foregroundStyle(Theme.secondaryText)
        .multilineTextAlignment(.center)
      if loose > 0 {
        Text("「장면 모음」에 포인트 없는 장면 \(loose)장이 있습니다.")
          .font(.footnote).foregroundStyle(Theme.tertiaryText)
      }
      HStack(spacing: 10) {
        Button("글 파일 가져오기", systemImage: "square.and.arrow.down") { story.picking = true }
          .buttonStyle(PillButtonStyle())
        Button("첫 포인트 만들기") { story.addPoint() }
          .buttonStyle(PillButtonStyle(prominent: true))
      }
      .padding(.top, 8)
    }
    .padding(.horizontal, 40)
    .frame(maxWidth: 620)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

/// 「형식 점검 N」 목록.
struct StoryProblemsList: View {
  let problems: [StoryProblem]

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 10) {
        Text("형식 점검").font(.headline).foregroundStyle(Theme.text)
        Text("가져온 파일에서 읽지 못한 곳입니다. 읽을 수 있는 만큼은 가져왔습니다.")
          .font(.caption).foregroundStyle(Theme.tertiaryText)
        ForEach(Array(problems.enumerated()), id: \.offset) { _, problem in
          HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(problem.line > 0 ? "\(problem.line)줄" : "파일")
              .font(.caption.monospacedDigit().weight(.semibold))
              .foregroundStyle(Theme.secondaryText)
              .frame(width: 44, alignment: .leading)
            Text(problem.message).font(.subheadline).foregroundStyle(Theme.text)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      .padding(20)
    }
    .frame(width: 420)
    .frame(maxHeight: 460)
    .presentationBackground(Theme.surface)
  }
}

/// 스토리의 이름 입력·확인 창. 상세와 보기 어디서 연 것이든 책 화면 한 곳에서 띄운다.
struct StoryPrompts: ViewModifier {
  @Bindable var app: AppModel
  @Bindable var story: StoryModel

  func body(content: Content) -> some View {
    content.alert(
      title,
      isPresented: Binding(get: { story.prompt != nil }, set: { if !$0 { story.prompt = nil } }),
      presenting: story.prompt
    ) { prompt in
      actions(prompt)
    } message: { prompt in
      if let message = message(prompt) { Text(message) }
    }
  }

  private var title: String {
    switch story.prompt {
    case .newChapter: "새 장"
    case .renameChapter: "장 이름"
    case .deleteChapter(let id): "「\(story.story.chapter(id)?.title ?? "")」 장을 지울까요?"
    case .renamePoint: "포인트 이름"
    case .deletePoint(let id): "「\(story.story.point(id)?.title ?? "")」을 지울까요?"
    case .renameScene: "장면 이름"
    case .deleteScene(let card): "「\(card.name)」을 지울까요?"
    case .replaceStory: "지금 스토리를 바꿀까요?"
    case nil: ""
    }
  }

  @ViewBuilder private func actions(_ prompt: StoryPrompt) -> some View {
    switch prompt {
    case .newChapter, .renameChapter, .renamePoint, .renameScene:
      TextField("이름", text: $story.promptText)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
      Button(prompt == .newChapter ? "만들기" : "바꾸기") { commit(prompt) }
      Button("취소", role: .cancel) {}
    case .deleteChapter, .deletePoint, .deleteScene:
      Button("지우기", role: .destructive) { commit(prompt) }
      Button("취소", role: .cancel) {}
    case .replaceStory:
      Button("바꾸기", role: .destructive) { commit(prompt) }
      Button("취소", role: .cancel) {}
    }
  }

  private func message(_ prompt: StoryPrompt) -> String? {
    switch prompt {
    case .deleteChapter(let id):
      "포인트 \(story.story.points(in: id).count)개는 「장 없음」으로 옮깁니다."
    case .deletePoint(let id):
      (story.story.point(id)?.sceneIDs.isEmpty ?? true)
        ? "메모도 함께 지워집니다." : "메모는 지워지고, 장면은 「포인트 없는 장면」으로 옮깁니다."
    case .deleteScene:
      "그린 그림도 함께 지워지고 되돌릴 수 없습니다."
    case .replaceStory(let pending):
      "「\(pending.fileName)」의 포인트 \(pending.story.points.count)개로 바꿉니다. 장면은 제목이 같은 포인트로 옮겨 붙고, 짝이 없으면 「포인트 없는 장면」으로 갑니다."
    default:
      nil
    }
  }

  private func commit(_ prompt: StoryPrompt) {
    let text = story.promptText
    switch prompt {
    case .newChapter: story.addChapter(text)
    case .renameChapter(let id): story.renameChapter(id, to: text)
    case .deleteChapter(let id): story.deleteChapter(id)
    case .renamePoint(let id): story.renamePoint(id, to: text)
    case .deletePoint(let id): story.deletePoint(id)
    case .renameScene(let card):
      Task { if let error = await app.rename(card, to: text) { app.message = error } }
    case .deleteScene(let card):
      Task { await app.delete(card) }
    case .replaceStory(let pending): story.apply(pending)
    }
  }
}
