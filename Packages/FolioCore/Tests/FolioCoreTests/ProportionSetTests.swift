import Foundation
import Testing

@testable import FolioCore

private func close(_ a: Double, _ b: Double, _ tolerance: Double = 1e-9) -> Bool {
  abs(a - b) <= tolerance
}

@Suite("비율 고치기 (명세 3단계)")
struct ProportionSetTests {
  /// 명세 「0단계 기본값」 표 + 폭(어깨 1.5w, 골반 0.7w).
  static let table: [[Double]] = [
    // 등신, 턱, 어깨, 가랑이, 무릎, 어깨 폭, 골반 폭
    [3, 2, 1.85, 1.1, 0.55, 0.9, 0.42],
    [4, 3, 2.75, 1.6, 0.8, 1.05, 0.49],
    [5, 4, 3.7, 2.15, 1.075, 1.2, 0.56],
    [6, 5, 4.65, 2.82, 1.41, 1.35, 0.63],
    [7, 6, 5.6, 3.5, 1.75, 1.5, 0.7],
    [8, 7, 6.6, 4.05, 2.025, 1.5, 0.7],
    [9, 8, 7.55, 4.6, 2.3, 1.5, 0.7],
  ]

  @Test func 삼에서_구등신_기본값이_0단계_표와_같고_isDefault가_참이다() {
    for row in Self.table {
      let p = ProportionSet.defaults(heads: row[0])
      #expect(p.heads == row[0])
      #expect(close(p.chin, row[1]))
      #expect(close(p.shoulder, row[2]))
      #expect(close(p.crotch, row[3]))
      #expect(close(p.knee, row[4]))
      #expect(close(p.shoulderWidth, row[5]))
      #expect(close(p.hipWidth, row[6]))
      let limbs = Limbs(HeightLines.defaults(heads: row[0]))
      #expect(p.armReach == limbs.reach)
      #expect(p.hand == limbs.hand)
      #expect(p.foot == limbs.foot)
      #expect(p.isDefault)
    }
  }

  @Test(arguments: Format.headsOptions)
  func 사이_등신도_높이선_기본값을_따르고_규칙을_지킨다(heads: Double) {
    let p = ProportionSet.defaults(heads: heads)
    #expect(p.lines == HeightLines.defaults(heads: heads))
    #expect(close(p.shoulderWidth, 1.5 * widthScale(heads)))
    #expect(close(p.hipWidth, 0.7 * widthScale(heads)))
    #expect(p.isDefault)
    #expect(p.violations.isEmpty)
  }

  @Test func 턱은_늘_등신_빼기_1이다() {
    var p = ProportionSet.defaults(heads: 5.5)
    p.set(.shoulder, to: 3)
    #expect(p.chin == 4.5)
    #expect(p.lines.chin == 4.5)
    #expect(p.lines.heads == 5.5)
  }

  @Test func 선을_끌어_순서를_넘기려_하면_0점1_간격에서_멈춘다() {
    let start = ProportionSet.defaults(heads: 7)  // 턱 6, 어깨 5.6, 가랑이 3.5, 무릎 1.75

    var p = start
    p.set(.crotch, to: 10)
    #expect(close(p.crotch, 5.5))
    p.set(.crotch, to: -3)
    #expect(close(p.crotch, 1.85))
    #expect(p.shoulder == start.shoulder && p.knee == start.knee)

    p = start
    p.set(.shoulder, to: 99)
    #expect(close(p.shoulder, 5.9))
    p.set(.shoulder, to: 0)
    #expect(close(p.shoulder, 3.6))

    p = start
    p.set(.knee, to: -1)
    #expect(close(p.knee, 0.1))
    p.set(.knee, to: 9)
    #expect(close(p.knee, 3.4))
    // 밀려 올라온 이웃 선에도 같은 간격에서 멈춘다.
    p.set(.crotch, to: 0)
    #expect(close(p.crotch, 3.5))
    #expect(p.violations.isEmpty)
  }

  @Test func 어떤_순서로_끌어도_선_순서가_뒤집히지_않는다() {
    var p = ProportionSet.defaults(heads: 3)
    var seed: UInt64 = 42
    for _ in 0..<500 {
      seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      let measure = ProportionSet.Measure.allCases[Int(seed >> 33) % 3]
      let value = Double(seed >> 40) / Double(1 << 24) * 4 - 1
      p.set(measure, to: value)
      #expect(p.violations.isEmpty)
    }
  }

  @Test func 폭과_팔손발은_그_등신_기본값의_0점5에서_1점5배로_끌어당긴다() {
    var p = ProportionSet.defaults(heads: 3)
    let base = p
    for measure in [ProportionSet.Measure.shoulderWidth, .hipWidth, .armReach, .hand, .foot] {
      p.set(measure, to: 0)
      #expect(close(p[measure], base[measure] * 0.5, 0.001), "\(measure)")
      p.set(measure, to: 100)
      #expect(close(p[measure], base[measure] * 1.5, 0.001), "\(measure)")
      p.set(measure, to: base[measure] * 1.2)
      #expect(close(p[measure], base[measure] * 1.2), "\(measure)")
    }
    #expect(p.violations.isEmpty)
  }

  @Test func 허용_범위의_끝은_셋째_자리_눈금_안쪽이다() {
    // 5.5등신 골반 폭 기본 0.595 → 0.2975~0.8925를 눈금 안쪽으로.
    let p = ProportionSet.defaults(heads: 5.5)
    #expect(p.allowedRange(.hipWidth) == 0.298...0.892)
  }

  @Test func 숫자가_아닌_값은_무시한다() {
    var p = ProportionSet.defaults(heads: 7)
    p.set(.crotch, to: .nan)
    p.set(.hand, to: .infinity)
    #expect(p == .defaults(heads: 7))
  }

  @Test func 고치면_isDefault가_거짓이고_기본값으로_돌아간다() {
    var p = ProportionSet.defaults(heads: 6)
    p.set(.hipWidth, to: 0.8)
    #expect(!p.isDefault)
    p.resetToDefaults()
    #expect(p == .defaults(heads: 6))
    #expect(p.isDefault)
  }

  @Test func 등신을_바꾸면_그_등신의_기본값으로_다시_깔린다() {
    var p = ProportionSet.defaults(heads: 7)
    p.set(.crotch, to: 3)
    p.changeHeads(to: 4.5)
    #expect(p == .defaults(heads: 4.5))
    #expect(p.isDefault)
  }

  @Test func 등신은_메뉴_값으로_맞춘다() {
    #expect(ProportionSet.defaults(heads: 5.2).heads == 5)
    #expect(ProportionSet.defaults(heads: 5.3).heads == 5.5)
    #expect(ProportionSet.defaults(heads: 12).heads == 9)
    #expect(ProportionSet.defaults(heads: 1).heads == 3)
    #expect(ProportionSet.defaults(heads: .nan).heads == Format.headsDefault)
  }

  @Test(arguments: Format.headsOptions)
  func 셋째_자리로_반올림한_기본값도_기본값으로_본다(heads: Double) throws {
    let p = ProportionSet.defaults(heads: heads)
    let read = try ProportionsFile.decode(ProportionsFile.encode(id: "a", p)).proportions
    #expect(read.isDefault)
  }

  @Test func 앱_안_저장본은_거절하지_않고_규칙_안으로_끌어당긴다() throws {
    let stored = """
      { "heads": 7.2, "shoulder": 9, "crotch": 9, "knee": 9,
        "shoulderWidth": 0, "hipWidth": 100, "armReach": 2, "hand": 0.7, "foot": 0.8 }
      """
    let p = try JSONDecoder().decode(ProportionSet.self, from: Data(stored.utf8))
    #expect(p.heads == 7)
    #expect(close(p.shoulder, 5.9))
    #expect(close(p.crotch, 5.8))
    #expect(close(p.knee, 5.7))
    #expect(close(p.shoulderWidth, 0.75))
    #expect(close(p.hipWidth, 1.05))
    #expect(p.armReach == 2 && p.hand == 0.7 && p.foot == 0.8)
    #expect(p.violations.isEmpty)
  }

  @Test func 앱_안_저장본은_그대로_되읽힌다() throws {
    var p = ProportionSet.defaults(heads: 8.5)
    p.set(.knee, to: 2.123_456_7)
    p.set(.armReach, to: 2.5)
    let read = try JSONDecoder().decode(ProportionSet.self, from: JSONEncoder().encode(p))
    #expect(read == p)
  }
}
