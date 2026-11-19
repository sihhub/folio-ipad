import Foundation

public struct HeightLines: Sendable, Equatable {
  public var heads: Double
  public var chin: Double
  public var shoulder: Double
  public var crotch: Double
  public var knee: Double

  public init(heads: Double, chin: Double, shoulder: Double, crotch: Double, knee: Double) {
    self.heads = heads
    self.chin = chin
    self.shoulder = shoulder
    self.crotch = crotch
    self.knee = knee
  }

  /// 등신마다 정한 애니메이션 비율(명세 「0단계 기본값」). 사이 등신은 앞뒤 값을 직선으로 잇는다.
  /// 머리만 키운 사람 비율 공식은 낮은 등신에서 팔다리가 길고 몸통이 짧아 보여서 표로 바꿨다.
  public static func defaults(heads: Double) -> HeightLines {
    let row = interpolatedRow(heads)
    let shoulder = heads - row.neckDrop
    return HeightLines(
      heads: heads, chin: heads - 1, shoulder: shoulder, crotch: row.crotch, knee: row.crotch / 2)
  }

  /// (등신, 머리 끝 − 어깨, 가랑이 높이)
  static let table: [(heads: Double, neckDrop: Double, crotch: Double)] = [
    (3, 1.15, 1.1), (4, 1.25, 1.6), (5, 1.3, 2.15), (6, 1.35, 2.82), (7, 1.4, 3.5),
    (8, 1.4, 4.05), (9, 1.45, 4.6),
  ]

  private static func interpolatedRow(_ heads: Double) -> (neckDrop: Double, crotch: Double) {
    let rows = table
    if heads <= rows[0].heads { return (rows[0].neckDrop, rows[0].crotch * heads / rows[0].heads) }
    for (a, b) in zip(rows, rows.dropFirst()) where heads <= b.heads {
      let t = (heads - a.heads) / (b.heads - a.heads)
      return (a.neckDrop + (b.neckDrop - a.neckDrop) * t, a.crotch + (b.crotch - a.crotch) * t)
    }
    let last = rows[rows.count - 1]
    return (last.neckDrop, last.crotch * heads / last.heads)
  }

  // 가슴·허리는 그리기 보조선이라 proportions.json의 비교 대상(lines)과 나눠 둔다.
  public var guide: (chest: Double, waist: Double) {
    let torso = shoulder - crotch
    return (shoulder - torso * 0.3, shoulder - torso * 0.65)
  }

  public var labeled: [LabeledLine] {
    let g = guide
    return [
      LabeledLine(name: "머리 끝", height: heads, kind: .edge),
      LabeledLine(name: "턱", height: chin, kind: .joint),
      LabeledLine(name: "어깨", height: shoulder, kind: .joint),
      LabeledLine(name: "가슴", height: g.chest, kind: .guide),
      LabeledLine(name: "허리", height: g.waist, kind: .guide),
      LabeledLine(name: "가랑이", height: crotch, kind: .joint),
      LabeledLine(name: "무릎", height: knee, kind: .joint),
      LabeledLine(name: "발바닥", height: 0, kind: .edge),
    ]
  }
}

public struct LabeledLine: Sendable, Equatable {
  public enum Kind: Sendable { case edge, joint, guide }
  public let name: String
  public let height: Double
  public let kind: Kind
}

public func formatHeight(_ value: Double) -> String {
  let rounded = (value * 1000).rounded() / 1000
  if rounded == rounded.rounded() { return String(Int(rounded)) }
  var text = String(format: "%.3f", rounded)
  while text.hasSuffix("0") { text.removeLast() }
  return text
}
