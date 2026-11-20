import FolioCore
import SwiftUI

/// 설정화의 비율 상태에서만 아래에 떠 있는 막대(명세 「화면 구성」·3단계):
/// 등신 · 체형 · 과장 · 프리셋 · 숫자로 고치기 · 기본값으로 · 비율 불러오기.
struct ProportionBar: View {
  @Bindable var model: EditorModel
  /// 등신 바꾸기 — 고친 비율을 버리게 되면 편집기 화면이 먼저 묻는다.
  let requestHeads: (Double) -> Void
  /// 「비율 불러오기」 파일 고르기는 편집기 화면이 띄운다(파일 고르기를 한 곳에 모아 둔다).
  let importFile: () -> Void
  @State private var showingNumbers = demoPopover("numbers")
  @State private var showingExaggeration = false
  @State private var confirmingReset = false
  @State private var naming = false
  @State private var newName = ""
  @State private var renaming: ProportionPreset?
  @State private var renameText = ""
  @State private var deleting: ProportionPreset?

  private var proportions: ProportionSet { model.character.proportions }

  var body: some View {
    ViewThatFits(in: .horizontal) {
      bar(compact: false)
      bar(compact: true)
    }
    .padding(.horizontal, EditorLayout.edge)
    .popover(isPresented: $showingNumbers) {
      ProportionNumbers(model: model)
        .frame(width: 380, height: 600)
    }
    .alert("고친 비율이 기본값으로 돌아갑니다", isPresented: $confirmingReset) {
      Button("기본값으로", role: .destructive) { model.resetProportions() }
      Button("취소", role: .cancel) {}
    } message: {
      Text("\(formatHeight(proportions.heads))등신의 기본 비율로 다시 깝니다. 비율은 되돌리기로 돌아오지 않습니다.")
    }
    .alert("새 프리셋", isPresented: $naming) {
      TextField("이름", text: $newName)
      Button("저장") {
        let name = newName
        Task { if let error = await model.savePreset(named: name) { model.message = error } }
      }
      Button("취소", role: .cancel) {}
    } message: {
      Text("지금 비율(등신·선·폭·팔·손·발)을 이 이름으로 저장합니다. 입히면 값이 복사되어, 나중에 프리셋을 고치거나 지워도 이미 입힌 캐릭터는 그대로입니다.")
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

  private func bar(compact: Bool) -> some View {
    HStack(spacing: compact ? 6 : 10) {
      headsMenu(compact)
      buildMenu(compact)
      exaggerationButton(compact)
      presetMenu(compact)
      action("숫자로 고치기", "number", compact) { showingNumbers = true }
      action("기본값으로", "arrow.counterclockwise", compact) { confirmingReset = true }
        .disabled(proportions.isDefault)
      action("비율 불러오기", "square.and.arrow.down", compact, importFile)
        .accessibilityHint("proportions.json을 골라 이 캐릭터의 비율로 씁니다. 규칙에 맞지 않는 파일은 읽지 않습니다.")
    }
    .padding(.horizontal, 10)
    .frame(height: EditorLayout.barHeight)
    .floatingPanel(cornerRadius: EditorLayout.barHeight / 2)
    .fixedSize()
  }

  private func headsMenu(_ compact: Bool) -> some View {
    Menu {
      ForEach(Format.headsOptions, id: \.self) { heads in
        Button {
          requestHeads(heads)
        } label: {
          checkLabel("\(formatHeight(heads))등신", heads == model.character.heads)
        }
      }
    } label: {
      ChipLabel(
        title: "등신", value: "\(formatHeight(model.character.heads))", systemImage: "figure.stand",
        compact: compact)
    }
  }

  private func buildMenu(_ compact: Bool) -> some View {
    Menu {
      ForEach(ProportionSet.Build.allCases, id: \.self) { build in
        Button {
          model.setBuild(build)
        } label: {
          checkLabel(build.label, build == proportions.build)
        }
      }
    } label: {
      ChipLabel(
        title: "체형", value: proportions.build.label, systemImage: "figure.arms.open",
        compact: compact)
    }
  }

  private func exaggerationButton(_ compact: Bool) -> some View {
    Button {
      showingExaggeration = true
    } label: {
      ChipLabel(
        title: "과장", value: "\(Int((proportions.exaggeration * 100).rounded()))%",
        systemImage: "wand.and.rays", compact: compact)
    }
    .popover(isPresented: $showingExaggeration) {
      ExaggerationSlider(
        value: proportions.exaggeration, onChange: model.dragExaggeration,
        onEnd: model.endProportionDrag
      )
      .frame(width: 320)
      .padding()
    }
  }

  private func presetMenu(_ compact: Bool) -> some View {
    let current = model.presets.presets.first { $0.proportions == proportions }
    return Menu {
      Button("지금 비율 저장…", systemImage: "plus") {
        newName = ""
        naming = true
      }
      if model.presets.presets.isEmpty {
        Text("저장한 프리셋이 없습니다")
      } else {
        Section("프리셋") {
          ForEach(model.presets.presets) { preset in
            Menu {
              Button("입히기", systemImage: "checkmark.circle") { model.applyPreset(preset.id) }
                .disabled(preset.proportions == proportions)
              Button("이름 바꾸기", systemImage: "pencil") {
                renameText = preset.name
                renaming = preset
              }
              Button("지우기", systemImage: "trash", role: .destructive) { deleting = preset }
            } label: {
              checkLabel(
                "\(preset.name) · \(formatHeight(preset.proportions.heads))등신",
                preset.proportions == proportions)
            }
          }
        }
      }
    } label: {
      ChipLabel(
        title: "프리셋", value: current?.name, systemImage: "bookmark", compact: compact)
    }
  }

  private func action(
    _ title: String, _ icon: String, _ compact: Bool, _ run: @escaping () -> Void
  ) -> some View {
    Button(action: run) {
      if compact {
        Label(title, systemImage: icon).labelStyle(.iconOnly)
      } else {
        Label(title, systemImage: icon)
      }
    }
    .buttonStyle(PillButtonStyle())
    .fixedSize()
  }
}

/// 「숫자로 고치기」: 값마다 슬라이더(끄는 동안 기초선이 따라온다)와 숫자 칸(셋째 자리까지).
struct ProportionNumbers: View {
  @Bindable var model: EditorModel

  var body: some View {
    let p = model.character.proportions
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        VStack(alignment: .leading, spacing: 4) {
          Text("비율 숫자로 고치기").font(.headline).foregroundStyle(Theme.text)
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
      }
      .padding(16)
    }
  }

  private func group(_ title: String, _ measures: [ProportionSet.Measure]) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
      ForEach(measures, id: \.self) { MeasureRow(model: model, measure: $0) }
    }
    .padding(12)
    .background(
      RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.raised))
  }
}

/// 값 하나: 슬라이더와 숫자 칸.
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

/// 「과장」: 어깨와 허리의 대비, 손발 크기, 다리 길이를 소년만화처럼 키운다(명세 「가이드 그림체」).
/// 설정화의 비율 상태와 장면의 몸 ▾가 함께 쓴다.
struct ExaggerationSlider: View {
  let value: Double
  /// 끄는 동안 — 가이드는 가벼운 미리보기로 따라온다.
  let onChange: @MainActor (Double) -> Void
  /// 손을 뗐을 때 — 정식 가이드로 다시 그린다.
  let onEnd: @MainActor () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("과장").font(.headline).foregroundStyle(Theme.text)
        Spacer()
        Text("\(Int((value * 100).rounded()))%").monospacedDigit().foregroundStyle(
          Theme.secondaryText)
      }
      Slider(value: Binding(get: { value }, set: { onChange($0) }), in: 0...1) { editing in
        if !editing { onEnd() }
      }
      Text("어깨와 허리의 대비, 손발 크기, 다리 길이를 키웁니다. 직접 고친 만큼은 그대로 남습니다.")
        .font(.caption)
        .foregroundStyle(Theme.secondaryText)
    }
  }
}
