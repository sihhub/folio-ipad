import Foundation

/// 명세 3단계 「`proportions.json`」. 게임 프로젝트(fantasia)와의 약속이므로 바꿀 때는 명세를 먼저 고치고 version을 올린다.
public enum ProportionsFile {
  public static let fileName = "proportions.json"
  public static let format = "proportions"

  /// 팔·손·발은 그리기 보조(약속 아님)라 넣지 않는다.
  public static func encode(id: String, _ proportions: ProportionSet) throws -> Data {
    let p = proportions
    let body = Body(
      format: format, version: Format.version, id: id, heads: rounded(p.heads),
      lines: Body.Lines(
        chin: rounded(p.chin), shoulder: rounded(p.shoulder), crotch: rounded(p.crotch),
        knee: rounded(p.knee)),
      widths: Body.Widths(shoulder: rounded(p.shoulderWidth), hip: rounded(p.hipWidth)))
    let encoder = JSONEncoder()
    // 키 순서를 고정해 같은 비율이면 늘 같은 글자가 나온다 — 교환 폴더에서 바뀐 곳만 보이게.
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(body)
  }

  /// 파일에 없는 팔·손·발은 그 등신의 기본값으로 채운다.
  /// 규칙을 어긴 값은 고치지 않고 거절한다 — 남이 쓴 파일의 값을 몰래 바꿔 들이지 않기 위해.
  public static func decode(
    _ data: Data
  ) throws(ProportionsFileError) -> (id: String, proportions: ProportionSet) {
    let decoder = JSONDecoder()
    let header: Header
    do { header = try decoder.decode(Header.self, from: data) } catch { throw problem(error) }
    // 형식·버전을 먼저 본다 — 더 새 버전은 필드 모양이 달라도 「빠진 필드」가 아니라 「새 버전」으로 알리게.
    guard header.format == format else { throw .wrongFormat(found: header.format) }
    guard let version = header.version else { throw .missingField("version") }
    guard version <= Format.version else { throw .newerVersion(version) }
    guard version >= 1 else { throw .invalidField("version") }

    let body: Body
    do { body = try decoder.decode(Body.self, from: data) } catch { throw problem(error) }
    let limbs = ProportionSet.defaults(heads: body.heads)
    let proportions = ProportionSet(
      heads: body.heads, shoulder: body.lines.shoulder, crotch: body.lines.crotch,
      knee: body.lines.knee, shoulderWidth: body.widths.shoulder, hipWidth: body.widths.hip,
      armReach: limbs.armReach, hand: limbs.hand, foot: limbs.foot)

    var violations = proportions.violations
    if !(abs(body.lines.chin - proportions.chin) <= ProportionSet.tolerance) {
      let message =
        "턱 \(formatHeight(body.lines.chin)): 늘 등신 − 1(\(formatHeight(proportions.chin)))이어야 합니다."
      violations.insert(ProportionSet.Violation(field: "lines.chin", message: message), at: 0)
    }
    guard violations.isEmpty else { throw .ruleViolation(violations) }
    return (body.id, proportions)
  }

  /// 명세: 소수 셋째 자리까지 쓴다.
  static func rounded(_ value: Double) -> Double {
    (value * 1000).rounded() / 1000
  }

  private static func problem(_ error: any Error) -> ProportionsFileError {
    guard let error = error as? DecodingError else { return .unreadable }
    switch error {
    case .keyNotFound(let key, let context):
      return .missingField(path(context.codingPath + [key]))
    case .valueNotFound(_, let context):
      return context.codingPath.isEmpty ? .unreadable : .missingField(path(context.codingPath))
    case .typeMismatch(_, let context), .dataCorrupted(let context):
      return context.codingPath.isEmpty ? .unreadable : .invalidField(path(context.codingPath))
    @unknown default:
      return .unreadable
    }
  }

  private static func path(_ keys: [any CodingKey]) -> String {
    keys.map(\.stringValue).joined(separator: ".")
  }

  private struct Header: Decodable {
    let format: String?
    let version: Int?

    private enum CodingKeys: String, CodingKey { case format, version }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      // 글자가 아닌 format도 「다른 형식」이다.
      format = try? c.decodeIfPresent(String.self, forKey: .format)
      version = try c.decodeIfPresent(Int.self, forKey: .version)
    }
  }

  private struct Body: Codable {
    let format: String
    let version: Int
    let id: String
    let heads: Double
    let lines: Lines
    let widths: Widths

    struct Lines: Codable {
      let chin: Double
      let shoulder: Double
      let crotch: Double
      let knee: Double
    }

    struct Widths: Codable {
      let shoulder: Double
      let hip: Double
    }
  }
}

public enum ProportionsFileError: Error, Equatable, Sendable {
  /// JSON 객체가 아니다.
  case unreadable
  case wrongFormat(found: String?)
  case newerVersion(Int)
  /// 경로(예: `lines.knee`).
  case missingField(String)
  /// 값의 종류가 다르다(예: 숫자 자리에 글자).
  case invalidField(String)
  case ruleViolation([ProportionSet.Violation])

  /// 사용자에게 보일 문구.
  public var message: String {
    switch self {
    case .unreadable:
      return "비율 파일을 불러오지 못했습니다. JSON 형식이 아닙니다."
    case .wrongFormat(let found):
      let detail = found.map { "format이 \"\($0)\"입니다." } ?? "format 값이 없습니다."
      return "비율 파일(proportions.json)이 아닙니다. \(detail)"
    case .newerVersion(let version):
      return "더 새 형식(version \(version))의 비율 파일이라 불러오지 않았습니다. "
        + "이 앱은 version \(Format.version)까지 읽습니다."
    case .missingField(let field):
      return "비율 파일에 \(field) 값이 없습니다."
    case .invalidField(let field):
      return "비율 파일의 \(field) 값이 올바른 형식이 아닙니다."
    case .ruleViolation(let violations):
      return (["비율 파일의 값이 규칙에 맞지 않아 불러오지 않았습니다."] + violations.map { "· \($0.message)" })
        .joined(separator: "\n")
    }
  }
}

extension ProportionsFileError: LocalizedError {
  public var errorDescription: String? { message }
}
