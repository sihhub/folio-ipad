import FolioCore
import SwiftUI
import UniformTypeIdentifiers

/// 책 안의 스토리 탭(명세 7단계). 위쪽 줄 아래 전체를 쓴다.
struct StoryScreen: View {
  @Bindable var app: AppModel
  @Bindable var story: StoryModel
  @Environment(\.scenePhase) private var scenePhase
  @State private var showsProblems = false

  /// 받는 파일: 마크다운과 일반 글.
  static let contentTypes: [UTType] = [
    UTType("net.daringfireball.markdown"), .plainText,
  ].compactMap { $0 }

  var body: some View {
    Group {
      if let outline = story.outline {
        VStack(spacing: 0) {
          statusRow(outline)
          if let banner { banner }
          maps(outline)
        }
      } else {
        StoryEmptyView(story: story)
      }
    }
    .fileImporter(isPresented: $story.picking, allowedContentTypes: Self.contentTypes) { result in
      guard case .success(let url) = result else { return }
      Task { if let message = await story.link(url) { app.message = message } }
    }
    // 이어 둔 파일을 Mac에서 고치면 iCloud로 넘어온다 — 이 탭을 보는 동안 가끔 다시 읽는다.
    .task(id: story.bookID) {
      while !Task.isCancelled {
        await story.refresh()
        try? await Task.sleep(for: .seconds(8))
      }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { Task { await story.refresh() } }
    }
  }

  private var workTitle: String {
    story.outline?.title ?? app.currentBook?.title ?? "스토리"
  }

  // MARK: 위쪽 둘째 줄

  private func statusRow(_ outline: StoryOutline) -> some View {
    HStack(spacing: 14) {
      Picker("보기", selection: $story.view) {
        ForEach(StoryViewKind.allCases) { Text($0.title).tag($0) }
      }
      .pickerStyle(.segmented)
      .fixedSize()
      Spacer(minLength: 8)
      if !outline.problems.isEmpty {
        Button {
          showsProblems = true
        } label: {
          Label("형식 점검 \(outline.problems.count)", systemImage: "exclamationmark.triangle")
            .font(.footnote.weight(.semibold))
        }
        .buttonStyle(PillButtonStyle())
        .popover(isPresented: $showsProblems) {
          StoryProblemsList(problems: outline.problems)
        }
      }
      sourceLine
    }
    .padding(.horizontal, 24)
    .padding(.bottom, 6)
  }

  @ViewBuilder private var sourceLine: some View {
    switch story.source {
    case .linked(let fileName):
      HStack(spacing: 6) {
        Image(systemName: "link").font(.caption2)
        Text(fileName).lineLimit(1)
        if let readAt = story.readAt {
          Text("· \(Self.readLabel(readAt))").lineLimit(1)
        }
      }
      .font(.caption)
      .foregroundStyle(Theme.tertiaryText)
    case .example:
      Text("예시").font(.caption.weight(.semibold)).foregroundStyle(Theme.tertiaryText)
    case .none:
      EmptyView()
    }
  }

  static func readLabel(_ date: Date) -> String {
    Date().timeIntervalSince(date) < 60
      ? "방금 읽음" : "\(date.formatted(.relative(presentation: .named)))에 읽음"
  }

  private var banner: (some View)? {
    let text: String? =
      switch story.source {
      case .example: "예시 스토리입니다. 오른쪽 위 「불러오기」로 내 스토리 파일을 이어 주세요."
      case .linked:
        story.linkProblem.map { "이어 둔 파일을 읽지 못해 마지막으로 읽은 사본을 보입니다 — \($0)" }
      case .none: nil
      }
    return text.map { text in
      Text(text)
        .font(.footnote)
        .foregroundStyle(Theme.secondaryText)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.surface))
        .padding(.horizontal, 24)
        .padding(.bottom, 6)
    }
  }

  // MARK: 보기

  private func maps(_ outline: StoryOutline) -> some View {
    let inset = story.selection == nil ? 0 : StoryDetailPanel.width + 24
    return ZStack(alignment: .topTrailing) {
      switch story.view {
      case .mindMap:
        StoryMindMapView(outline: outline, title: workTitle, story: story, trailingInset: inset)
      case .flow:
        StoryFlowView(outline: outline, story: story, trailingInset: inset)
      }
      if let selection = story.selection {
        StoryDetailPanel(outline: outline, title: workTitle, story: story, selection: selection)
          .padding(.trailing, 16)
          .padding(.bottom, 16)
          .transition(.move(edge: .trailing).combined(with: .opacity))
      }
    }
    .animation(.easeOut(duration: 0.2), value: story.selection)
  }
}

/// 위쪽 줄 오른쪽(「새로 만들기」 자리). 스토리가 없으면 「불러오기」, 있으면 「⋯」.
struct StoryMenu: View {
  @Bindable var app: AppModel
  @Bindable var story: StoryModel
  @State private var confirmingRemove = false

  var body: some View {
    Group {
      switch story.source {
      case .none:
        Button("불러오기", systemImage: "doc.badge.plus") { story.picking = true }
          .buttonStyle(PillButtonStyle(prominent: true))
          .fixedSize()
      case .example:
        HStack(spacing: 8) {
          Button("예시 닫기") { Task { await story.closeExample() } }
            .buttonStyle(PillButtonStyle())
            .fixedSize()
          Button("불러오기", systemImage: "doc.badge.plus") { story.picking = true }
            .buttonStyle(PillButtonStyle(prominent: true))
            .fixedSize()
        }
      case .linked:
        Menu {
          Button("다시 읽기", systemImage: "arrow.clockwise") { Task { await story.refresh() } }
          Button("다른 파일 잇기", systemImage: "doc.badge.plus") { story.picking = true }
          Button("형식 예시 내보내기", systemImage: "square.and.arrow.up") { story.exportExample() }
          Divider()
          Button("스토리 파일 빼기", systemImage: "link.badge.plus", role: .destructive) {
            confirmingRemove = true
          }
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
    .background(ShareSheetAnchor(url: $story.exportURL))
    .alert("스토리 파일을 뺄까요?", isPresented: $confirmingRemove) {
      Button("빼기", role: .destructive) { Task { await story.unlink() } }
      Button("취소", role: .cancel) {}
    } message: {
      Text("이 책에서 잇기와 사본만 지웁니다. 파일 앱의 스토리 파일은 그대로 남습니다.")
    }
  }
}

/// 스토리가 없을 때: 형식을 짧게 보이고 「불러오기」·「예시로 둘러보기」·「형식 예시 내보내기」.
struct StoryEmptyView: View {
  @Bindable var story: StoryModel

  private static let sample = """
    # 작품 제목
    ## 1장 · 장 이름
    ### 에피소드 제목
    - 인물: 리안, 세라
    - 장소: 시장 골목
    - 다음: 돕는다 → 다른 에피소드 제목
    여기부터 자유롭게 쓰는 본문
    """

  var body: some View {
    ScrollView {
      VStack(spacing: 14) {
        Text("아직 스토리가 없습니다").font(.headline).foregroundStyle(Theme.text)
        Text(
          "정해진 형식으로 쓴 글 파일(.md)을 불러오면 에피소드를 마인드맵과 이야기 흐름으로 보여 줍니다.\n파일은 복사하지 않고 그 자리에 이어 두어, 고칠 때마다 다시 읽습니다."
        )
        .font(.subheadline).foregroundStyle(Theme.secondaryText)
        .multilineTextAlignment(.center)
        Text(Self.sample)
          .font(.footnote)
          .foregroundStyle(Theme.secondaryText)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(16)
          .background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface))
          .frame(maxWidth: 420)
          .padding(.top, 6)
        Text("「다음」을 쓰지 않으면 쓴 순서대로 이어집니다. 형식 전체는 예시 파일에 담겨 있습니다.")
          .font(.caption).foregroundStyle(Theme.tertiaryText)
          .multilineTextAlignment(.center)
        HStack(spacing: 10) {
          Button("예시로 둘러보기") { story.showExample() }
            .buttonStyle(PillButtonStyle())
          Button("형식 예시 내보내기", systemImage: "square.and.arrow.up") { story.exportExample() }
            .buttonStyle(PillButtonStyle())
          Button("불러오기", systemImage: "doc.badge.plus") { story.picking = true }
            .buttonStyle(PillButtonStyle(prominent: true))
        }
        .padding(.top, 8)
      }
      .padding(.horizontal, 40)
      .padding(.vertical, 60)
      .frame(maxWidth: 620)
      .frame(maxWidth: .infinity)
    }
    .scrollBounceBehavior(.basedOnSize)
  }
}

/// 「형식 점검 N」 목록.
struct StoryProblemsList: View {
  let problems: [StoryProblem]

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 10) {
        Text("형식 점검").font(.headline).foregroundStyle(Theme.text)
        Text("문제가 있는 줄을 고치면 다시 읽을 때 사라집니다.")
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
