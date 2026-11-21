import FolioCore
import SwiftUI

/// 놓기 상태의 아래 막대(명세 9단계 「놓기」): 좌우 뒤집기 · 처음 자리로 · 취소 · 놓기.
struct PlacementBar: View {
  @Bindable var model: EditorModel

  var body: some View {
    // 11인치 세로처럼 좁으면 뒤집기·처음 자리로는 아이콘만 둔다.
    ViewThatFits(in: .horizontal) {
      bar(compact: false)
      bar(compact: true)
    }
    .disabled(model.isBaking)
  }

  private func bar(compact: Bool) -> some View {
    HStack(spacing: 8) {
      tool(
        "좌우 뒤집기", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right",
        compact: compact
      ) {
        model.flipPlacement()
      }
      tool("처음 자리로", systemImage: "arrow.counterclockwise", compact: compact) {
        model.resetPlacement()
      }
      Capsule().fill(Theme.hairline).frame(width: 1, height: 24)
      Button("취소") { model.cancelPlacing() }
        .buttonStyle(PillButtonStyle())
      Button {
        Task { await model.commitPlacing() }
      } label: {
        HStack(spacing: 6) {
          if model.isBaking { ProgressView().controlSize(.small).tint(.black) }
          Text("놓기")
        }
      }
      .buttonStyle(PillButtonStyle(prominent: true))
    }
    .padding(.horizontal, 12)
    .frame(height: EditorLayout.barHeight)
    .floatingPanel(cornerRadius: EditorLayout.barHeight / 2)
    .fixedSize()
  }

  @ViewBuilder
  private func tool(
    _ title: String, systemImage: String, compact: Bool, action: @escaping () -> Void
  ) -> some View {
    if compact {
      Button(title, systemImage: systemImage, action: action)
        .buttonStyle(IconButtonStyle(size: 40))
    } else {
      Button(action: action) {
        Label(title, systemImage: systemImage)
      }
      .buttonStyle(PillButtonStyle())
    }
  }
}

/// 닫힌 올가미 옆의 작은 막대(명세 9·10단계): 안쪽 지우기 · 바깥 지우기 · 이 안에만 그리기 · 옮기기 · 복제 · 취소.
/// 놓일 자리(왼쪽 막대와 오른쪽 가장자리 사이)에 글자가 다 들어가지 않으면(11인치 세로 등) 아이콘만 둔다.
struct LassoBar: View {
  @Bindable var model: EditorModel
  /// 닫힌 올가미의 화면 사각형(캔버스 뷰 좌표).
  let frame: CGRect
  let area: CGSize
  /// 실제로 그려진 막대 크기 — 놓을 자리를 셈한다. 처음에는 대략의 값.
  @State private var size = CGSize(width: 560, height: 52)

  static let height: CGFloat = 52
  /// 올가미와 막대 사이.
  private static let gap: CGFloat = 14
  /// 왼쪽 막대와 이 막대 사이 — 붙어 있으면 한 덩어리로 보인다.
  private static let railGap: CGFloat = 8

  private enum Action: CaseIterable {
    case eraseInside, eraseOutside, paintInside, move, duplicate

    var title: String {
      switch self {
      case .eraseInside: "안쪽 지우기"
      case .eraseOutside: "바깥 지우기"
      case .paintInside: "이 안에만 그리기"
      case .move: "옮기기"
      case .duplicate: "복제"
      }
    }

    var icon: String {
      switch self {
      case .eraseInside: "eraser.fill"
      case .eraseOutside: "eraser.line.dashed"
      case .paintInside: "square.dashed"
      case .move: "arrow.up.and.down.and.arrow.left.and.right"
      case .duplicate: "plus.square.on.square"
      }
    }
  }

  var body: some View {
    let room = max(
      area.width - EditorLayout.canvasInsets.left - Self.railGap - EditorLayout.edge, 0)
    ViewThatFits(in: .horizontal) {
      bar(compact: false)
      bar(compact: true)
    }
    .onGeometryChange(for: CGSize.self, of: { $0.size }) { size = $0 }
    .frame(maxWidth: room)
    .position(Self.center(beside: frame, in: area, size: size))
    .disabled(model.isLassoBusy)
  }

  private func bar(compact: Bool) -> some View {
    HStack(spacing: compact ? 2 : 6) {
      ForEach(Action.allCases, id: \.self) { action in
        if compact {
          Button(action.title, systemImage: action.icon) { run(action) }
            .buttonStyle(IconButtonStyle(selected: true, size: 40))
        } else {
          Button(action.title) { run(action) }
            .buttonStyle(PillButtonStyle(prominent: true))
        }
        if action == .eraseOutside || action == .paintInside {
          Capsule().fill(Theme.hairline).frame(width: 1, height: 24)
        }
      }
      Capsule().fill(Theme.hairline).frame(width: 1, height: 24)
      if compact {
        Button("취소", systemImage: "xmark") { model.cancelLasso() }
          .buttonStyle(IconButtonStyle(size: 40))
      } else {
        Button("취소") { model.cancelLasso() }
          .buttonStyle(PillButtonStyle())
      }
    }
    .padding(.horizontal, 8)
    .frame(height: Self.height)
    .floatingPanel(cornerRadius: Self.height / 2)
    .fixedSize()
  }

  private func run(_ action: Action) {
    Task {
      switch action {
      case .eraseInside: await model.eraseLasso(.inside)
      case .eraseOutside: await model.eraseLasso(.outside)
      case .paintInside: await model.paintInsideLasso()
      case .move: await model.liftLasso(duplicate: false)
      case .duplicate: await model.liftLasso(duplicate: true)
      }
    }
  }

  /// 올가미 아래에 놓고, 자리가 없으면 위에, 그것도 없으면 올가미 안쪽 아래 끝에 놓는다. 화면 밖이나 왼쪽 막대 위로는 가지 않는다.
  static func center(beside frame: CGRect, in area: CGSize, size: CGSize) -> CGPoint {
    let half = CGSize(width: size.width / 2, height: size.height / 2)
    let top = EditorLayout.canvasInsets.top + half.height
    let bottom = area.height - EditorLayout.edge - half.height
    let below = frame.maxY + gap + half.height
    let above = frame.minY - gap - half.height
    let y: CGFloat
    if below <= bottom {
      y = below
    } else if above >= top {
      y = above
    } else {
      y = min(max(frame.maxY - gap - half.height, top), bottom)
    }
    let left = EditorLayout.canvasInsets.left + railGap + half.width
    let right = area.width - EditorLayout.edge - half.width
    let x = left <= right ? min(max(frame.midX, left), right) : area.width / 2
    return CGPoint(x: x, y: y)
  }
}

/// 「그림 넣기 ▾ › 참고 스케치에서」: 그 책의 같은 탭 참고 그림을 카드로 보이고 하나 고른다(원본 그림 전체를 넣는다).
struct ReferencePickSheet: View {
  @Bindable var library: ReferenceLibraryModel
  let kind: ReferenceKind
  let onPick: (ReferenceImage) -> Void
  @Environment(\.dismiss) private var dismiss

  private var pictures: [ReferenceImage] { library.images.filter { $0.kind == kind } }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Text("참고 스케치에서").font(.title2.weight(.bold)).foregroundStyle(Theme.text)
          Text("\(kind.label) 참고 그림을 하나 고르면 원본 그림 전체를 넣습니다.")
            .font(.subheadline).foregroundStyle(Theme.secondaryText)
        }
        Spacer()
        Button("취소") { dismiss() }
          .buttonStyle(PillButtonStyle())
      }
      .padding(24)
      if pictures.isEmpty {
        Text("이 책에 \(kind.label) 참고 그림이 없습니다. 책의 「참고 스케치」에서 담아 두세요.")
          .font(.subheadline).foregroundStyle(Theme.secondaryText)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .padding(.horizontal, 24)
      } else {
        ScrollView {
          LazyMasonry(items: pictures, columns: 4, spacing: 14, aspect: { $0.aspect }) { image in
            card(image)
          }
          .padding(.horizontal, 24)
          .padding(.bottom, 24)
        }
      }
    }
    .frame(width: 640)
    .frame(minHeight: 560)
    .background(Theme.surface)
    .presentationBackground(Theme.surface)
  }

  private func card(_ image: ReferenceImage) -> some View {
    let url = library.bookID.flatMap {
      library.store.folder.referenceDir(bookID: $0, id: image.id)
    }?
    .appending(path: ReferenceImage.thumbnailFileName)
    return VStack(alignment: .leading, spacing: 4) {
      ReferenceCardImage(url: url, stamp: 0, aspect: image.aspect)
      Text(image.name).font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
    }
    .contentShape(Rectangle())
    .onTapGesture { pick(image) }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { pick(image) }
  }

  private func pick(_ image: ReferenceImage) {
    dismiss()
    onPick(image)
  }
}
