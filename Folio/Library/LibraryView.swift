import FolioCore
import SwiftUI

/// 서재(명세 「서재와 책」): 어두운 바탕에 오래된 책 표지가 놓인다. 누르면 표지가 열리며 책 안으로 들어간다.
struct LibraryView: View {
  @Bindable var app: AppModel
  @State private var opening: Opening?
  @State private var editing: BookDraft?
  @State private var deleting: Book?

  /// 열리는 중인 책과, 누른 자리(서재 좌표).
  struct Opening {
    let book: Book
    let from: CGRect
    var progress: Double = 0
  }

  var body: some View {
    GeometryReader { geo in
      ZStack {
        ScrollView {
          VStack(alignment: .leading, spacing: 28) {
            header
            if app.library.books.isEmpty {
              empty
            } else {
              shelf(width: geo.size.width)
            }
          }
          .padding(.horizontal, 32)
          .padding(.top, 20)
          .padding(.bottom, 48)
        }
        .scrollIndicators(.hidden)
        if let opening {
          BookOpeningView(
            book: opening.book, from: opening.from, container: geo.size,
            progress: opening.progress
          )
          .allowsHitTesting(false)
          // 겹쳐 놓은 다음 화면에서 움직여야 처음 자리(0)부터 이어진다 — 놓으면서 바로 바꾸면 끝 장면으로 나타난다.
          .onAppear { animateOpening(opening.book) }
        }
      }
      .coordinateSpace(name: "library")
    }
    .background(Theme.background)
    .sheet(item: $editing) { draft in
      BookSheet(app: app, draft: draft)
    }
    .alert(
      "「\(deleting?.title ?? "")」을 지울까요?",
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    ) {
      Button("책 삭제", role: .destructive) {
        guard let book = deleting else { return }
        Task { await app.deleteBook(book.id) }
      }
      Button("취소", role: .cancel) {}
    } message: {
      Text(
        "책 안의 설정(캐릭터·미술·메카·소품)과 장면, 이어 둔 스토리가 모두 지워지고 되돌릴 수 없습니다."
          + " 교환 폴더에 추출한 파일과 스토리 파일 원본은 남습니다.")
    }
  }

  private var header: some View {
    HStack(alignment: .firstTextBaseline) {
      VStack(alignment: .leading, spacing: 4) {
        Text("서재").font(.largeTitle.weight(.bold)).foregroundStyle(Theme.text)
        Text(app.library.books.isEmpty ? "책이 없습니다" : "책 \(app.library.books.count)권")
          .font(.subheadline).foregroundStyle(Theme.secondaryText)
      }
      Spacer()
      Button("새 책", systemImage: "plus") { editing = BookDraft() }
        .buttonStyle(PillButtonStyle(prominent: true))
    }
  }

  private var empty: some View {
    VStack(spacing: 14) {
      Text("책 하나가 작품(세계) 하나입니다").font(.headline).foregroundStyle(Theme.text)
      Text("새 책을 만들고, 그 안에 캐릭터·미술·메카·소품 설정과 장면을 그리고 스토리를 정리해 봅니다.")
        .font(.subheadline).foregroundStyle(Theme.secondaryText)
      Button("새 책") { editing = BookDraft() }
        .buttonStyle(PillButtonStyle(prominent: true))
        .padding(.top, 6)
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 120)
  }

  private func shelf(width: CGFloat) -> some View {
    // 11인치 세로에서 세 권, 13인치 가로에서 다섯 권이 한 줄에 놓인다.
    let columns = max(2, min(6, Int((width - 64 + 40) / 230)))
    return LazyVGrid(
      columns: Array(
        repeating: GridItem(.flexible(), spacing: 40, alignment: .top), count: columns),
      alignment: .leading, spacing: 44
    ) {
      ForEach(app.library.books) { book in
        bookCell(book)
      }
    }
  }

  private func bookCell(_ book: Book) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      GeometryReader { g in
        BookCover(title: book.title, cover: book.cover, id: book.id)
          .opacity(opening?.book.id == book.id ? 0 : 1)
          .contentShape(Rectangle())
          .onTapGesture { open(book, from: g.frame(in: .named("library"))) }
          .contextMenu {
            Button("이름·표지 바꾸기", systemImage: "pencil") { editing = BookDraft(book) }
            Button("삭제", systemImage: "trash", role: .destructive) { deleting = book }
          }
      }
      .aspectRatio(BookCover.aspect, contentMode: .fit)
      VStack(alignment: .leading, spacing: 2) {
        Text(book.title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
          .lineLimit(1)
        Text(countLine(book)).font(.caption).foregroundStyle(Theme.tertiaryText).lineLimit(1)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { open(book, from: .zero) }
  }

  private func countLine(_ book: Book) -> String {
    guard let c = app.counts[book.id] else { return " " }
    // 다섯 가지를 다 적으면 책 폭(11인치 세로 약 190pt)을 넘어 잘린다 — 담긴 것만 적는다.
    let parts = [
      ("캐릭터", c.characters), ("미술", c.worlds), ("메카", c.mecha), ("소품", c.props),
      ("장면", c.stories),
    ].filter { $0.1 > 0 }.map { "\($0.0) \($0.1)" }
    return parts.isEmpty ? "빈 책" : parts.joined(separator: " · ")
  }

  private func open(_ book: Book, from frame: CGRect) {
    guard opening == nil else { return }
    opening = Opening(book: book, from: frame)
  }

  private func animateOpening(_ book: Book) {
    withAnimation(.timingCurve(0.45, 0, 0.25, 1, duration: 1.25)) {
      opening?.progress = 1
    } completion: {
      Task {
        await app.openBook(book.id)
        opening = nil
      }
    }
  }

}

/// 책이 열리는 동작: 누른 자리에서 가운데로 커지며 오고, 표지가 왼쪽 가장자리를 축으로 넘어가 첫 장이 보인 뒤, 그 안으로 들어간다.
struct BookOpeningView: View, Animatable {
  let book: Book
  let from: CGRect
  let container: CGSize
  var progress: Double

  var animatableData: Double {
    get { progress }
    set { progress = newValue }
  }

  private func phase(_ a: Double, _ b: Double) -> Double {
    let t = min(max((progress - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)
  }

  var body: some View {
    let move = phase(0, 0.42)
    let open = phase(0.22, 0.82)
    let enter = phase(0.78, 1)
    let height = min(container.height * 0.62, container.width * 0.42 / BookCover.aspect)
    let target = CGSize(width: height * BookCover.aspect, height: height)
    let start =
      from == .zero
      ? CGRect(origin: CGPoint(x: container.width / 2, y: container.height / 2), size: .zero) : from
    let w = start.width + (target.width - start.width) * move
    let h = start.height + (target.height - start.height) * move
    // 표지가 왼쪽으로 넘어가면서 펼친 두 면의 가운데가 화면 가운데에 오도록 오른쪽으로 비킨다.
    let centerX = start.midX + (container.width / 2 - start.midX) * move + w / 2 * open
    let centerY = start.midY + (container.height / 2 - start.midY) * move
    let angle = -172 * open
    ZStack {
      Theme.background.opacity(0.94 * min(1, progress * 2.5))
      ZStack {
        TitlePage(title: book.title)
          .frame(width: w * 0.97, height: h * 0.98)
          .offset(x: w * 0.015)
        Group {
          if angle > -90 {
            CoverFace(title: book.title, cover: book.cover, seed: CoverPalette.seed(book.id))
          } else {
            CoverInside(cover: book.cover).scaleEffect(x: -1)
          }
        }
        .frame(width: w, height: h)
        .rotation3DEffect(
          .degrees(angle), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.45)
      }
      .frame(width: w, height: h)
      .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
      .scaleEffect(1 + enter * 0.9)
      .opacity(1 - enter)
      .position(x: centerX, y: centerY)
    }
    .frame(width: container.width, height: container.height)
  }
}

/// 새 책·책 고치기 창에서 고치는 값.
struct BookDraft: Identifiable {
  let id = UUID()
  var bookID: String?
  var title: String
  var cover: CoverColor

  init(title: String = "", cover: CoverColor = .rust) {
    self.title = title
    self.cover = cover
  }

  init(_ book: Book) {
    bookID = book.id
    title = book.title
    cover = book.cover
  }
}

/// 새 책(제목·표지 색), 그리고 길게 눌러 여는 이름·표지 바꾸기.
struct BookSheet: View {
  @Bindable var app: AppModel
  @State var draft: BookDraft
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 22) {
      Text(draft.bookID == nil ? "새 책" : "책 고치기")
        .font(.title2.weight(.bold)).foregroundStyle(Theme.text)
      VStack(alignment: .leading, spacing: 8) {
        Text("제목").font(.subheadline).foregroundStyle(Theme.secondaryText)
        TextField("예: 바다 끝 등대", text: $draft.title)
          .font(.title3)
          .padding(.horizontal, 14)
          .frame(height: 48)
          .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised))
          .submitLabel(.done)
          .onSubmit(save)
      }
      VStack(alignment: .leading, spacing: 10) {
        Text("표지").font(.subheadline).foregroundStyle(Theme.secondaryText)
        HStack(spacing: 14) {
          ForEach(CoverColor.allCases, id: \.self) { cover in
            Button {
              draft.cover = cover
            } label: {
              VStack(spacing: 8) {
                BookCover(
                  title: draft.title.isEmpty ? "제목" : draft.title, cover: cover,
                  id: draft.bookID ?? "새 책", showsPages: false
                )
                .frame(height: 112)
                .padding(4)
                .overlay(
                  RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color.white, lineWidth: draft.cover == cover ? 2 : 0))
                Text(cover.label).font(.caption)
                  .foregroundStyle(draft.cover == cover ? Theme.text : Theme.secondaryText)
              }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(cover.label) 표지")
            .accessibilityAddTraits(draft.cover == cover ? .isSelected : [])
          }
        }
      }
      if let error {
        Text(error).font(.callout).foregroundStyle(Theme.danger)
      }
      HStack {
        Spacer()
        Button("취소") { dismiss() }
          .buttonStyle(PillButtonStyle())
        Button(draft.bookID == nil ? "만들기" : "바꾸기") { save() }
          .buttonStyle(PillButtonStyle(prominent: true))
          .disabled(Library.cleanedTitle(draft.title) == nil)
      }
    }
    .padding(28)
    .frame(width: 560)
    .background(Theme.surface)
    .presentationBackground(Theme.surface)
  }

  private func save() {
    let draft = draft
    Task {
      let failure =
        if let id = draft.bookID {
          await app.editBook(id, title: draft.title, cover: draft.cover)
        } else {
          await app.createBook(title: draft.title, cover: draft.cover)
        }
      if let failure {
        error = failure
      } else {
        dismiss()
      }
    }
  }
}
