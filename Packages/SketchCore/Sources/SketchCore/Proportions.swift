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

  public static func defaults(heads: Double) -> HeightLines {
    let chin = heads - 1
    return HeightLines(
      heads: heads, chin: chin, shoulder: chin - 0.4, crotch: heads / 2, knee: heads / 4)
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
