import FolioCore
import SwiftUI

/// 「비율」 패널(명세 3단계). 「비율 고치기」를 켜면 사이드 패널에 레이어·브러시 대신 뜬다 — 그동안은 그리지 않으므로.
struct ProportionPanel: View {
  @Bindable var model: EditorModel
  /// 「비율 불러오기」 파일 고르기는 편집기 화면이 띄운다(파일 고르기를 한 곳에 모아 둔다).
  let importFile: () -> Void
  @State private var confirmingReset = false

  var body: some View {
    let p = model.character.proportions
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        VStack(alignment: .leading, spacing: 4) {
          HStack {
            Text("비율").font(.headline)
            Spacer()
            Button("기본값으로") { confirmingReset = true }
              .buttonStyle(.bordered)
              .controlSize(.small)
              .disabled(p.isDefault)
          }
          Text("\(formatHeight(p.heads))등신 · 턱 \(formatHeight(p.chin)) (늘 등신 − 1)")
            .font(.caption)
            .foregroundStyle(.secondary)
          Text("선과 정면 칸의 관절 손잡이를 펜슬로 끌거나 숫자로 고칩니다. 값은 머리 높이 배수, 발바닥이 0입니다.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        group("높이", [.shoulder, .crotch, .knee])
        group("폭 (좌우 관절 중심 사이)", [.shoulderWidth, .hipWidth])
        group("팔·손·발 (그리기 보조, 파일에 넣지 않음)", [.armReach, .hand, .foot])
        Divider()
        PresetSection(model: model)
        Divider()
        Button("비율 불러오기…", systemImage: "square.and.arrow.down") { importFile() }
          .buttonStyle(.bordered)
        Text("proportions.json을 골라 이 캐릭터의 비율로 씁니다. 규칙에 맞지 않는 파일은 읽지 않습니다.")
          .font(.caption)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(12)
    }
    .background(Color(uiColor: .systemBackground))
    .alert("고친 비율이 기본값으로 돌아갑니다", isPresented: $confirmingReset) {
      Button("기본값으로", role: .destructive) { model.resetProportions() }
      Button("취소", role: .cancel) {}
    } message: {
      Text("\(formatHeight(p.heads))등신의 기본 비율로 다시 깝니다. 비율은 되돌리기로 돌아오지 않습니다.")
    }
  }

  private func group(_ title: String, _ measures: [ProportionSet.Measure]) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.subheadline.weight(.semibold))
      ForEach(measures, id: \.self) { MeasureRow(model: model, measure: $0) }
    }
  }
}

/// 값 하나: 슬라이더(끄는 동안 기초선이 따라온다)와 숫자 칸(셋째 자리까지).
private struct MeasureRow: View {
  @Bindable var model: EditorModel
  let measure: ProportionSet.Measure
  @State private var text = ""
  @FocusState private var focused: Bool

  private var value: Double { model.character.proportions[measure] }

  var body: some View {
    let range = model.character.proportions.allowedRange(measure)
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        Text(measure.label)
        Spacer()
        TextField(measure.label, text: $text)
          .keyboardType(.decimalPad)
          .multilineTextAlignment(.trailing)
          .font(.body.monospacedDigit())
          .textFieldStyle(.roundedBorder)
          .frame(width: 84)
          .focused($focused)
          .onSubmit(commit)
      }
      // 이웃 선이 붙어 범위가 한 점이 되어도 슬라이더가 멈추지 않게 아주 조금 벌려 둔다(값은 set이 다시 끌어당긴다).
      Slider(
        value: Binding(get: { value }, set: { model.dragProportion(measure, to: $0) }),
        in: range.lowerBound...max(range.upperBound, range.lowerBound + 0.001)
      ) { editing in
        if !editing { model.endProportionDrag() }
      }
      Text("\(formatHeight(range.lowerBound)) ~ \(formatHeight(range.upperBound))")
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.secondary)
    }
    .onAppear { text = formatHeight(value) }
    .onChange(of: value) { if !focused { text = formatHeight(value) } }
    .onChange(of: focused) { if !focused { commit() } }
  }

  private func commit() {
    let typed = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
    if let number = Double(typed) { model.setProportion(measure, to: number) }
    text = formatHeight(value)
  }
}

/// 비율 프리셋: 지금 비율을 이름 붙여 저장하고, 입히고, 이름을 바꾸고, 지운다.
private struct PresetSection: View {
  @Bindable var model: EditorModel
  @State private var naming = false
  @State private var newName = ""
  @State private var renaming: ProportionPreset?
  @State private var renameText = ""
  @State private var deleting: ProportionPreset?

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text("프리셋").font(.headline)
        Spacer()
        Button("지금 비율 저장…", systemImage: "plus") {
          newName = ""
          naming = true
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
      }
      if model.presets.presets.isEmpty {
        Text("저장한 프리셋이 없습니다. 입히면 값이 복사되어, 나중에 프리셋을 고치거나 지워도 이미 입힌 캐릭터는 그대로입니다.")
          .font(.caption)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      ForEach(model.presets.presets) { row($0) }
    }
    .alert("새 프리셋", isPresented: $naming) {
      TextField("이름", text: $newName)
      Button("저장") {
        let name = newName
        Task { if let error = await model.savePreset(named: name) { model.message = error } }
      }
      Button("취소", role: .cancel) {}
    } message: {
      Text("지금 비율(등신·선·폭·팔·손·발)을 이 이름으로 저장합니다.")
    }
    .alert(
      "프리셋 이름",
      isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    ) {
      TextField("이름", text: $renameText)
      Button("바꾸기") {
        guard let preset = renaming else { return }
        let name = renameText
        Task {
          if let error = await model.renamePreset(preset.id, to: name) { model.message = error }
        }
      }
      Button("취소", role: .cancel) {}
    }
    .alert(
      "「\(deleting?.name ?? "")」 프리셋을 지울까요?",
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    ) {
      Button("지우기", role: .destructive) {
        guard let preset = deleting else { return }
        Task { await model.deletePreset(preset.id) }
      }
      Button("취소", role: .cancel) {}
    } message: {
      Text("이미 입힌 캐릭터의 비율은 바뀌지 않습니다.")
    }
  }

  private func row(_ preset: ProportionPreset) -> some View {
    let current = preset.proportions == model.character.proportions
    return HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 2) {
        Text(preset.name).lineLimit(1)
        Text("\(formatHeight(preset.proportions.heads))등신").font(.caption)
          .foregroundStyle(.secondary)
      }
      Spacer()
      if current {
        Image(systemName: "checkmark").foregroundStyle(.tint)
      }
      Button("입히기") { model.applyPreset(preset.id) }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(current)
      Menu {
        Button("이름 바꾸기", systemImage: "pencil") {
          renameText = preset.name
          renaming = preset
        }
        Button("지우기", systemImage: "trash", role: .destructive) { deleting = preset }
      } label: {
        Label("더 보기", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
      }
    }
    .padding(8)
    .background(
      current ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.08),
      in: RoundedRectangle(cornerRadius: 8))
  }
}
