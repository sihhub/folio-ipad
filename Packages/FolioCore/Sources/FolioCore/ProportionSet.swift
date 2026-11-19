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
  /// 체형(명세 「가이드 그림체」). 기본값과 몸 윤곽의 볼륨을 바꾼다.
  public internal(set) var build: Build
  /// 과장 0~1. 어깨와 허리의 대비, 손발 크기, 다리 길이를 키운다.
  public internal(set) var exaggeration: Double

  /// 이웃한 선 사이의 최소 간격(명세: 머리 0.1).
  public static let minimumGap = 0.1

  public static let exaggerationRange: ClosedRange<Double> = 0...1

  init(
    heads: Double, shoulder: Double, crotch: Double, knee: Double, shoulderWidth: Double,
    hipWidth: Double, armReach: Double, hand: Double, foot: Double, build: Build = .standard,
    exaggeration: Double = 0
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
    self.build = build
    self.exaggeration = exaggeration
  }

  /// 체형 여섯. 보통이 명세 「0단계 기본값」이고, 나머지는 그 값에 몫을 곱한다.
  public enum Build: String, CaseIterable, Codable, Sendable {
    case standard, slim, muscular, heavy, feminine, deformed

    public var label: String {
      switch self {
      case .standard: "보통"
      case .slim: "슬림"
      case .muscular: "근육형"
      case .heavy: "육중형"
      case .feminine: "여성형"
      case .deformed: "데포르메"
      }
    }

    /// 보통 기본값에 곱하는 몫과, 가랑이를 올리는 양(몸통 길이에 대한 몫, + 면 다리가 길다).
    var factors:
      (shoulder: Double, hip: Double, reach: Double, hand: Double, foot: Double, legs: Double)
    {
      switch self {
      case .standard: (1, 1, 1, 1, 1, 0)
      case .slim: (0.9, 0.92, 1, 0.95, 0.95, 0.02)
      case .muscular: (1.2, 0.98, 1, 1.1, 1.06, 0)
      case .heavy: (1.22, 1.24, 0.98, 1.12, 1.1, -0.05)
      case .feminine: (0.84, 1.12, 0.97, 0.88, 0.88, 0.02)
      case .deformed: (0.92, 1.05, 0.9, 1.12, 1.05, -0.06)
      }
    }
  }

  /// 명세 「0단계 기본값」(보통, 과장 0). 실루엣과 같은 값을 쓰도록 폭 비율·팔다리 계산을 그대로 읽는다.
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

  /// 체형·과장의 기본값. 3단계 범위 규칙과는 이렇게 맞물린다:
  /// - 폭·팔·손·발의 허용 범위(0.5~1.5배)는 체형과 상관없이 그 등신 「보통」 기본값 기준이다. `proportions.json`에는
  ///   체형이 없어서, 파일만 보고도 같은 규칙으로 검사할 수 있어야 하기 때문이다. 체형 기본값이 범위를 넘으면 끝으로 끌어당긴다.
  /// - 선(어깨·가랑이·무릎)도 순서·0.1 간격 규칙 안으로 끌어당긴다. 다리를 늘리는 양이 크지 않아 실제로는 닿지 않는다.
  public static func defaults(heads: Double, build: Build, exaggeration: Double = 0)
    -> ProportionSet
  {
    let base = defaults(heads: heads)
    let e = exaggerationValue(exaggeration)
    guard build != .standard || e > 0 else { return base }
    let f = build.factors
    // 과장은 명세대로 어깨(허리와의 대비)·손발·다리 길이를 키운다: 체형이 키운 몫(1보다 큰 몫)은 그 차이를 1 + e배로
    // 더 키우고, 줄인 몫은 그대로 둔 채 소년만화식으로 조금씩 더한다 — 과장을 올렸는데 슬림·여성형의 어깨나 발이
    // 오히려 작아지지 않게. 골반은 체형의 대비(여성형은 넓게, 슬림은 좁게)를 그대로 키운다.
    let c = 1 + e
    func grown(_ v: Double) -> Double { v >= 1 ? 1 + (v - 1) * c : v }
    let h = base.heads
    let torso = base.shoulder - base.crotch
    // 과장 100%에서 가랑이가 키의 `longLegs`까지 올라간다(명세 「과장」) — 어깨선은 그대로라 다리가 길어진 만큼 몸통이 준다.
    // SD(4등신 이하)는 다리를 길게 하지 않고 몸통의 8%만 더하고, 7등신부터 목표 비율에 닿게 부드럽게 잇는다.
    let longer = max(0.08 * torso, smoothstep(4, 7, h) * (Self.longLegs * h - base.crotch))
    let legs = (f.legs >= 0 ? f.legs * c : f.legs) * torso + e * longer
    var raw = base
    raw.build = build
    raw.exaggeration = e
    raw.crotch = base.crotch + legs
    raw.knee = raw.crotch / 2
    raw.shoulderWidth = base.shoulderWidth * grown(f.shoulder) * (1 + 0.12 * e)
    if build == .deformed {
      // 데포르메(3~4등신)는 어깨 바깥(어깨세모근까지)이 머리 폭을 넘지 않는다(명세). 5등신부터는 체형 몫 그대로다.
      let k = min(max(5 - h, 0), 1)
      let cap = deformedShoulderCap(heads: h, exaggeration: e)
      raw.shoulderWidth -= k * max(raw.shoulderWidth - cap, 0)
    }
    raw.hipWidth = base.hipWidth * (1 + (f.hip - 1) * c)
    // 팔은 다리를 따라 늘리지 않는다 — 다리가 긴 그림체도 팔 길이는 사람과 차이가 적다.
    raw.armReach = base.armReach * f.reach
    raw.hand = base.hand * grown(f.hand) * (1 + 0.16 * e)
    raw.foot = base.foot * grown(f.foot) * (1 + 0.12 * e)
    return raw.normalized()
  }

  /// 과장 100%의 가랑이 높이(키에 대한 몫). 명세의 55~57% 가운데 아래쪽이라 다리가 긴 체형(슬림·여성형)도 57% 안에 든다.
  static let longLegs = 0.555

  /// 데포르메 어깨 관절 폭의 상한: 머리 폭에서 양쪽 어깨세모근이 관절 밖으로 나온 만큼을 뺀다. 어깨세모근이 나온 정도
  /// (`Skeleton.deltoidReach`)는 그린 설정화 실루엣에서 잰 값이다.
  private static func deformedShoulderCap(heads: Double, exaggeration: Double) -> Double {
    let volume = BodyVolume(.deformed, exaggeration: exaggeration)
    let head = 2 * Skeleton.headRadius(heads: heads, volume: volume)
    let reach = Skeleton.deltoidReach * widthScale(heads) * volume.girth
    return head - 2 * reach - 0.03
  }

  private static func exaggerationValue(_ value: Double) -> Double {
    guard value.isFinite else { return 0 }
    return min(max(value, exaggerationRange.lowerBound), exaggerationRange.upperBound)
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

  /// 명세: 등신을 바꾸면 그 등신의 기본값으로 다시 깐다(체형·과장은 그대로). 고친 값을 버리기 전 확인은 앱이 `isDefault`로 정한다.
  public mutating func changeHeads(to heads: Double) {
    self = .defaults(heads: heads, build: build, exaggeration: exaggeration)
  }

  /// 「기본값으로」 — 지금 등신·체형·과장의 기본값.
  public mutating func resetToDefaults() {
    self = .defaults(heads: heads, build: build, exaggeration: exaggeration)
  }

  /// 체형을 바꾼다. 사용자가 고친 만큼(그 체형 기본값과의 차이)은 새 체형 기본값 위에 그대로 얹는다 —
  /// 체형을 골라 보다가 돌아와도 손으로 맞춘 선이 사라지지 않게. 얹은 값이 규칙을 넘으면 끝으로 끌어당긴다.
  public mutating func setBuild(_ build: Build) {
    rebase(build: build, exaggeration: exaggeration)
  }

  /// 과장(0~1)을 바꾼다. 고친 만큼을 유지하는 것은 체형과 같다.
  public mutating func setExaggeration(_ value: Double) {
    guard value.isFinite else { return }
    rebase(build: build, exaggeration: Self.exaggerationValue(value))
  }

  private mutating func rebase(build: Build, exaggeration: Double) {
    let old = Self.defaults(heads: heads, build: self.build, exaggeration: self.exaggeration)
    let new = Self.defaults(heads: heads, build: build, exaggeration: exaggeration)
    var raw = new
    // 고치지 않은 값은 새 기본값 그대로 둔다 — 덧셈 끝자리 오차로 isDefault가 거짓이 되지 않게.
    for measure in Measure.allCases where abs(self[measure] - old[measure]) > 1e-12 {
      raw.assign(measure, new[measure] + self[measure] - old[measure])
    }
    self = raw == new ? new : raw.normalized()
  }

  private mutating func assign(_ measure: Measure, _ value: Double) {
    switch measure {
    case .shoulder: shoulder = value
    case .crotch: crotch = value
    case .knee: knee = value
    case .shoulderWidth: shoulderWidth = value
    case .hipWidth: hipWidth = value
    case .armReach: armReach = value
    case .hand: hand = value
    case .foot: foot = value
    }
  }

  /// 파일에서 읽은 값은 셋째 자리로 반올림돼 있으므로 그만큼의 차이는 고치지 않은 것으로 본다 —
  /// 그래야 기본값을 내보냈다 다시 불러와도 등신을 바꿀 때 쓸데없이 확인하지 않는다.
  public var isDefault: Bool {
    let base = Self.defaults(heads: heads, build: build, exaggeration: exaggeration)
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
    result.exaggeration = Self.exaggerationValue(exaggeration)
    // 아래 선이 들어갈 자리(가랑이·무릎 각 0.1)를 남겨 둔다.
    result.shoulder = Self.clamp(shoulder, 3 * gap, h - 1 - gap)
    result.crotch = Self.clamp(crotch, 2 * gap, result.shoulder - gap)
    result.knee = Self.clamp(knee, gap, result.crotch - gap)
    for measure in Measure.allCases where !measure.isLine {
      result.set(
        measure,
        to: self[measure].isFinite
          ? self[measure]
          : Self.defaults(heads: h, build: build, exaggeration: result.exaggeration)[measure])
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
    case heads, shoulder, crotch, knee, shoulderWidth, hipWidth, armReach, hand, foot, build
    case exaggeration
  }

  /// 앱 안 저장본은 거절하지 않고 끌어당긴다 — 나중에 규칙이 좁아져도 프리셋 목록 전체를 잃지 않게.
  /// 체형·과장이 생기기 전 저장본(키 없음)과 모르는 체형 이름은 「보통, 과장 0」으로 읽는다.
  /// 남이 쓴 `proportions.json`은 `ProportionsFile`이 고치지 않고 거절한다.
  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let build = try c.decodeIfPresent(String.self, forKey: .build).flatMap(Build.init) ?? .standard
    let raw = ProportionSet(
      heads: try c.decode(Double.self, forKey: .heads),
      shoulder: try c.decode(Double.self, forKey: .shoulder),
      crotch: try c.decode(Double.self, forKey: .crotch),
      knee: try c.decode(Double.self, forKey: .knee),
      shoulderWidth: try c.decode(Double.self, forKey: .shoulderWidth),
      hipWidth: try c.decode(Double.self, forKey: .hipWidth),
      armReach: try c.decode(Double.self, forKey: .armReach),
      hand: try c.decode(Double.self, forKey: .hand),
      foot: try c.decode(Double.self, forKey: .foot), build: build,
      exaggeration: try c.decodeIfPresent(Double.self, forKey: .exaggeration) ?? 0)
    self = raw.normalized()
  }

  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(heads, forKey: .heads)
    try c.encode(shoulder, forKey: .shoulder)
    try c.encode(crotch, forKey: .crotch)
    try c.encode(knee, forKey: .knee)
    try c.encode(shoulderWidth, forKey: .shoulderWidth)
    try c.encode(hipWidth, forKey: .hipWidth)
    try c.encode(armReach, forKey: .armReach)
    try c.encode(hand, forKey: .hand)
    try c.encode(foot, forKey: .foot)
    try c.encode(build, forKey: .build)
    try c.encode(exaggeration, forKey: .exaggeration)
  }
}
