import Foundation

/// 이름 붙은 비율(명세 3단계 「비율 프리셋」). 앱 안에 저장하며 약속이 아니다.
public struct ProportionPreset: Codable, Identifiable, Equatable, Sendable {
  public let id: UUID
  /// 이름 규칙(비지 않음, 겹치지 않음)은 목록 전체를 봐야 지킬 수 있어 `PresetLibrary`로만 바꾼다.
  public internal(set) var name: String
  public var proportions: ProportionSet

  init(id: UUID = UUID(), name: String, proportions: ProportionSet) {
    self.id = id
    self.name = name
    self.proportions = proportions
  }
}

/// 프리셋 목록. 저장은 앱이 이 값을 통째로 인코딩해서 한다.
public struct PresetLibrary: Codable, Equatable, Sendable {
  public private(set) var presets: [ProportionPreset]

  public init(presets: [ProportionPreset] = []) {
    self.presets = presets
  }

  public func preset(_ id: UUID) -> ProportionPreset? {
    presets.first { $0.id == id }
  }

  /// 이름이 비면 더하지 않는다(nil). 겹치는 이름은 뒤에 번호를 붙인다.
  @discardableResult
  public mutating func add(name: String, proportions: ProportionSet) -> ProportionPreset? {
    guard let base = Self.cleaned(name) else { return nil }
    let preset = ProportionPreset(name: uniqueName(base, excluding: nil), proportions: proportions)
    presets.append(preset)
    return preset
  }

  /// 바뀐 이름(번호가 붙었을 수 있다)을 돌려준다. 빈 이름이거나 없는 프리셋이면 그대로 두고 nil.
  @discardableResult
  public mutating func rename(_ id: UUID, to name: String) -> String? {
    guard let base = Self.cleaned(name), let index = presets.firstIndex(where: { $0.id == id })
    else { return nil }
    let unique = uniqueName(base, excluding: id)
    presets[index].name = unique
    return unique
  }

  public mutating func update(_ id: UUID, proportions: ProportionSet) {
    guard let index = presets.firstIndex(where: { $0.id == id }) else { return }
    presets[index].proportions = proportions
  }

  public mutating func remove(_ id: UUID) {
    presets.removeAll { $0.id == id }
  }

  /// 입힐 값. 값 타입이라 복사본이 나간다 — 나중에 프리셋을 고치거나 지워도 이미 입힌 캐릭터는 그대로다.
  public func apply(_ id: UUID) -> ProportionSet? {
    preset(id)?.proportions
  }

  private static func cleaned(_ name: String) -> String? {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  // 자기 이름과는 겹친다고 보지 않는다 — 같은 이름으로 바꾸면 그대로 남게.
  private func uniqueName(_ base: String, excluding id: UUID?) -> String {
    let taken = Set(presets.filter { $0.id != id }.map(\.name))
    guard taken.contains(base) else { return base }
    var number = 2
    while taken.contains("\(base) \(number)") { number += 1 }
    return "\(base) \(number)"
  }
}
