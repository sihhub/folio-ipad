import SwiftUI

/// 화면의 색과 모양(명세 「화면 구성」의 색). 거의 검정 바탕에 조금 밝은 검정 판, 흰·회색 글자, 흰 캡슐 주 버튼.
/// 그림이 돋보이도록 장식을 덜고, 강조색은 「지금 그리지 않는다」를 알리는 한 곳에만 쓴다. 서재·책·편집 화면이 함께 쓴다.
enum Theme {
  /// 바탕. 캔버스 둘레도 이 색이다(`Renderer`가 문서 밖을 칠하는 색) — 경계가 보이지 않게.
  static let backgroundRGB = (r: 0.047, g: 0.047, b: 0.051)
  static let background = Color(red: backgroundRGB.r, green: backgroundRGB.g, blue: backgroundRGB.b)
  /// 카드·떠 있는 판.
  static let surface = Color(red: 0.106, green: 0.106, blue: 0.114)
  /// 판 위의 칸·고른 줄.
  static let raised = Color(red: 0.165, green: 0.165, blue: 0.173)
  static let text = Color.white
  static let secondaryText = Color(white: 0.64)
  static let tertiaryText = Color(white: 0.42)
  static let hairline = Color.white.opacity(0.09)
  /// 그리기가 아닌 상태(구도·비율)의 캔버스 테두리와 안내 줄.
  static let signal = Color(red: 0.95, green: 0.68, blue: 0.3)
  static let danger = Color(red: 1.0, green: 0.42, blue: 0.38)
}

/// 캔버스 위에 떠 있는 조절이 덮는 자리. 화면 맞추기는 이 안쪽에 맞춘다(덮인 곳에 그림이 숨지 않게).
enum EditorLayout {
  static let pencilLineHeight: CGFloat = 40
  static let railWidth: CGFloat = 64
  static let barHeight: CGFloat = 60
  static let edge: CGFloat = 12

  /// 상태마다 떠 있는 조절이 다르지만, 상태를 바꿀 때 그림이 움직이지 않게 모든 상태의 자리를 한 번에 뺀다.
  static let canvasInsets = UIEdgeInsets(
    top: pencilLineHeight, left: railWidth + edge, bottom: barHeight + edge, right: edge)
}

extension View {
  /// 떠 있는 판: 조금 밝은 검정 + 가는 테두리. 캔버스 종이 위에 떠도 경계가 보이게 그림자를 둔다.
  func floatingPanel(cornerRadius: CGFloat = 20) -> some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    return
      self
      .background(shape.fill(Theme.surface))
      .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 1))
      .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
  }
}

/// 아이콘 단추. 평소에는 바탕 없이 흰 아이콘, `selected`면 흰 원에 검정 아이콘.
struct IconButtonStyle: ButtonStyle {
  var selected = false
  var size: CGFloat = 40

  func makeBody(configuration: Configuration) -> some View {
    IconBody(
      label: configuration.label, pressed: configuration.isPressed, selected: selected, size: size)
  }

  private struct IconBody<Label: View>: View {
    let label: Label
    let pressed: Bool
    let selected: Bool
    let size: CGFloat
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
      label
        .labelStyle(.iconOnly)
        .font(.system(size: size * 0.4, weight: .medium))
        .foregroundStyle(selected ? Color.black : Theme.text)
        .frame(width: size, height: size)
        .background(IconFill(selected: selected, pressed: pressed))
        .contentShape(Circle())
        .opacity(isEnabled ? 1 : 0.3)
        .animation(.easeOut(duration: 0.15), value: pressed)
    }
  }
}

/// 아이콘 단추의 바탕 — 메뉴 단추(`Menu` 라벨)도 같은 모양으로 쓴다.
struct IconFill: View {
  var selected = false
  var pressed = false

  var body: some View {
    Circle().fill(
      selected ? Color.white : Color.white.opacity(pressed ? 0.16 : 0.0001))
  }
}

/// 캡슐 단추. `prominent`는 주 버튼(흰 캡슐 + 검정 글자), 아니면 조금 밝은 검정 캡슐.
struct PillButtonStyle: ButtonStyle {
  var prominent = false

  func makeBody(configuration: Configuration) -> some View {
    PillBody(label: configuration.label, pressed: configuration.isPressed, prominent: prominent)
  }

  private struct PillBody<Label: View>: View {
    let label: Label
    let pressed: Bool
    let prominent: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
      label
        .font(.subheadline.weight(.semibold))
        .lineLimit(1)
        .foregroundStyle(prominent ? Color.black : Theme.text)
        .padding(.horizontal, 16)
        .frame(minHeight: 36)
        .background(
          Capsule().fill(
            prominent
              ? Color.white.opacity(pressed ? 0.8 : 1) : Theme.raised.opacity(pressed ? 0.7 : 1))
        )
        .contentShape(Capsule())
        .opacity(isEnabled ? 1 : 0.35)
        .animation(.easeOut(duration: 0.15), value: pressed)
    }
  }
}

/// 아래 막대의 메뉴 라벨(「모션 서기 ▾」). `compact`면 제목을 빼고 아이콘과 값만 둔다.
struct ChipLabel: View {
  let title: String
  let value: String?
  let systemImage: String
  var compact = false

  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: systemImage).foregroundStyle(Theme.secondaryText)
      if !compact || value == nil {
        Text(title).font(value == nil ? .subheadline.weight(.semibold) : .caption)
          .foregroundStyle(value == nil ? Theme.text : Theme.secondaryText)
      }
      if let value {
        Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
      }
      Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
        .foregroundStyle(Theme.tertiaryText)
    }
    .lineLimit(1)
    .fixedSize()
    .padding(.horizontal, 12)
    .frame(height: 36)
    .background(Capsule().fill(Theme.raised))
    .contentShape(Capsule())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(value.map { "\(title), \($0)" } ?? title)
  }
}

/// 메뉴 안에서 고른 값에 체크를 붙인 항목.
@ViewBuilder func checkLabel(_ text: String, _ checked: Bool) -> some View {
  if checked { Label(text, systemImage: "checkmark") } else { Text(text) }
}

#if DEBUG
  /// 시뮬레이터에서는 누를 수가 없어, 팝오버를 실행 인자(`-demoPopover 이름`)로 바로 띄워 확인한다.
  func demoPopover(_ name: String) -> Bool {
    let args = CommandLine.arguments
    if name == "scenes", args.contains("-demoSceneList") { return true }
    guard let i = args.firstIndex(of: "-demoPopover"), i + 1 < args.count else { return false }
    return args[i + 1] == name
  }
#else
  func demoPopover(_ name: String) -> Bool { false }
#endif
