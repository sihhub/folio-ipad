import FolioCore
import SwiftUI

/// 「이 비율로 캐릭터 만들기」(명세 6단계 「캐릭터 그림 읽기」): 잰 등신·선 높이로 새 캐릭터(설정화)를 만든다.
/// 폭·팔·손·발은 그림 한 장으로 잴 수 없어 고른 체형의 기본값이다 — 그 사람 둘레에 기초선을 겹쳐 보이고 체형을 고르게 한다.
/// 범위 규칙(3단계)을 넘는 값은 끝으로 끌어당기고, 무엇을 끌어당겼는지 만들기 전에 보인다.
struct CharacterFromReferenceSheet: View {
  @Bindable var app: AppModel
  let measurement: HeightMeasurement
  let image: UIImage?
  let pose: PoseReading
  /// 가장 가까운 포즈의 방향(도). 겹칠 칸(정면·옆·뒤)을 고른다.
  let direction: Double?
  let onCreate: (String, ProportionSet) -> Void
  @State private var name = ""
  @State private var build: ProportionSet.Build = .standard
  @State private var error: String?
  @State private var checking = false
  @FocusState private var naming: Bool
  @Environment(\.dismiss) private var dismiss

  private var result: (proportions: ProportionSet, pulled: [String]) {
    ProportionSet.measured(measurement, build: build)
  }

  var body: some View {
    let (proportions, pulled) = result
    VStack(alignment: .leading, spacing: 22) {
      Text("이 비율로 캐릭터 만들기").font(.title2.weight(.bold)).foregroundStyle(Theme.text)
      HStack(alignment: .top, spacing: 22) {
        VStack(spacing: 8) {
          MeasuredFigurePreview(
            image: image, pose: pose, proportions: proportions, direction: direction
          )
          .frame(width: 200, height: 320)
          Text("눈금에 맞춰 기초선을 겹쳤습니다")
            .font(.caption2).foregroundStyle(Theme.tertiaryText)
        }
        VStack(alignment: .leading, spacing: 18) {
          nameField
          buildPicker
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
            if pose.measuredHeads == nil {
              Text("등신은 짐작한 눈금입니다. 머리 끝이나 발바닥이 어긋나 보이면 닫고 눈금을 끌어 맞추세요.")
                .font(.caption).foregroundStyle(Theme.secondaryText)
            }
            Text("높이만 그림에서 잽니다. 어깨 폭·골반 폭·팔·손·발은 그림 한 장으로 잴 수 없어 고른 체형의 기본값입니다. 만든 뒤 「비율」에서 고칩니다.")
              .font(.caption).foregroundStyle(Theme.tertiaryText)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
    .frame(width: 640)
    .background(Theme.surface)
    .presentationBackground(Theme.surface)
  }

  private var nameField: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("이름").font(.subheadline).foregroundStyle(Theme.secondaryText)
      TextField("예: 주인공", text: $name)
        .font(.title3)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .focused($naming)
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.raised))
        // 글자 줄만 눌리는 입력란이라, 둘레 칸 어디를 눌러도 입력을 시작하게 한다.
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture { naming = true }
        .submitLabel(.done)
        .onSubmit(create)
      Text("교환 폴더 안의 캐릭터 폴더 이름이 됩니다. 앱 전체에서 하나만 쓸 수 있습니다.")
        .font(.caption).foregroundStyle(Theme.tertiaryText)
    }
  }

  private var buildPicker: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("체형").font(.subheadline).foregroundStyle(Theme.secondaryText)
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8)
      {
        ForEach(ProportionSet.Build.allCases, id: \.self) { b in
          Button(b.label) { build = b }
            .buttonStyle(PillButtonStyle(prominent: b == build))
            .accessibilityAddTraits(b == build ? .isSelected : [])
        }
      }
    }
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

/// 그 사람 둘레를 잘라 보이고, 고른 체형의 기초선을 눈금(머리 끝 → 발바닥)에 맞춰 겹친다(명세 6단계).
/// 기초선은 똑바로 선 설정화라, 사람이 크게 기울거나 굽었으면 높이만 견줄 수 있다.
struct MeasuredFigurePreview: View {
  let image: UIImage?
  let pose: PoseReading
  let proportions: ProportionSet
  let direction: Double?
  @State private var strokes: [FigureStroke] = []

  private static let ink = Color(red: 0.42, green: 0.84, blue: 1)

  /// 앞·3/4은 정면, 뒤쪽은 뒤, 옆은 옆 칸.
  private var panel: PanelView {
    guard let direction else { return .front }
    switch ViewDirection(degrees: direction) {
    case .front, .threeQuarter: return .front
    case .side: return .side
    case .backThreeQuarter, .back: return .back
    }
  }

  var body: some View {
    Canvas { ctx, size in
      guard let image, let frame = frame(image: image.size) else { return }
      let crop = cropRect(frame, view: size)
      let s = size.height / crop.height
      func view(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - crop.minX) * s, y: (p.y - crop.minY) * s)
      }
      ctx.draw(
        Image(uiImage: image),
        in: CGRect(
          x: -crop.minX * s, y: -crop.minY * s, width: image.size.width * s,
          height: image.size.height * s))
      ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black.opacity(0.35)))
      for stroke in strokes where stroke.points.count >= 2 {
        var path = Path()
        path.addLines(
          stroke.points.map {
            view(
              CGPoint(
                x: frame.centerX + $0.x * frame.unit * frame.mirror,
                y: frame.soleY - $0.y * frame.unit))
          })
        if stroke.closed { path.closeSubpath() }
        ctx.stroke(path, with: .color(Self.ink), lineWidth: 1.3)
      }
    }
    .background(Theme.raised)
    .clipShape(RoundedRectangle(cornerRadius: 12))
    .task(id: TaskKey(proportions: proportions, panel: panel)) {
      let (p, view) = (proportions, panel)
      strokes = await Task.detached { sheetFigures(proportions: p)[view] ?? [] }.value
    }
  }

  private struct TaskKey: Equatable {
    let proportions: ProportionSet
    let panel: PanelView
  }

  /// 그림 좌표(pt)에서 기초선을 놓을 자리: 몸 가운데, 발바닥 높이, 머리 하나 길이, 옆 칸을 뒤집을지.
  private struct Frame {
    let centerX: Double
    let soleY: Double
    let topY: Double
    let unit: Double
    let mirror: Double
  }

  private func frame(image size: CGSize) -> Frame? {
    func p(_ q: CGPoint) -> CGPoint { CGPoint(x: q.x * size.width, y: q.y * size.height) }
    // 잰 선은 메뉴 등신(`proportions.heads`)의 키에 맞춰 늘였으므로, 눈금 길이를 그것으로 나눠야 선이 잰 자리에 온다.
    let heads = proportions.heads
    guard let top = pose.marks[.headTop].map(p), let sole = pose.marks[.sole].map(p), heads > 0
    else { return nil }
    let length = hypot(top.x - sole.x, top.y - sole.y)
    guard length > 1 else { return nil }
    let joints = pose.joints.mapValues(p)
    let body = [joints[.neck], joints[.root]].compactMap { $0 }
    let hips = [joints[.leftHip], joints[.rightHip]].compactMap { $0 }
    let xs = body.isEmpty ? hips.map(\.x) : body.map(\.x)
    let centerX = xs.isEmpty ? (top.x + sole.x) / 2 : xs.reduce(0, +) / Double(xs.count)
    // 옆 칸 기초선은 왼쪽을 본다. 코가 목보다 오른쪽이면 그 사람은 오른쪽을 본다.
    var mirror = 1.0
    if panel == .side, let nose = joints[.nose], let neck = joints[.neck], nose.x > neck.x {
      mirror = -1
    }
    return Frame(
      centerX: centerX, soleY: sole.y, topY: top.y, unit: length / heads, mirror: mirror)
  }

  /// 머리 위와 발 아래를 조금 남기고 사람이 미리보기 높이를 채우게 자른다.
  private func cropRect(_ f: Frame, view size: CGSize) -> CGRect {
    let minY = f.topY - 0.35 * f.unit
    let height = (f.soleY + 0.3 * f.unit) - minY
    let width = height * size.width / max(size.height, 1)
    return CGRect(x: f.centerX - width / 2, y: minY, width: width, height: height)
  }
}
