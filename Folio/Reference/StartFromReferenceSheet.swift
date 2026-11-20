import FolioCore
import SwiftUI

/// 「이 구도로 시작하기」로 만들 스케치(명세 6단계).
struct ReferenceStartRequest: Sendable {
  enum Kind: Sendable { case world, story }

  var kind: Kind
  var name: String
  var aspect: FrameAspect
  var includesUnderlay: Bool
  var guide: ReferenceGuide
  var bookID: String
  var referenceID: String
  /// 스토리: 가장 큰 사람의 가장 가까운 포즈와 그렇게 보이는 방향.
  var motion: Motion?
  var direction: Double?
}

/// 참고 그림 보기 화면이 고른 일 — 보기 화면이 닫힌 뒤에 한다.
enum ReferenceAction: Sendable {
  case sketch(ReferenceStartRequest)
  /// 「이 비율로 캐릭터 만들기」.
  case character(name: String, proportions: ProportionSet)
}

/// 이름·화면 비율·밑깔림을 정해 그 탭의 새 스케치를 만든다 — 세계관 참고는 세계관 스케치, 스토리 참고는 스토리 스케치.
/// 다른 탭의 스케치는 만들지 않는다.
struct StartFromReferenceSheet: View {
  let image: ReferenceImage
  let bookID: String
  let kind: ReferenceKind
  let guide: ReferenceGuide
  /// 스토리: 그림 속 가장 큰 사람(마네킹을 그 포즈로 세운다).
  var pose: DrawnFigure?
  let onStart: (ReferenceStartRequest) -> Void
  @State private var name = ""
  @State private var aspect = FrameAspect.wide
  @State private var underlay = false
  @Environment(\.dismiss) private var dismiss

  private var isWorld: Bool { kind == .world }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        VStack(alignment: .leading, spacing: 6) {
          Text("이 구도로 시작하기").font(.title2.weight(.bold)).foregroundStyle(Theme.text)
          Text(isWorld ? "새 세계관 스케치를 만듭니다." : "새 스토리 스케치를 만듭니다.")
            .font(.subheadline).foregroundStyle(Theme.secondaryText)
        }
        field
        aspectPicker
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
            .disabled(SceneDocument.cleanedName(name) == nil)
        }
      }
      .padding(28)
    }
    .frame(width: 580)
    .frame(minHeight: 480)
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

  /// 새 스케치에 깔리는 것을 미리 보인다.
  private var carried: some View {
    let c = guide.composition
    var parts = ["구도선 \(c.grid.label)"]
    // 세계관 스케치는 읽은 소실점으로 원근 격자(명세 5단계)를 깐다. 못 찾았으면 처음 격자라고 알린다.
    if isWorld {
      parts.append(
        PerspectiveGrid(reading: c, canvas: aspect).map { "원근 격자(읽은 소실점, \($0.kind.label) 투시)" }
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
      Text("가이드에 깔리는 것").font(.subheadline).foregroundStyle(Theme.secondaryText)
      Text(parts.joined(separator: " · ")).font(.callout).foregroundStyle(Theme.text)
      if !isWorld {
        Text("카메라 처음 값: \(c.angle.label) · \(c.lens.label) · 기울기 \(tilt)° · 주인공 자리에 마네킹")
          .font(.callout).foregroundStyle(Theme.text)
        Text(
          pose.map {
            "마네킹 자세: 그림 속 가장 큰 사람에 가장 가까운 \($0.motion.label) · 방향 \(Int($0.direction.rounded()))°"
          }
            ?? "마네킹 자세: 그림에서 사람을 찾지 못해 기본 자세"
        )
        .font(.callout).foregroundStyle(Theme.text)
        Text("마네킹 비율은 기본값으로 서고, 스토리 안의 「몸 ▾」에서 고칩니다.")
          .font(.caption).foregroundStyle(Theme.tertiaryText)
      }
    }
  }

  private func start() {
    guard SceneDocument.cleanedName(name) != nil else { return }
    onStart(
      ReferenceStartRequest(
        kind: isWorld ? .world : .story, name: name, aspect: aspect, includesUnderlay: underlay,
        guide: guide, bookID: bookID, referenceID: image.id,
        motion: isWorld ? nil : pose?.motion, direction: isWorld ? nil : pose?.direction))
    dismiss()
  }
}
