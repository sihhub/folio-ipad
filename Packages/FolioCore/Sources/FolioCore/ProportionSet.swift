import Foundation

/// 캐릭터 하나의 비율(명세 3단계 「비율 고치기」). 모든 값은 머리 높이 배수, 발바닥 = 0.
/// 값은 고치는 메서드로만 바뀐다 — 어떤 경로로 고쳐도 선 순서와 허용 범위가 깨지지 않게.
public struct ProportionSet: Equatable, Sendable {
  public internal(set) var heads: Double
  public internal(set) var shoulder: Double
  public internal(set) var crotch: Double
  public internal(set) var knee: Double
  /// 좌우 관절 중심 사이 거리(`proportions.json`의 `widths`).
  public internal(set) var shoulderWidth: Double
  public internal(set) var hipWidth: Double
  /// 어깨 관절 중심 → 손목 관절 중심.
  public internal(set) var armReach: Double
  public internal(set) var hand: Double
  public internal(set) var foot: Double

  /// 이웃한 선 사이의 최소 간격(명세: 머리 0.1).
  public static let minimumGap = 0.1

  init(
    heads: Double, shoulder: Double, crotch: Double, knee: Double, shoulderWidth: Double,
    hipWidth: Double, armReach: Double, hand: Double, foot: Double
  ) {
    self.heads = heads
    self.shoulder = shoulder
    self.crotch = crotch
    self.knee = knee
    self.shoulderWidth = shoulderWidth
    self.hipWidth = hipWidth
    self.armReach = armReach
    self.hand = hand
    self.foot = foot
  }

  /// 명세 「0단계 기본값」. 실루엣과 같은 값을 쓰도록 실루엣의 폭 비율·팔다리 계산을 그대로 읽는다.
  public static func defaults(heads: Double) -> ProportionSet {
    let h = nearestHeads(heads)
    let lines = HeightLines.defaults(heads: h)
    let w = widthScale(h)
    let limbs = Limbs(lines)
    return ProportionSet(
      heads: h, shoulder: lines.shoulder, crotch: lines.crotch, knee: lines.knee,
      shoulderWidth: 1.5 * w, hipWidth: 0.7 * w, armReach: limbs.reach, hand: limbs.hand,
      foot: limbs.foot)
  }

  /// 등신은 메뉴 값(3~9, 0.5 단위)만 쓴다 — 기본값 표와 확인 창이 이 값들을 기준으로 하므로.
  public static func nearestHeads(_ heads: Double) -> Double {
    let options = Format.headsOptions
    guard heads.isFinite else { return Format.headsDefault }
    let clamped = min(max(heads, options[0]), options[options.count - 1])
    return (clamped * 2).rounded() / 2
  }

  public var chin: Double { heads - 1 }

  public var lines: HeightLines {
    HeightLines(heads: heads, chin: chin, shoulder: shoulder, crotch: crotch, knee: knee)
  }

  /// 숫자로 고칠 수 있는 값. 턱은 늘 등신 − 1이라 넣지 않는다.
  public enum Measure: String, CaseIterable, Sendable {
    case shoulder, crotch, knee, shoulderWidth, hipWidth, armReach, hand, foot

    public var label: String {
      switch self {
      case .shoulder: "어깨"
      case .crotch: "가랑이"
      case .knee: "무릎"
      case .shoulderWidth: "어깨 폭"
      case .hipWidth: "골반 폭"
      case .armReach: "팔 길이"
      case .hand: "손 크기"
      case .foot: "발 크기"
      }
    }

    /// 오류를 어느 값 탓인지 알릴 때 쓰는 이름. 파일에 있는 값은 `proportions.json`의 경로와 같다.
    public var field: String {
      switch self {
      case .shoulder: "lines.shoulder"
      case .crotch: "lines.crotch"
      case .knee: "lines.knee"
      case .shoulderWidth: "widths.shoulder"
      case .hipWidth: "widths.hip"
      case .armReach, .hand, .foot: rawValue
      }
    }

    var isLine: Bool { self == .shoulder || self == .crotch || self == .knee }
  }

  public subscript(measure: Measure) -> Double {
    switch measure {
    case .shoulder: shoulder
    case .crotch: crotch
    case .knee: knee
    case .shoulderWidth: shoulderWidth
    case .hipWidth: hipWidth
    case .armReach: armReach
    case .hand: hand
    case .foot: foot
    }
  }

  /// 지금 값에서 이 값이 가질 수 있는 범위. 선은 이웃한 선에, 나머지는 등신에 따라 정해진다.
  public func allowedRange(_ measure: Measure) -> ClosedRange<Double> {
    let gap = Self.minimumGap
    switch measure {
    case .shoulder: return Self.span(crotch + gap, chin - gap)
    case .crotch: return Self.span(knee + gap, shoulder - gap)
    case .knee: return Self.span(gap, crotch - gap)
    case .shoulderWidth, .hipWidth, .armReach, .hand, .foot:
      return Self.styleRange(measure, heads: heads)
    }
  }

  /// 범위 밖 값은 가장 가까운 허용값으로 끌어당긴다 — 선을 끌다 이웃 선에 닿으면 0.1 간격에서 멈춘다.
  public mutating func set(_ measure: Measure, to value: Double) {
    guard value.isFinite else { return }
    let range = allowedRange(measure)
    let clamped = min(max(value, range.lowerBound), range.upperBound)
    switch measure {
    case .shoulder: shoulder = clamped
    case .crotch: crotch = clamped
    case .knee: knee = clamped
    case .shoulderWidth: shoulderWidth = clamped
    case .hipWidth: hipWidth = clamped
    case .armReach: armReach = clamped
    case .hand: hand = clamped
    case .foot: foot = clamped
    }
  }

  /// 명세: 등신을 바꾸면 그 등신의 기본값으로 다시 깐다. 고친 값을 버리기 전 확인은 앱이 `isDefault`로 정한다.
  public mutating func changeHeads(to heads: Double) {
    self = .defaults(heads: heads)
  }

  /// 「기본값으로」.
  public mutating func resetToDefaults() {
    self = .defaults(heads: heads)
  }

  /// 파일에서 읽은 값은 셋째 자리로 반올림돼 있으므로 그만큼의 차이는 고치지 않은 것으로 본다 —
  /// 그래야 기본값을 내보냈다 다시 불러와도 등신을 바꿀 때 쓸데없이 확인하지 않는다.
  public var isDefault: Bool {
    let base = Self.defaults(heads: heads)
    return heads == base.heads
      && Measure.allCases.allSatisfy { abs(self[$0] - base[$0]) <= 0.0005 + 1e-9 }
  }

  /// 명세 규칙을 어긴 곳(없으면 빈 배열). 남이 쓴 값을 받아들이기 전에 쓴다.
  public var violations: [Violation] {
    var found: [Violation] = []
    if !heads.isFinite || abs(heads - Self.nearestHeads(heads)) > Self.tolerance {
      found.append(
        Violation(field: "heads", message: "등신 \(formatHeight(heads)): 3~9 사이 0.5 단위여야 합니다."))
    }
    // 탓은 아래 선에 둔다(턱은 등신이 정하므로). 발바닥은 움직일 수 없어 그 위의 무릎 탓이다.
    let stack: [(name: String, value: Double, field: String)] = [
      ("턱", chin, "lines.chin"),
      (Measure.shoulder.label, shoulder, Measure.shoulder.field),
      (Measure.crotch.label, crotch, Measure.crotch.field),
      (Measure.knee.label, knee, Measure.knee.field),
      ("발바닥", 0, Measure.knee.field),
    ]
    for (upper, lower) in zip(stack, stack.dropFirst())
    where !(upper.value - lower.value >= Self.minimumGap - Self.tolerance) {
      let pair =
        "\(upper.name) \(formatHeight(upper.value)) · \(lower.name) \(formatHeight(lower.value))"
      found.append(
        Violation(
          field: lower.field, message: "\(pair): 위아래 순서를 지키고 머리 0.1 이상 떨어져야 합니다."))
    }
    for measure in Measure.allCases where !measure.isLine {
      let allowed = Self.styleRange(measure, heads: Self.nearestHeads(heads))
      let value = self[measure]
      let low = allowed.lowerBound - Self.tolerance
      let high = allowed.upperBound + Self.tolerance
      if !(value >= low && value <= high) {
        let bounds = "\(formatHeight(allowed.lowerBound))~\(formatHeight(allowed.upperBound))"
        found.append(
          Violation(
            field: measure.field,
            message: "\(measure.label) \(formatHeight(value)): \(bounds) 사이여야 합니다."))
      }
    }
    return found
  }

  public struct Violation: Equatable, Sendable {
    /// `proportions.json` 안의 경로(예: `lines.crotch`). 파일에 없는 값은 속성 이름.
    public let field: String
    public let message: String
  }

  /// 소수 계산의 끝자리 오차(0.3 − 0.2 < 0.1 같은)로 맞는 값을 거절하지 않기 위한 여유.
  static let tolerance = 1e-9

  /// 폭·팔·손·발은 그리기 보조라 정답이 없다. 그 등신 기본값의 0.5~1.5배로 둔다:
  /// 기본값이 이미 등신에 따라 줄어들므로 배수로 정하면 어느 등신에서나 같은 정도의 과장까지 담기고,
  /// 0에 가까워 몸이 무너지는 값이나 등신을 바꿔야 할 만큼 벗어난 값은 막는다.
  /// 끝은 0.001 눈금 안쪽으로 맞춘다 — 셋째 자리로 반올림해 써도 다시 읽을 때 범위를 벗어나지 않게.
  static func styleRange(_ measure: Measure, heads: Double) -> ClosedRange<Double> {
    let base = defaults(heads: heads)[measure]
    let low = ((base * 0.5 * 1000) - 1e-6).rounded(.up) / 1000
    let high = ((base * 1.5 * 1000) + 1e-6).rounded(.down) / 1000
    return span(low, high)
  }

  // 남이 쓴 값이 끝자리 오차만큼 규칙을 벗어나도 범위가 뒤집혀 멈추지 않게 한다.
  private static func span(_ low: Double, _ high: Double) -> ClosedRange<Double> {
    low...max(low, high)
  }

  /// 위에서부터 차례로 끌어당겨, 어떤 값에서 시작해도 규칙을 지키는 비율을 만든다.
  func normalized() -> ProportionSet {
    let h = Self.nearestHeads(heads)
    let gap = Self.minimumGap
    var result = self
    result.heads = h
    // 아래 선이 들어갈 자리(가랑이·무릎 각 0.1)를 남겨 둔다.
    result.shoulder = Self.clamp(shoulder, 3 * gap, h - 1 - gap)
    result.crotch = Self.clamp(crotch, 2 * gap, result.shoulder - gap)
    result.knee = Self.clamp(knee, gap, result.crotch - gap)
    for measure in Measure.allCases where !measure.isLine {
      result.set(
        measure, to: self[measure].isFinite ? self[measure] : Self.defaults(heads: h)[measure])
    }
    return result
  }

  private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
    guard value.isFinite else { return low }
    return min(max(value, low), high)
  }
}

/// 앱 안 저장용(프리셋 등). 형식은 약속이 아니다.
extension ProportionSet: Codable {
  private enum CodingKeys: String, CodingKey {
    case heads, shoulder, crotch, knee, shoulderWidth, hipWidth, armReach, hand, foot
  }

  /// 앱 안 저장본은 거절하지 않고 끌어당긴다 — 나중에 규칙이 좁아져도 프리셋 목록 전체를 잃지 않게.
  /// 남이 쓴 `proportions.json`은 `ProportionsFile`이 고치지 않고 거절한다.
  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let raw = ProportionSet(
      heads: try c.decode(Double.self, forKey: .heads),
      shoulder: try c.decode(Double.self, forKey: .shoulder),
      crotch: try c.decode(Double.self, forKey: .crotch),
      knee: try c.decode(Double.self, forKey: .knee),
      shoulderWidth: try c.decode(Double.self, forKey: .shoulderWidth),
      hipWidth: try c.decode(Double.self, forKey: .hipWidth),
      armReach: try c.decode(Double.self, forKey: .armReach),
      hand: try c.decode(Double.self, forKey: .hand),
      foot: try c.decode(Double.self, forKey: .foot))
    self = raw.normalized()
  }
}
