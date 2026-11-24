import FolioCore
import SwiftUI

/// 포인트 상세(명세 7단계 「포인트 상세」): 화면 전체를 쓴다. 가장 넓은 자리는 장면(콘티처럼 줄지어 놓는다)이고, 옆 자리는 메모다.
/// 11인치 세로처럼 좁으면 메모가 장면 아래로 내려간다.
struct StoryPointDetail: View {
  @Bindable var app: AppModel
  @Bindable var story: StoryModel
  let pointID: String
  @State private var title = ""
  @FocusState private var titleFocused: Bool
  @State private var choosingAspect = false
  @State private var editingNext = false
  @State private var dropTarget: String?

  /// 이보다 좁으면 메모를 장면 아래로 내린다(11인치 세로 820pt, 13인치 세로 1032pt).
  private static let sideBySideWidth: CGFloat = 900
  private static let memoWidth: CGFloat = 340
  private static let sceneHeight: CGFloat = 150
  /// 끌어 놓을 때 맨 끝을 가리키는 값.
  private static let endTarget = "end"

  var body: some View {
    GeometryReader { geo in
      if let point = story.story.point(pointID) {
        let sideBySide = geo.size.width >= Self.sideBySideWidth
        VStack(spacing: 0) {
          topRow(point, width: geo.size.width)
          if sideBySide {
            HStack(alignment: .top, spacing: 24) {
              ScrollView {
                scenes(point, width: geo.size.width - 48 - Self.memoWidth - 24)
                  .padding(.bottom, 40)
              }
              .scrollIndicators(.hidden)
              ScrollView {
                memo(point).padding(.bottom, 40)
              }
              .scrollIndicators(.hidden)
              .frame(width: Self.memoWidth)
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
          } else {
            ScrollView {
              VStack(alignment: .leading, spacing: 32) {
                scenes(point, width: geo.size.width - 48)
                memo(point)
              }
              .padding(.horizontal, 24)
              .padding(.top, 8)
              .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
          }
        }
      }
    }
    .background(Theme.background)
    .onAppear { title = story.story.point(pointID)?.title ?? "" }
    .onChange(of: pointID) { _, id in title = story.story.point(id)?.title ?? "" }
  }

  // MARK: 위쪽 한 줄

  private func topRow(_ point: Story.Point, width: CGFloat) -> some View {
    // 11인치 세로처럼 좁으면 앞·다음 글자를 줄이고 칩의 아이콘을 빼서 한 줄에 둔다.
    let compact = width < 1000
    let neighborWidth: CGFloat = compact ? 84 : width < 1100 ? 120 : 200
    return HStack(spacing: compact ? 8 : 10) {
      Button {
        commitTitle()
        story.closeDetail()
      } label: {
        HStack(spacing: 4) {
          Image(systemName: "chevron.left").font(.body.weight(.semibold))
          Text("스토리")
        }
        .foregroundStyle(Theme.secondaryText)
        .frame(height: 36)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("스토리로 돌아가기")
      TextField("포인트 제목", text: $title)
        .font(.title3.weight(.bold))
        .foregroundStyle(Theme.text)
        .focused($titleFocused)
        .submitLabel(.done)
        .onSubmit(commitTitle)
        .onChange(of: titleFocused) { _, focused in if !focused { commitTitle() } }
        .padding(.horizontal, 10)
        .frame(minWidth: compact ? 96 : 120, maxWidth: 360)
        .frame(height: 40)
        .background(
          RoundedRectangle(cornerRadius: 10)
            .fill(titleFocused ? Theme.raised : Color.clear)
        )
        .accessibilityLabel("포인트 제목")
      chapterMenu(point, compact: compact)
      Spacer(minLength: compact ? 4 : 8)
      neighbors(
        story.story.links.filter { $0.to == point.id }.compactMap { link in
          story.story.point(link.from).map { ($0, link.label) }
        }, forward: false, maxWidth: neighborWidth)
      neighbors(
        story.story.links.filter { $0.from == point.id }.compactMap { link in
          story.story.point(link.to).map { ($0, link.label) }
        }, forward: true, maxWidth: neighborWidth)
      Button {
        editingNext = true
      } label: {
        chip(
          "다음", value: nextSummary(point), systemImage: "arrow.triangle.branch", compact: compact)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("다음 고치기")
      .popover(isPresented: $editingNext) {
        StoryNextEditor(story: story, pointID: point.id)
      }
    }
    .padding(.horizontal, 24)
    .padding(.vertical, 12)
  }

  private func commitTitle() {
    guard let point = story.story.point(pointID) else { return }
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty {
      title = point.title
    } else if trimmed != point.title {
      story.renamePoint(pointID, to: trimmed)
    }
  }

  private func go(_ other: Story.Point) {
    commitTitle()
    story.openDetail(other.id)
  }

  private func chapterMenu(_ point: Story.Point, compact: Bool) -> some View {
    Menu {
      Picker(
        "장",
        selection: Binding(
          get: { point.chapterID ?? "" },
          set: { story.setChapter(pointID, to: $0.isEmpty ? nil : $0) })
      ) {
        Text("장 없음").tag("")
        ForEach(story.story.chapters) { chapter in
          Text(chapter.title).tag(chapter.id)
        }
      }
    } label: {
      chip(
        "장", value: story.story.chapter(point.chapterID)?.title ?? "장 없음",
        systemImage: "books.vertical", compact: compact)
    }
    .accessibilityLabel("장 고르기")
  }

  /// 「‹ 앞」·「다음 ›」 — 갈래 이름과 함께. 둘 이상이면 메뉴로 고른다.
  @ViewBuilder private func neighbors(
    _ items: [(point: Story.Point, label: String?)], forward: Bool, maxWidth: CGFloat
  ) -> some View {
    let word = forward ? "다음" : "앞"
    if items.count == 1, let item = items.first {
      Button {
        go(item.point)
      } label: {
        neighborLabel(
          caption: item.label ?? word, title: item.point.title, forward: forward, maxWidth: maxWidth
        )
      }
      .buttonStyle(.plain)
      .accessibilityLabel("\(word) \(item.label.map { "\($0) · " } ?? "")\(item.point.title)")
    } else if items.count > 1 {
      Menu {
        ForEach(items, id: \.point.id) { item in
          Button(item.label.map { "\($0) · \(item.point.title)" } ?? item.point.title) {
            go(item.point)
          }
        }
      } label: {
        neighborLabel(
          caption: forward ? "갈래 \(items.count)" : "앞 \(items.count)",
          title: items.map { $0.label ?? $0.point.title }.joined(separator: " · "),
          forward: forward, maxWidth: maxWidth)
      }
      .accessibilityLabel("\(word) \(items.count)개")
    } else {
      neighborLabel(caption: word, title: "없음", forward: forward, maxWidth: maxWidth)
        .opacity(0.4)
        .accessibilityLabel("\(word) 없음")
    }
  }

  private func neighborLabel(caption: String, title: String, forward: Bool, maxWidth: CGFloat)
    -> some View
  {
    HStack(spacing: 6) {
      if !forward {
        Image(systemName: "chevron.left").font(.footnote.weight(.semibold))
      }
      VStack(alignment: forward ? .trailing : .leading, spacing: 0) {
        Text(caption).font(.caption2.weight(.semibold)).foregroundStyle(Theme.tertiaryText)
        Text(title).font(.footnote.weight(.medium)).foregroundStyle(Theme.text)
      }
      .lineLimit(1)
      // 글자만큼만 차지하고, 길면 이 폭에서 줄인다.
      .frame(maxWidth: maxWidth, alignment: forward ? .trailing : .leading)
      .fixedSize(horizontal: true, vertical: false)
      if forward {
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
      }
    }
    .foregroundStyle(Theme.secondaryText)
    .padding(.horizontal, 12)
    .frame(height: 40)
    .background(Capsule().fill(Theme.raised))
    .contentShape(Capsule())
  }

  private func nextSummary(_ point: Story.Point) -> String {
    if !point.next.isEmpty { return point.next.count == 1 ? "1개" : "갈래 \(point.next.count)" }
    return point.endsFlow ? "끝" : "장 안 순서"
  }

  private func chip(_ title: String, value: String, systemImage: String, compact: Bool)
    -> some View
  {
    HStack(spacing: 6) {
      if !compact { Image(systemName: systemImage).foregroundStyle(Theme.secondaryText) }
      Text(title).font(.caption).foregroundStyle(Theme.secondaryText)
      Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
        .frame(maxWidth: compact ? 110 : 180)
        .fixedSize(horizontal: true, vertical: false)
      Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
        .foregroundStyle(Theme.tertiaryText)
    }
    .lineLimit(1)
    .padding(.horizontal, compact ? 10 : 12)
    .frame(height: 36)
    .background(Capsule().fill(Theme.raised))
    .contentShape(Capsule())
    .fixedSize(horizontal: true, vertical: false)
  }

  // MARK: 장면

  private func scenes(_ point: Story.Point, width: CGFloat) -> some View {
    let cards = app.sceneCards(of: point)
    return VStack(alignment: .leading, spacing: 12) {
      Text("장면").font(.caption.weight(.semibold)).foregroundStyle(Theme.tertiaryText)
      WrapLayout {
        ForEach(cards) { card in
          let sceneID = card.sceneID ?? ""
          StorySceneCard(app: app, card: card, height: Self.sceneHeight, maxWidth: width)
            .contextMenu { StorySceneMenu(story: story, card: card, moveTitle: "다른 포인트로") }
            .draggable(Self.dragText(sceneID)) {
              StorySceneCard(app: app, card: card, height: 80)
            }
            .dropDestination(for: String.self) { items, _ in
              drop(items, before: sceneID)
            } isTargeted: { targeted in
              dropTarget = targeted ? sceneID : (dropTarget == sceneID ? nil : dropTarget)
            }
            .overlay(alignment: .leading) { dropMarker(sceneID) }
        }
        addSceneCell(point)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private static func dragText(_ sceneID: String) -> String { "folio-scene:\(sceneID)" }

  private func drop(_ items: [String], before target: String?) -> Bool {
    dropTarget = nil
    guard let text = items.first, text.hasPrefix("folio-scene:") else { return false }
    let id = String(text.dropFirst("folio-scene:".count))
    guard story.story.point(pointID)?.sceneIDs.contains(id) == true else { return false }
    story.reorderScene(id, before: target)
    return true
  }

  @ViewBuilder private func dropMarker(_ id: String) -> some View {
    if dropTarget == id {
      Capsule().fill(Color.white).frame(width: 4, height: Self.sceneHeight).offset(x: -10)
    }
  }

  /// 마지막 칸 「＋ 장면 그리기」 — 화면 비율만 골라 바로 편집 화면을 연다.
  private func addSceneCell(_ point: Story.Point) -> some View {
    Button {
      choosingAspect = true
    } label: {
      VStack(spacing: 8) {
        Image(systemName: "plus").font(.title2.weight(.semibold))
        Text("장면 그리기").font(.subheadline.weight(.semibold))
      }
      .foregroundStyle(Theme.secondaryText)
      .frame(width: 200, height: Self.sceneHeight)
      .background(
        RoundedRectangle(cornerRadius: 6, style: .continuous)
          .strokeBorder(
            Theme.tertiaryText.opacity(0.6),
            style: SwiftUI.StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
      )
      .overlay(alignment: .leading) { dropMarker(Self.endTarget) }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(app.opening != nil)
    .accessibilityLabel("＋ 장면 그리기")
    .dropDestination(for: String.self) { items, _ in
      drop(items, before: nil)
    } isTargeted: { targeted in
      dropTarget = targeted ? Self.endTarget : (dropTarget == Self.endTarget ? nil : dropTarget)
    }
    .popover(isPresented: $choosingAspect) {
      StoryAspectPicker { aspect in
        choosingAspect = false
        commitTitle()
        Task {
          // 고르기 창이 닫힌 뒤에 편집 화면으로 간다.
          try? await Task.sleep(for: .milliseconds(250))
          if let error = await app.createBlank(kind: .story, aspect: aspect, point: pointID) {
            app.message = error
          }
        }
      }
    }
  }

  // MARK: 메모

  private func memo(_ point: Story.Point) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("메모").font(.caption.weight(.semibold)).foregroundStyle(Theme.tertiaryText)
      noteField("요약", \.summary, lines: 1...3, singleLine: true)
      noteField("본문", \.body, lines: 6...40, singleLine: false)
      noteField("인물", \.characters, lines: 1...3, singleLine: true)
      noteField("장소", \.places, lines: 1...3, singleLine: true)
      noteField("때", \.when, lines: 1...2, singleLine: true)
      noteField("정할 것", \.openQuestions, lines: 2...12, singleLine: false)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// 비어 있으면 칸 이름만 옅게 보이고, 쓰면 칸 이름이 위로 작게 올라간다.
  private func noteField(
    _ name: String, _ key: WritableKeyPath<Story.Notes, String>, lines: ClosedRange<Int>,
    singleLine: Bool
  ) -> some View {
    let value = story.story.point(pointID)?.notes[keyPath: key] ?? ""
    let binding = Binding(
      get: { story.story.point(pointID)?.notes[keyPath: key] ?? "" },
      set: { text in
        // 한 줄 칸에서 Return을 눌러도 줄이 나뉘지 않게.
        let cleaned = singleLine ? text.replacingOccurrences(of: "\n", with: " ") : text
        story.setNotes(pointID) { $0[keyPath: key] = cleaned }
      })
    return VStack(alignment: .leading, spacing: 4) {
      if !value.isEmpty {
        Text(name).font(.caption2.weight(.semibold)).foregroundStyle(Theme.tertiaryText)
      }
      TextField(
        name, text: binding, prompt: Text(name).foregroundStyle(Theme.tertiaryText.opacity(0.8)),
        axis: .vertical
      )
      .lineLimit(lines)
      .font(.body)
      .foregroundStyle(Theme.text)
      .padding(.horizontal, 14)
      .padding(.vertical, 12)
      .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.surface))
      .accessibilityLabel(name)
    }
  }
}

/// 「다음 ▾」: 이어질 포인트를 고르고 갈래 이름을 붙인다(여러 개). 고르지 않으면 장 안 순서대로 이어진다.
struct StoryNextEditor: View {
  @Bindable var story: StoryModel
  let pointID: String

  var body: some View {
    let point = story.story.point(pointID)
    let next = point?.next ?? []
    VStack(alignment: .leading, spacing: 14) {
      Text("이어질 포인트").font(.headline).foregroundStyle(Theme.text)
      if next.isEmpty {
        Text(emptyLine(point))
          .font(.footnote).foregroundStyle(Theme.secondaryText)
          .fixedSize(horizontal: false, vertical: true)
      }
      ForEach(Array(next.enumerated()), id: \.element.pointID) { index, item in
        HStack(spacing: 10) {
          Image(systemName: "arrow.right").font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.tertiaryText)
          Text(story.story.point(item.pointID)?.title ?? "")
            .font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
          TextField("갈래 이름", text: labelBinding(index))
            .font(.subheadline)
            .padding(.horizontal, 10)
            .frame(width: 150, height: 34)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.raised))
          Button("빼기", systemImage: "minus.circle.fill") {
            var list = next
            list.remove(at: index)
            story.setNext(pointID, to: list)
          }
          .labelStyle(.iconOnly)
          .foregroundStyle(Theme.secondaryText)
        }
      }
      let candidates = story.story.orderedPoints.filter { candidate in
        candidate.id != pointID && !next.contains { $0.pointID == candidate.id }
      }
      Menu {
        ForEach(candidates) { candidate in
          Button(candidate.title) {
            story.setNext(pointID, to: next + [Story.Next(pointID: candidate.id)])
          }
        }
      } label: {
        Label("이어질 포인트 더하기", systemImage: "plus")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(Theme.text)
          .padding(.horizontal, 14)
          .frame(height: 36)
          .background(Capsule().fill(Theme.raised))
      }
      .disabled(candidates.isEmpty)
      if next.isEmpty {
        Toggle(
          "여기서 흐름 끝내기",
          isOn: Binding(
            get: { point?.endsFlow ?? false },
            set: { story.setNext(pointID, to: [], endsFlow: $0) })
        )
        .font(.subheadline)
      } else {
        Button("장 안 순서로 되돌리기") { story.setNext(pointID, to: []) }
          .font(.footnote)
          .foregroundStyle(Theme.secondaryText)
      }
    }
    .padding(20)
    .frame(width: 440)
    .presentationBackground(Theme.surface)
  }

  private func emptyLine(_ point: Story.Point?) -> String {
    if point?.endsFlow == true { return "여기서 흐름이 끝납니다." }
    if let implicit = story.story.implicitNext(of: pointID) {
      return "고르지 않으면 장 안 순서대로 「\(implicit.title)」로 이어집니다."
    }
    return "고르지 않으면 장 안 순서대로 이어집니다. 지금은 뒤에 이어질 포인트가 없습니다."
  }

  private func labelBinding(_ index: Int) -> Binding<String> {
    Binding(
      get: {
        let next = story.story.point(pointID)?.next ?? []
        return next.indices.contains(index) ? next[index].label : ""
      },
      set: { text in
        var next = story.story.point(pointID)?.next ?? []
        guard next.indices.contains(index) else { return }
        next[index].label = text.replacingOccurrences(of: "\n", with: " ")
        story.setNext(pointID, to: next, debounce: true)
      })
  }
}

/// 새 장면(빈 그림, 명세 11단계)의 화면 비율. 고르면 바로 만든다.
struct StoryAspectPicker: View {
  let choose: (PictureAspect) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("화면 비율").font(.headline).foregroundStyle(Theme.text)
      HStack(spacing: 10) {
        ForEach(PictureAspect.allCases, id: \.self) { option in
          let size = option.canvasSize
          Button {
            choose(option)
          } label: {
            VStack(spacing: 8) {
              RoundedRectangle(cornerRadius: 2)
                .fill(Theme.tertiaryText.opacity(0.7))
                .aspectRatio(CGFloat(size.width) / CGFloat(size.height), contentMode: .fit)
                .frame(width: 44, height: 44)
              Text(option.label).font(.caption.monospacedDigit()).foregroundStyle(Theme.text)
            }
            .frame(width: 74)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised))
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel("화면 비율 \(option.label)")
        }
      }
      Text("화면 비율은 만든 뒤에 바꿀 수 없습니다.")
        .font(.caption).foregroundStyle(Theme.tertiaryText)
    }
    .padding(20)
    .presentationBackground(Theme.surface)
  }
}
