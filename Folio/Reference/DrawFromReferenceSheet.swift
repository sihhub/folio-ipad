import FolioCore
import SwiftUI

/// 「이 그림으로 그리기」로 만들 스케치(명세 9단계 「그림 넣기」). 그 탭의 새 스케치를 만들고 그림을 넣는 「놓기」로 연다.
struct DrawFromReferenceRequest: Sendable {
  var kind: ReferenceKind
  var name: String
  /// 미술·장면.
  var aspect: FrameAspect
  /// 메카·소품(가장 긴 변, m).
  var size: Double
  var bookID: String
  var referenceID: String
  /// 레이어 이름 「그림 · <이름>」의 이름 — 참고 그림 이름.
  var pictureName: String
}

/// 이름과 탭마다 하나(미술·장면은 화면 비율, 메카·소품은 크기)를 정해 그 탭의 새 스케치를 만든다. 캐릭터는 고를 것이 없다.
struct DrawFromReferenceSheet: View {
  @Bindable var app: AppModel
  let image: ReferenceImage
  let bookID: String
  let onStart: (DrawFromReferenceRequest) -> Void
  @State private var name = ""
  @State private var aspect = FrameAspect.wide
  @State private var size: Double?
  @State private var error: String?
  @State private var checking = false
  @Environment(\.dismiss) private var dismiss

  private var kind: ReferenceKind { image.kind ?? .story }

  /// 메카·소품 문서 종류.
  private var designKind: DesignKind? {
    switch kind {
    case .mecha: .mecha
    case .prop: .prop
    default: nil
    }
  }

  private var sketchLabel: String {
    switch kind {
    case .character: "캐릭터 설정화"
    case .world: "미술 설정"
    case .mecha: "메카 설정"
    case .prop: "소품 설정"
    case .story: "장면"
    }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        VStack(alignment: .leading, spacing: 6) {
          Text("이 그림으로 그리기").font(.title2.weight(.bold)).foregroundStyle(Theme.text)
          Text("새 \(withObject(sketchLabel)) 만들고, 이 그림을 넣어 자리를 잡습니다.")
            .font(.subheadline).foregroundStyle(Theme.secondaryText)
        }
        field
        options
        if let error {
          Text(error).font(.callout).foregroundStyle(Theme.danger)
        }
        HStack {
          Spacer()
          Button("취소") { dismiss() }
            .buttonStyle(PillButtonStyle())
          Button("만들기", action: start)
            .buttonStyle(PillButtonStyle(prominent: true))
            .disabled(SceneDocument.cleanedName(name) == nil || checking)
        }
      }
      .padding(28)
    }
    .scrollBounceBehavior(.basedOnSize)
    .frame(width: 580)
    .background(Theme.surface)
    .presentationBackground(Theme.surface)
    .onAppear {
      if name.isEmpty { name = image.name }
      aspect = .nearest(to: image.aspect)
    }
  }

  private var field: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("이름").font(.subheadline).foregroundStyle(Theme.secondaryText)
      TextField("이름", text: $name)
        .font(.title3)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised))
        .submitLabel(.done)
        .onSubmit(start)
      if kind == .character {
        Text("교환 폴더 안의 캐릭터 폴더 이름이 됩니다. 앱 전체에서 하나만 쓸 수 있습니다.")
          .font(.caption).foregroundStyle(Theme.tertiaryText)
      }
    }
  }

  @ViewBuilder private var options: some View {
    switch kind {
    case .character:
      Text("비율은 기본값(\(formatHeight(Format.headsDefault))등신)으로 깔립니다. 만든 뒤 「비율」에서 고칩니다.")
        .font(.callout).foregroundStyle(Theme.secondaryText)
    case .world, .story:
      VStack(alignment: .leading, spacing: 10) {
        Text("화면 비율").font(.subheadline).foregroundStyle(Theme.secondaryText)
        AspectCapsules(selection: $aspect)
        Text(
          kind == .world
            ? "그림에 가장 가까운 비율을 먼저 골라 두었습니다. 기본 세계 없이 「빈 땅」으로 만들고 그리기 상태로 엽니다."
            : "그림에 가장 가까운 비율을 먼저 골라 두었습니다. 그리기 상태로 열고, 스토리의 「포인트 없는 장면」에 들어갑니다."
        )
        .font(.caption).foregroundStyle(Theme.tertiaryText)
        .fixedSize(horizontal: false, vertical: true)
      }
    case .mecha, .prop:
      if let designKind {
        VStack(alignment: .leading, spacing: 10) {
          Text("크기 (가장 긴 변)").font(.subheadline).foregroundStyle(Theme.secondaryText)
          DesignSizeCapsules(
            selection: Binding(get: { size ?? designKind.defaultSize }, set: { size = $0 }))
        }
      }
    }
  }

  /// 캐릭터 이름은 먼저 확인한다 — 보기 화면이 닫힌 뒤에 만들기 때문에, 그때 실패하면 다시 고칠 곳이 없다.
  private func start() {
    guard !checking, let cleaned = SceneDocument.cleanedName(name) else { return }
    let request = DrawFromReferenceRequest(
      kind: kind, name: cleaned, aspect: aspect, size: size ?? designKind?.defaultSize ?? 1,
      bookID: bookID, referenceID: image.id, pictureName: image.name)
    guard kind == .character else {
      onStart(request)
      dismiss()
      return
    }
    checking = true
    Task {
      let problem = await app.characterNameProblem(cleaned)
      checking = false
      if let problem {
        error = problem
        return
      }
      onStart(request)
      dismiss()
    }
  }
}

/// 「설정을」 · 「설정화를」 — 끝 글자에 받침이 있으면 「을」, 없으면 「를」.
private func withObject(_ word: String) -> String {
  guard let last = word.unicodeScalars.last, (0xAC00...0xD7A3).contains(last.value) else {
    return word + "을"
  }
  return word + ((last.value - 0xAC00) % 28 == 0 ? "를" : "을")
}

/// 화면 비율 캡슐(장면·미술을 참고 그림에서 만들 때).
struct AspectCapsules: View {
  @Binding var selection: FrameAspect

  var body: some View {
    HStack(spacing: 8) {
      ForEach(FrameAspect.allCases, id: \.self) { option in
        let selected = selection == option
        Button {
          selection = option
        } label: {
          Text(option.label).font(.subheadline.monospacedDigit().weight(.semibold))
            .foregroundStyle(selected ? Color.black : Theme.secondaryText)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(Capsule().fill(selected ? Color.white : Theme.raised))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("화면 비율 \(option.label)")
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
  }
}

/// 메카·소품 크기 캡슐(가장 긴 변, 명세 8단계의 값).
struct DesignSizeCapsules: View {
  @Binding var selection: Double

  var body: some View {
    HStack(spacing: 8) {
      ForEach(DesignSize.options, id: \.self) { option in
        let selected = selection == option
        Button {
          selection = option
        } label: {
          Text(DesignSize.label(option))
            .font(.callout.monospacedDigit().weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? Color.black : Theme.secondaryText)
            .lineLimit(1)
            .fixedSize()
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(Capsule().fill(selected ? Color.white : Theme.raised))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("크기 \(DesignSize.label(option))")
        .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }
  }
}
