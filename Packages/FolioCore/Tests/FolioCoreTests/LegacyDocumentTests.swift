import Foundation
import Testing

@testable import FolioCore

/// 예전 문서(명세 「서재와 책 › 예전 문서」). 자료는 비율·구도 기능이 있던 빌드가 실제로 쓴 문서다:
/// 설정화(비율), 3D 세계가 있는 미술 설정, 분류·놓이는 곳이 있는 물건 설정, 마네킹·카메라가 있는 장면.
@Suite("예전 문서")
struct LegacyDocumentTests {
  private func fixture(_ name: String) throws -> Data {
    let url = try #require(
      Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/Legacy"))
    return try Data(contentsOf: url)
  }

  private func object(_ data: Data) throws -> [String: JSONValue] {
    try JSONDecoder().decode([String: JSONValue].self, from: data)
  }

  private struct Case {
    var file: String
    var kind: LegacyKind
    var canvas: (width: Int, height: Int)
    var name: String
  }

  private let cases = [
    Case(file: "character", kind: .sheet, canvas: (6000, 2400), name: "예전 캐릭터"),
    Case(file: "world", kind: .world, canvas: (3840, 2160), name: "예전 미술"),
    Case(file: "design", kind: .design, canvas: (6000, 2400), name: "예전 물건"),
    Case(file: "scene", kind: .scene, canvas: (3840, 2160), name: "장면 1"),
  ]

  private func id(_ raw: [String: JSONValue]) -> String {
    if case .string(let id) = raw["id"] { return id }
    return ""
  }

  @Test func 레이어만_보이는_그림으로_그_문서의_캔버스_크기로_연다() throws {
    for c in cases {
      let data = try fixture(c.file)
      let document = try LegacyDocument(kind: c.kind, id: id(try object(data)), data: data)
      #expect(document.canvasSize == c.canvas, "\(c.file)")
      #expect(document.name == c.name, "\(c.file)")
      #expect(document.layers.map(\.name) == ["레이어 1"], "\(c.file)")
      #expect(document.activeLayerID == document.layers[0].id)
      #expect(document.mirrorX == nil && document.pictureView == nil && document.underlay == nil)
    }
  }

  @Test func 종류마다_놓이는_탭() {
    #expect(LegacyKind.allCases.map(\.tab) == [.character, .world, .object, .story])
  }

  @Test func 고치지_않고_저장하면_모든_키가_그대로다() throws {
    for c in cases {
      let data = try fixture(c.file)
      let before = try object(data)
      let document = try LegacyDocument(kind: c.kind, id: id(before), data: data)
      let after = try object(document.encoded())
      #expect(after == before, "\(c.file)")
    }
  }

  @Test func 고쳐_저장해도_예전_값은_그대로고_고친_값만_바뀐다() throws {
    for c in cases {
      let data = try fixture(c.file)
      let before = try object(data)
      var document = try LegacyDocument(kind: c.kind, id: id(before), data: data)
      document.addLayer()
      document.layers[0].opacity = 0.5
      document.pictureView = .pencil
      document.mirrorX = 812.5
      if c.kind != .sheet { document.name = "새 이름" }
      let saved = try document.encoded()
      let after = try object(saved)
      let edited: Set<String> = ["layers", "activeLayerID", "name", "pictureView", "mirrorX"]
      for (key, value) in before where !edited.contains(key) {
        #expect(after[key] == value, "\(c.file): \(key)")
      }
      // 설정화의 이름은 폴더 이름(캐릭터 이름)이라 문서에 쓰지 않는다.
      #expect(after["name"] == (c.kind == .sheet ? before["name"] : .string("새 이름")))
      let again = try LegacyDocument(kind: c.kind, id: document.id, data: saved)
      #expect(try object(again.encoded()) == after, "\(c.file)")
      #expect(again.layers.count == 2 && again.layers[0].opacity == 0.5)
      #expect(again.pictureView == .pencil && again.mirrorX == 812.5)
    }
  }

  @Test func 비율_카메라_3D_세계_분류_놓이는_곳이_남는다() throws {
    let sheet = try object(fixture("character"))
    #expect(sheet["proportions"]?["heads"] == .int(7) && sheet["heads"] == .int(7))
    let world = try object(fixture("world"))
    #expect(world["blockWorld"]?["world"] == .string("mountainTemple"))
    #expect(world["blockWorld"]?["camera"]?["lens"] == .string("wide"))
    let design = try object(fixture("design"))
    #expect(design["kind"] == .string("tool") && design["size"] == .int(2))
    #expect(design["placeIDs"] == .array([.string("ec5fc33f-879a-446d-931e-494219153c53")]))
    let scene = try object(fixture("scene"))
    #expect(scene["settings"]?["motion"] == .string("run"))
    #expect(scene["settings"]?["camera"]?["distance"] != nil)
    // 소수는 읽은 값 그대로 다시 쓴다.
    let data = try fixture("character")
    let saved = try LegacyDocument(kind: .sheet, id: "예전 캐릭터", data: data).encoded()
    #expect(try object(saved)["proportions"]?["foot"] == .double(0.8200000000000001))
  }

  @Test func 모르는_키와_밑깔림도_그대로_다시_쓴다() throws {
    let layer = UUID()
    let json = """
      {"id":"t1","name":"따라 그린 장면","tracing":true,"mode":"drawing",
       "settings":{"aspect":"tall","motion":"walk","composition":"golden"},
       "underlay":{"fileName":"underlay.jpg","opacity":0.35,"isVisible":true},
       "futureKey":{"a":[1,2.5,true,null,"x"]},
       "layers":[{"id":"\(layer.uuidString)","name":"레이어 1","isVisible":true,"opacity":1}],
       "activeLayerID":"\(layer.uuidString)","guideVisible":false,"guideOpacity":0.4}
      """
    let before = try object(Data(json.utf8))
    var scene = try LegacyDocument(kind: .scene, id: "t1", data: Data(json.utf8))
    #expect(scene.canvasSize == (2160, 3840))
    #expect(scene.underlay == ReferenceUnderlay(fileName: "underlay.jpg"))
    scene.underlay?.isVisible = false
    let after = try object(scene.encoded())
    #expect(after["futureKey"] == before["futureKey"] && after["tracing"] == .bool(true))
    #expect(after["guideVisible"] == .bool(false) && after["guideOpacity"] == .double(0.4))
    #expect(after["underlay"]?["isVisible"] == .bool(false))
    #expect(after["underlay"]?["fileName"] == .string("underlay.jpg"))
  }

  @Test func 폴더_이름이_곧_id다() throws {
    let data = try fixture("design")
    let document = try LegacyDocument(kind: .design, id: "다른-폴더", data: data)
    #expect(try object(document.encoded())["id"] == .string("다른-폴더"))
    #expect(LegacyKind.sheet.isValidID("주인공") && !LegacyKind.sheet.isValidID("a/b"))
    #expect(LegacyKind.world.isValidID("w-1") && !LegacyKind.scene.isValidID("주인공"))
  }

  @Test func 비율을_모르는_문서도_연다() throws {
    let layer = UUID()
    let json = """
      {"id":"w","name":"미술","aspect":"someday",
       "layers":[{"id":"\(layer.uuidString)","name":"레이어 1","isVisible":true,"opacity":1}],
       "activeLayerID":"\(layer.uuidString)"}
      """
    let world = try LegacyDocument(kind: .world, id: "w", data: Data(json.utf8))
    #expect(world.canvasSize == FrameAspect.wide.canvasSize)
    #expect(FrameAspect.allCases.map { $0.canvasSize.width } == [3840, 3840, 3840, 2160, 3840])
  }
}
