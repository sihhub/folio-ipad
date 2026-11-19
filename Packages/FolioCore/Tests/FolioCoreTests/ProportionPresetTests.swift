import Foundation
import Testing

@testable import FolioCore

extension PresetLibrary {
  /// `#require`는 mutating 호출을 감쌀 수 없어서 한 번 꺼내 둔다.
  fileprivate mutating func adding(_ name: String, _ proportions: ProportionSet) throws
    -> ProportionPreset
  {
    let added = add(name: name, proportions: proportions)
    return try #require(added)
  }
}

@Suite("비율 프리셋 (명세 3단계)")
struct ProportionPresetTests {
  private static var custom: ProportionSet {
    var p = ProportionSet.defaults(heads: 5)
    p.set(.crotch, to: 2.4)
    p.set(.hand, to: 0.6)
    return p
  }

  @Test func 더하면_목록_끝에_붙고_이름_앞뒤_공백은_뺀다() throws {
    var library = PresetLibrary()
    library.add(name: "첫째", proportions: .defaults(heads: 7))
    let added = try library.adding("  작품풍 5등신 \n", Self.custom)
    #expect(added.name == "작품풍 5등신")
    #expect(library.presets.map(\.name) == ["첫째", "작품풍 5등신"])
    #expect(library.preset(added.id)?.proportions == Self.custom)
  }

  @Test func 빈_이름은_거부한다() throws {
    var library = PresetLibrary()
    #expect(library.add(name: "", proportions: Self.custom) == nil)
    #expect(library.add(name: "  \n", proportions: Self.custom) == nil)
    #expect(library.presets.isEmpty)

    let preset = try library.adding("작품풍", Self.custom)
    #expect(library.rename(preset.id, to: "   ") == nil)
    #expect(library.preset(preset.id)?.name == "작품풍")
  }

  @Test func 겹치는_이름은_뒤에_번호를_붙인다() throws {
    var library = PresetLibrary()
    let first = try library.adding("작품풍", Self.custom)
    let second = try library.adding("작품풍", Self.custom)
    let third = try library.adding("작품풍", Self.custom)
    #expect([first, second, third].map(\.name) == ["작품풍", "작품풍 2", "작품풍 3"])

    let other = try library.adding("다른 것", Self.custom)
    #expect(library.rename(other.id, to: "작품풍 2") == "작품풍 2 2")
    #expect(library.rename(other.id, to: "작품풍") == "작품풍 4")
    // 자기 이름과는 겹친다고 보지 않는다.
    #expect(library.rename(third.id, to: "작품풍 3") == "작품풍 3")
    #expect(library.rename(third.id, to: " 작품풍 ") == "작품풍 3")
  }

  @Test func 없는_프리셋은_이름을_바꾸지_않는다() {
    var library = PresetLibrary()
    #expect(library.rename(UUID(), to: "이름") == nil)
    #expect(library.presets.isEmpty)
  }

  @Test func 지우면_목록에서_빠진다() throws {
    var library = PresetLibrary()
    let keep = try library.adding("남김", Self.custom)
    let gone = try library.adding("지움", Self.custom)
    library.remove(gone.id)
    #expect(library.presets.map(\.id) == [keep.id])
    #expect(library.preset(gone.id) == nil)
    #expect(library.apply(gone.id) == nil)
    // 지운 이름은 다시 번호 없이 쓸 수 있다.
    #expect(library.add(name: "지움", proportions: Self.custom)?.name == "지움")
  }

  @Test func 입힌_뒤_프리셋을_고치거나_지워도_입힌_값은_그대로다() throws {
    var library = PresetLibrary()
    let preset = try library.adding("작품풍", Self.custom)
    let character = try #require(library.apply(preset.id))
    #expect(character == Self.custom)

    var changed = Self.custom
    changed.set(.knee, to: 0.5)
    library.update(preset.id, proportions: changed)
    #expect(library.preset(preset.id)?.proportions == changed)
    #expect(character == Self.custom)

    library.remove(preset.id)
    #expect(character == Self.custom)
  }

  @Test func 저장했다_읽으면_같은_목록이다() throws {
    var library = PresetLibrary()
    library.add(name: "하나", proportions: Self.custom)
    library.add(name: "둘", proportions: .defaults(heads: 8.5))
    let data = try JSONEncoder().encode(library)
    #expect(try JSONDecoder().decode(PresetLibrary.self, from: data) == library)
  }
}
