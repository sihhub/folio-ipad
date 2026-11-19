import FolioCore
import SwiftUI

/// 「이 비율로 캐릭터 만들기」(명세 6단계 「캐릭터 그림 읽기」): 잰 등신·선 높이로 새 캐릭터(설정화)를 만든다.
/// 범위 규칙(3단계)을 넘는 값은 끝으로 끌어당기고, 무엇을 끌어당겼는지 만들기 전에 보인다.
struct CharacterFromReferenceSheet: View {
  @Bindable var app: AppModel
  let measurement: HeightMeasurement
  let onCreate: (String, ProportionSet) -> Void
  @State private var name = ""
  @State private var error: String?
  @State private var checking = false
  @Environment(\.dismiss) private var dismiss

  private var result: (proportions: ProportionSet, pulled: [String]) {
    ProportionSet.measured(measurement)
  }

  var body: some View {
    let (proportions, pulled) = result
    VStack(alignment: .leading, spacing: 22) {
      Text("이 비율로 캐릭터 만들기").font(.title2.weight(.bold)).foregroundStyle(Theme.text)
      VStack(alignment: .leading, spacing: 8) {
        Text("이름").font(.subheadline).foregroundStyle(Theme.secondaryText)
        TextField("예: 주인공", text: $name)
          .font(.title3)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .padding(.horizontal, 14)
          .frame(height: 48)
          .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised))
          .submitLabel(.done)
          .onSubmit(create)
        Text("교환 폴더 안의 캐릭터 폴더 이름이 됩니다. 앱 전체에서 하나만 쓸 수 있습니다.")
          .font(.caption).foregroundStyle(Theme.tertiaryText)
      }
      VStack(alignment: .leading, spacing: 6) {
        Text("비율").font(.subheadline).foregroundStyle(Theme.secondaryText)
        Text(
          "\(formatHeight(proportions.heads))등신 · 턱 \(formatHeight(proportions.chin)) · 어깨 \(formatHeight(proportions.shoulder)) · 가랑이 \(formatHeight(proportions.crotch)) · 무릎 \(formatHeight(proportions.knee))"
        )
        .font(.callout.monospacedDigit()).foregroundStyle(Theme.text)
        if !pulled.isEmpty {
          Text("범위에 맞춰 끌어당긴 값: \(pulled.joined(separator: ", "))")
            .font(.caption).foregroundStyle(Theme.secondaryText)
        }
        Text("어깨 폭·골반 폭·팔·손·발은 잴 수 없어 그 등신의 기본값으로 둡니다. 만든 뒤 「비율」에서 고칩니다.")
          .font(.caption).foregroundStyle(Theme.tertiaryText)
      }
      if let error {
        Text(error).font(.callout).foregroundStyle(Theme.danger)
      }
      HStack {
        Spacer()
        Button("취소") { dismiss() }
          .buttonStyle(PillButtonStyle())
        Button("만들기", action: create)
          .buttonStyle(PillButtonStyle(prominent: true))
          .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || checking)
      }
    }
    .padding(28)
    .frame(width: 580)
    .background(Theme.surface)
    .presentationBackground(Theme.surface)
  }

  /// 이름을 먼저 확인한다 — 보기 화면이 닫힌 뒤에 만들기 때문에, 그때 실패하면 다시 고칠 곳이 없다.
  private func create() {
    guard !checking else { return }
    checking = true
    let (candidate, proportions) = (name, result.proportions)
    Task {
      let problem = await app.characterNameProblem(candidate)
      checking = false
      if let problem {
        error = problem
        return
      }
      onCreate(candidate.trimmingCharacters(in: .whitespacesAndNewlines), proportions)
      dismiss()
    }
  }
}
