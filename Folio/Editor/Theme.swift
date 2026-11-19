import SwiftUI

/// 화면의 색과 모양. 연보라를 강조색으로 두고 분홍·민트를 곁들인다. 떠 있는 판은 반투명 유리에 무지갯빛 가장자리를 두른다.
enum Theme {
  static let accent = Color.accentColor
  static let pink = Color(red: 1.0, green: 0.56, blue: 0.78)
  static let mint = Color(red: 0.45, green: 0.86, blue: 0.8)
  static let lilac = Color(red: 0.72, green: 0.65, blue: 1.0)
  static let ink = Color(red: 0.24, green: 0.2, blue: 0.36)
  /// 캔버스 둘레 바탕. `Renderer`가 문서 밖을 칠하는 색과 같아야 경계가 보이지 않는다.
  static let paper = Color(red: 0.961, green: 0.945, blue: 0.984)

  /// 가장자리용 무지갯빛.
  static let crystal = LinearGradient(
    colors: [pink, lilac, mint], startPoint: .topLeading, endPoint: .bottomTrailing)
  /// 고른 것·주 버튼의 채움. 흰 글씨가 읽히도록(대비 4.5 이상) 진하게 둔다.
  static let candy = LinearGradient(
    colors: [
      Color(red: 0.478, green: 0.353, blue: 0.878), Color(red: 0.69, green: 0.3, blue: 0.71),
    ],
    startPoint: .leading, endPoint: .trailing)
}

/// 캔버스 위에 떠 있는 조절이 덮는 자리. 화면 맞추기는 이 안쪽에 맞춘다(덮인 곳에 그림이 숨지 않게).
enum EditorLayout {
  static let pencilLineHeight: CGFloat = 40
  static let railWidth: CGFloat = 64
  static let barHeight: CGFloat = 64
  static let edge: CGFloat = 12

  /// 상태마다 떠 있는 조절이 다르지만, 상태를 바꿀 때 그림이 움직이지 않게 모든 상태의 자리를 한 번에 뺀다.
  static let canvasInsets = UIEdgeInsets(
    top: pencilLineHeight, left: railWidth + edge, bottom: barHeight + edge, right: edge)
}

extension View {
  /// 떠 있는 판: 반투명 유리 + 무지갯빛 가장자리 + 연보라 그림자.
  func glassPanel(cornerRadius: CGFloat = 22) -> some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    return
      self
      .background {
        shape.fill(.ultraThinMaterial)
        shape.fill(Color.white.opacity(0.6))
      }
      .overlay(shape.strokeBorder(Theme.crystal.opacity(0.9), lineWidth: 1.5))
      .shadow(color: Theme.accent.opacity(0.18), radius: 14, y: 6)
  }
}

/// 위쪽 줄·왼쪽 막대의 동그란 아이콘 단추. `selected`면 진한 연보라로 채운다.
struct BubbleButtonStyle: ButtonStyle {
  var selected = false
  var size: CGFloat = 40

  func makeBody(configuration: Configuration) -> some View {
    BubbleBody(
      label: configuration.label, pressed: configuration.isPressed, selected: selected, size: size)
  }

  private struct BubbleBody<Label: View>: View {
    let label: Label
    let pressed: Bool
    let selected: Bool
    let size: CGFloat
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
      label
        .labelStyle(.iconOnly)
        .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
        .foregroundStyle(selected ? Color.white : Theme.ink)
        .frame(width: size, height: size)
        .background(BubbleFill(selected: selected, pressed: pressed))
        .contentShape(Circle())
        .scaleEffect(pressed ? 0.9 : 1)
        .opacity(isEnabled ? 1 : 0.35)
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: pressed)
    }
  }
}

/// 동그란 단추의 바탕 — 메뉴 단추(`Menu` 라벨)도 같은 모양으로 쓴다.
struct BubbleFill: View {
  var selected = false
  var pressed = false

  var body: some View {
    ZStack {
      if selected {
        Circle().fill(Theme.candy)
          .shadow(color: Theme.accent.opacity(0.45), radius: 6, y: 2)
      } else {
        Circle().fill(Color.white.opacity(pressed ? 0.55 : 0.9))
      }
      Circle().strokeBorder(Theme.crystal.opacity(selected ? 0.9 : 0.7), lineWidth: 1)
    }
  }
}

/// 알약 모양 단추. `prominent`는 주 버튼(진한 채움 + 흰 글씨), 아니면 옅은 연보라.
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
        .foregroundStyle(prominent ? Color.white : Theme.ink)
        .padding(.horizontal, 14)
        .frame(minHeight: 38)
        .background {
          if prominent {
            Capsule().fill(Theme.candy)
              .shadow(color: Theme.accent.opacity(0.4), radius: 8, y: 3)
          } else {
            Capsule().fill(Theme.accent.opacity(pressed ? 0.2 : 0.1))
          }
        }
        .overlay(Capsule().strokeBorder(Theme.crystal.opacity(prominent ? 0.8 : 0.5), lineWidth: 1))
        .contentShape(Capsule())
        .scaleEffect(pressed ? 0.95 : 1)
        .opacity(isEnabled ? 1 : 0.4)
        .animation(.spring(response: 0.25, dampingFraction: 0.65), value: pressed)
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
    HStack(spacing: 5) {
      Image(systemName: systemImage).foregroundStyle(Theme.accent)
      if !compact || value == nil {
        Text(title).font(value == nil ? .subheadline.weight(.semibold) : .caption)
          .foregroundStyle(value == nil ? Theme.ink : .secondary)
      }
      if let value {
        Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
      }
      Image(systemName: "chevron.down").font(.caption2.weight(.bold))
        .foregroundStyle(Theme.accent.opacity(0.7))
    }
    .lineLimit(1)
    .fixedSize()
    .padding(.horizontal, 12)
    .frame(height: 38)
    .background(Capsule().fill(Theme.accent.opacity(0.1)))
    .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.2), lineWidth: 1))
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
    if name == "document", args.contains("-demoSceneList") { return true }
    guard let i = args.firstIndex(of: "-demoPopover"), i + 1 < args.count else { return false }
    return args[i + 1] == name
  }
#else
  func demoPopover(_ name: String) -> Bool { false }
#endif
