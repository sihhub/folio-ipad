import FolioCore
import SwiftUI

/// 「이 구도로 시작하기」로 만들 스케치(명세 6단계).
struct ReferenceStartRequest: Sendable {
  enum Kind: Sendable { case world, story }

  var kind: Kind
  var name: String
  var aspect: FrameAspect
  /// 스토리 스케치의 캐릭터.
  var characterID: String?
  var includesUnderlay: Bool
  var guide: ReferenceGuide
  var bookID: String
  var referenceID: String
  /// 「이 자세로 시작하기」의 모션과 카메라 방향.
  var motion: Motion?
  var direction: Double?
}

/// 참고 그림 보기 화면이 고른 일 — 보기 화면이 닫힌 뒤에 한다.
enum ReferenceAction: Sendable {
  case sketch(ReferenceStartRequest)
  /// 「이 비율로 캐릭터 만들기」.
  case character(name: String, proportions: ProportionSet)
}

/// 세계관·스토리 스케치 가운데 고르고(스토리는 캐릭터도), 이름·화면 비율·밑깔림을 정한다.
/// `pose`가 있으면 「이 자세로 시작하기」 — 스토리 스케치만 만든다.
struct StartFromReferenceSheet: View {
  @Bindable var app: AppModel
  let image: ReferenceImage
  let bookID: String
  let guide: ReferenceGuide
  var pose: MotionMatch?
  let onStart: (ReferenceStartRequest) -> Void
  @State private var kind = ReferenceStartRequest.Kind.world
  @State private var name = ""
  @State private var aspect = FrameAspect.wide
  @State private var characterID: String?
  @State private var underlay = false
  @Environment(\.dismiss) private var dismiss

  private var characters: [SketchCard] { app.contents.characters }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        Text(pose == nil ? "이 구도로 시작하기" : "이 자세로 시작하기").font(.title2.weight(.bold))
          .foregroundStyle(Theme.text)
        if pose == nil { kindPicker }
        field
        aspectPicker
        if kind == .story { characterPicker }
        carried
        Toggle(isOn: $underlay) {
          VStack(alignment: .leading, spacing: 3) {
            Text("참고 그림을 밑깔림으로 깔기").foregroundStyle(Theme.text)
            Text("맨 아래 잠긴 레이어로 옅게 깔립니다. 레이어에서 숨기고 불투명도를 바꿀 수 있고, 추출에는 들어가지 않습니다.")
              .font(.caption).foregroundStyle(Theme.tertiaryText)
          }
        }
        HStack {
          Spacer()
          Button("취소") { dismiss() }
            .buttonStyle(PillButtonStyle())
          Button("만들기") { start() }
            .buttonStyle(PillButtonStyle(prominent: true))
            .disabled(!canStart)
        }
      }
      .padding(28)
    }
    .frame(width: 580)
    .frame(minHeight: 560)
    .background(Theme.surface)
    .presentationBackground(Theme.surface)
    .onAppear {
      if name.isEmpty { name = image.name }
      if pose != nil { kind = .story }
      aspect = .nearest(to: image.aspect)
      if characterID == nil { characterID = characters.first.flatMap(characterIDOf) }
    }
  }

  private var canStart: Bool {
    SceneDocument.cleanedName(name) != nil && (kind == .world || characterID != nil)
  }

  private var kindPicker: some View {
    Picker("만들 스케치", selection: $kind) {
      Text("세계관 스케치").tag(ReferenceStartRequest.Kind.world)
      Text("스토리 스케치").tag(ReferenceStartRequest.Kind.story)
    }
    .pickerStyle(.segmented)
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
    }
  }

  private var aspectPicker: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("화면 비율").font(.subheadline).foregroundStyle(Theme.secondaryText)
      HStack(spacing: 8) {
        ForEach(FrameAspect.allCases, id: \.self) { option in
          let selected = aspect == option
          Button {
            aspect = option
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
      Text("참고 그림 비율에 가장 가까운 것을 먼저 골라 두었습니다. 비율이 다르면 그림이 화면을 덮게 놓고 넘치는 쪽을 자릅니다.")
        .font(.caption).foregroundStyle(Theme.tertiaryText)
    }
  }

  private var characterPicker: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("캐릭터").font(.subheadline).foregroundStyle(Theme.secondaryText)
      if characters.isEmpty {
        Text("이 책에 캐릭터가 없습니다. 먼저 캐릭터 스케치를 만드세요.")
          .font(.callout).foregroundStyle(Theme.secondaryText)
      } else {
        ScrollView(.horizontal) {
          HStack(spacing: 8) {
            ForEach(characters) { card in
              let id = characterIDOf(card)
              let selected = id != nil && id == characterID
              Button {
                characterID = id
              } label: {
                Text(card.name).font(.subheadline.weight(.semibold))
                  .foregroundStyle(selected ? Color.black : Theme.secondaryText)
                  .padding(.horizontal, 14)
                  .frame(height: 36)
                  .background(Capsule().fill(selected ? Color.white : Theme.raised))
                  .contentShape(Capsule())
              }
              .buttonStyle(.plain)
              .accessibilityLabel("캐릭터 \(card.name)")
              .accessibilityAddTraits(selected ? .isSelected : [])
            }
          }
        }
        .scrollIndicators(.hidden)
      }
    }
  }

  /// 새 스케치에 깔리는 것을 미리 보인다.
  private var carried: some View {
    let c = guide.composition
    var parts = ["구도선 \(c.grid.label)"]
    // 세계관 스케치는 읽은 소실점으로 원근 격자(명세 5단계)를 깐다. 못 찾았으면 처음 격자라고 알린다.
    let worldGrid = kind == .world ? PerspectiveGrid(reading: c, canvas: aspect) : nil
    if kind == .world {
      parts.append(
        worldGrid.map { "원근 격자(읽은 소실점, \($0.kind.label) 투시)" }
          ?? "원근 격자(소실점을 찾지 못해 처음 격자)")
    } else {
      if guide.shows.contains(.horizon), c.horizon != nil { parts.append("지평선") }
      if guide.shows.contains(.perspective), !c.countedVanishingPoints.isEmpty {
        parts.append("소실점 원근선")
      }
    }
    if guide.shows.contains(.buildings), !(c.buildingLines ?? []).isEmpty { parts.append("건물 선") }
    if guide.shows.contains(.subject) { parts.append("주인공 자리") }
    let tilt = Int((c.horizon?.tilt ?? 0).rounded())
    return VStack(alignment: .leading, spacing: 4) {
      if let pose {
        Text("자세").font(.subheadline).foregroundStyle(Theme.secondaryText)
        Text("가장 가까운 모션 \(pose.motion.label) · 방향 \(Int(pose.direction.rounded()))°")
          .font(.callout).foregroundStyle(Theme.text)
          .padding(.bottom, 6)
      }
      Text("가이드에 깔리는 것").font(.subheadline).foregroundStyle(Theme.secondaryText)
      Text(parts.joined(separator: " · ")).font(.callout).foregroundStyle(Theme.text)
      if kind == .story {
        let place = pose == nil ? "주인공 자리에 마네킹" : "그림 속 사람 자리에 마네킹"
        Text("카메라 처음 값: \(c.angle.label) · \(c.lens.label) · 기울기 \(tilt)° · \(place)")
          .font(.callout).foregroundStyle(Theme.text)
      }
    }
  }

  private func characterIDOf(_ card: SketchCard) -> String? {
    if case .character(let id) = card.ref { return id }
    return nil
  }

  private func start() {
    guard canStart else { return }
    onStart(
      ReferenceStartRequest(
        kind: kind, name: name, aspect: aspect, characterID: kind == .story ? characterID : nil,
        includesUnderlay: underlay, guide: guide, bookID: bookID, referenceID: image.id,
        motion: pose?.motion, direction: pose?.direction))
    dismiss()
  }
}
