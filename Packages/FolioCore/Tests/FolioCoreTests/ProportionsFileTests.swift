import Foundation
import Testing

@testable import FolioCore

/// 명세 예시를 바탕으로 일부만 바꾼 파일. 값에 nil을 주면 그 키를 뺀다.
private func file(
  top: [String: Any?] = [:], lines: [String: Any?] = [:], widths: [String: Any?] = [:]
) -> Data {
  func merged(_ base: [String: Any], _ overrides: [String: Any?]) -> [String: Any] {
    var result = base
    for (key, value) in overrides {
      if let value { result[key] = value } else { result.removeValue(forKey: key) }
    }
    return result
  }
  let object = merged(
    [
      "format": "proportions", "version": 1, "id": "leader", "heads": 7,
      "lines": merged(["chin": 6, "shoulder": 5.6, "crotch": 3.5, "knee": 1.75], lines),
      "widths": merged(["shoulder": 1.5, "hip": 0.7], widths),
    ], top)
  return try! JSONSerialization.data(withJSONObject: object)
}

private func failure(_ data: Data) -> ProportionsFileError? {
  do {
    _ = try ProportionsFile.decode(data)
    return nil
  } catch {
    return error
  }
}

private func violatedFields(_ data: Data) -> [String]? {
  guard case .ruleViolation(let violations) = failure(data) else { return nil }
  return violations.map(\.field)
}

@Suite("proportions.json (명세 3단계)")
struct ProportionsFileTests {
  static let specExample = """
    { "format": "proportions", "version": 1, "id": "leader", "heads": 7,
      "lines":  { "chin": 6, "shoulder": 5.6, "crotch": 3.5, "knee": 1.75 },
      "widths": { "shoulder": 1.5, "hip": 0.7 } }
    """

  @Test func 명세의_예시를_그대로_읽으면_기대값이_나온다() throws {
    let (id, p) = try ProportionsFile.decode(Data(Self.specExample.utf8))
    #expect(id == "leader")
    #expect(p.heads == 7)
    #expect(p.chin == 6)
    #expect(p.shoulder == 5.6 && p.crotch == 3.5 && p.knee == 1.75)
    #expect(p.shoulderWidth == 1.5 && p.hipWidth == 0.7)
    // 파일에 없는 팔·손·발은 그 등신의 기본값.
    let base = ProportionSet.defaults(heads: 7)
    #expect(p.armReach == base.armReach && p.hand == base.hand && p.foot == base.foot)
    #expect(p.isDefault)
  }

  @Test func 쓰면_키_순서가_고정된_명세_모양이_나온다() throws {
    let data = try ProportionsFile.encode(id: "leader", .defaults(heads: 7))
    let expected = """
      {
        "format" : "proportions",
        "heads" : 7,
        "id" : "leader",
        "lines" : {
          "chin" : 6,
          "crotch" : 3.5,
          "knee" : 1.75,
          "shoulder" : 5.6
        },
        "version" : 1,
        "widths" : {
          "hip" : 0.7,
          "shoulder" : 1.5
        }
      }
      """
    #expect(String(decoding: data, as: UTF8.self) == expected)
  }

  @Test func 쓰고_읽으면_셋째_자리_반올림_안에서_같은_값이다() throws {
    var p = ProportionSet.defaults(heads: 5.5)
    p.set(.crotch, to: 2.456_789_1)
    p.set(.shoulder, to: 4.312_34)
    p.set(.knee, to: 1.111_19)
    p.set(.shoulderWidth, to: 1.234_5)
    p.set(.hipWidth, to: 0.61)
    let data = try ProportionsFile.encode(id: "hero", p)
    let (id, read) = try ProportionsFile.decode(data)
    #expect(id == "hero")
    #expect(read.heads == p.heads)
    for measure in [ProportionSet.Measure.shoulder, .crotch, .knee, .shoulderWidth, .hipWidth] {
      // 1.2345처럼 딱 반인 값은 소수 계산 오차만큼 0.0005를 넘을 수 있다.
      #expect(abs(read[measure] - p[measure]) <= 0.0005 + 1e-9, "\(measure)")
    }
    #expect(String(decoding: data, as: UTF8.self).contains("\"crotch\" : 2.457"))
    // 다시 써도 글자 하나 바뀌지 않는다.
    #expect(try ProportionsFile.encode(id: "hero", read) == data)
  }

  @Test func 쓴_JSON에는_팔손발_키가_없다() throws {
    var p = ProportionSet.defaults(heads: 7)
    p.set(.armReach, to: 3)
    p.set(.hand, to: 1)
    p.set(.foot, to: 1.1)
    let data = try ProportionsFile.encode(id: "leader", p)
    let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let lines = try #require(object["lines"] as? [String: Any])
    let widths = try #require(object["widths"] as? [String: Any])
    #expect(Set(object.keys) == ["format", "version", "id", "heads", "lines", "widths"])
    #expect(Set(lines.keys) == ["chin", "shoulder", "crotch", "knee"])
    #expect(Set(widths.keys) == ["shoulder", "hip"])
    let text = String(decoding: data, as: UTF8.self)
    for key in ["armReach", "hand", "foot"] { #expect(!text.contains(key)) }
    // 읽으면 팔·손·발은 기본값으로 돌아온다 — 약속이 아니라서.
    let read = try ProportionsFile.decode(data).proportions
    #expect(read.armReach == ProportionSet.defaults(heads: 7).armReach)
  }

  @Test(arguments: Format.headsOptions)
  func 허용_범위_끝값도_셋째_자리로_써서_다시_읽힌다(heads: Double) throws {
    var high = ProportionSet.defaults(heads: heads)
    var low = high
    for measure in ProportionSet.Measure.allCases {
      high.set(measure, to: 1000)
      low.set(measure, to: -1000)
    }
    // 선은 위에서부터 끌어 올리고, 아래에서부터 끌어 내려야 끝까지 간다.
    for measure in [ProportionSet.Measure.knee, .crotch, .shoulder] { low.set(measure, to: -1000) }
    #expect(close(low.knee, 0.1) && close(low.crotch, 0.2) && close(low.shoulder, 0.3))
    #expect(close(high.shoulder, heads - 1.1) && close(high.knee, heads - 1.3))
    for p in [high, low] {
      let read = try ProportionsFile.decode(ProportionsFile.encode(id: "edge", p)).proportions
      #expect(read.heads == p.heads)
    }
  }

  @Test func format이_다르면_읽지_않는다() {
    #expect(failure(file(top: ["format": "sketch"])) == .wrongFormat(found: "sketch"))
    #expect(failure(file(top: ["format": nil])) == .wrongFormat(found: nil))
    #expect(failure(file(top: ["format": 3])) == .wrongFormat(found: nil))
  }

  @Test func version이_이_앱보다_높으면_읽지_않는다() {
    #expect(failure(file(top: ["version": 2])) == .newerVersion(2))
    // 새 버전은 모양이 달라도 「새 버전」으로 알린다.
    #expect(failure(file(top: ["version": 3, "lines": nil])) == .newerVersion(3))
    #expect(failure(file(top: ["version": nil])) == .missingField("version"))
    #expect(failure(file(top: ["version": 0])) == .invalidField("version"))
  }

  @Test func 빠진_필드는_그_경로로_알린다() {
    #expect(failure(file(lines: ["knee": nil])) == .missingField("lines.knee"))
    #expect(failure(file(widths: ["hip": nil])) == .missingField("widths.hip"))
    #expect(failure(file(top: ["widths": nil])) == .missingField("widths"))
    #expect(failure(file(top: ["id": nil])) == .missingField("id"))
    #expect(failure(file(top: ["heads": nil])) == .missingField("heads"))
    #expect(failure(file(lines: ["chin": NSNull()])) == .missingField("lines.chin"))
  }

  @Test func 값의_종류가_다르거나_JSON이_아니면_알린다() {
    #expect(failure(file(top: ["heads": "7"])) == .invalidField("heads"))
    #expect(failure(file(lines: ["knee": "1.75"])) == .invalidField("lines.knee"))
    #expect(failure(Data("비율".utf8)) == .unreadable)
    #expect(failure(Data("[1, 2]".utf8)) == .unreadable)
  }

  @Test func 규칙을_어기면_고치지_않고_거절한다() {
    #expect(violatedFields(file(lines: ["crotch": 5.55])) == ["lines.crotch"])
    #expect(violatedFields(file(lines: ["shoulder": 5.95])) == ["lines.shoulder"])
    #expect(violatedFields(file(lines: ["knee": 3.6])) == ["lines.knee"])
    #expect(violatedFields(file(lines: ["knee": 0.05])) == ["lines.knee"])
    #expect(violatedFields(file(lines: ["chin": 5.5])) == ["lines.chin"])
    #expect(violatedFields(file(top: ["heads": 7.2], lines: ["chin": 6.2])) == ["heads"])
    #expect(violatedFields(file(widths: ["hip": 0.1])) == ["widths.hip"])
    #expect(violatedFields(file(widths: ["shoulder": 3])) == ["widths.shoulder"])
    // 어긋난 곳을 한 번에 모두 알린다.
    #expect(
      violatedFields(file(lines: ["crotch": 5.55], widths: ["hip": 0.1]))
        == ["lines.crotch", "widths.hip"])
  }

  @Test func 간격이_딱_0점1이면_소수_계산_오차가_있어도_받아들인다() {
    // 컴퓨터 계산으로는 1.45 − 1.35 = 0.0999…라서 그대로 비교하면 맞는 파일을 거절한다.
    #expect(1.45 - 1.35 < 0.1)
    let data = file(
      top: ["heads": 3], lines: ["chin": 2, "shoulder": 1.45, "crotch": 1.35, "knee": 0.6],
      widths: ["shoulder": 0.9, "hip": 0.42])
    #expect(failure(data) == nil)
  }

  @Test func 오류마다_사용자에게_보일_문구가_있다() {
    let violation = ProportionSet.Violation(field: "lines.knee", message: "무릎 문구")
    let errors: [ProportionsFileError] = [
      .unreadable, .wrongFormat(found: "sketch"), .wrongFormat(found: nil), .newerVersion(2),
      .missingField("lines.knee"), .invalidField("heads"), .ruleViolation([violation]),
    ]
    for error in errors {
      #expect(error.message.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) })
      #expect(error.localizedDescription == error.message)
    }
    #expect(ProportionsFileError.ruleViolation([violation]).message.contains("무릎 문구"))
    #expect(ProportionsFileError.missingField("lines.knee").message.contains("lines.knee"))
  }
}

private func close(_ a: Double, _ b: Double) -> Bool {
  abs(a - b) <= 1e-9
}
