import Foundation
import Testing

@testable import FolioCore

@Suite("설정화 문서의 비율 (명세 3단계)")
struct CharacterDocumentProportionTests {
  private static let layerA = "8C1D4C3E-2B7A-4E55-9F0B-3C2E1A0D9B11"
  private static let layerB = "1F0E2D3C-4B5A-4978-8695-A4B3C2D1E0F9"

  /// 비율이 들어오기 전 앱이 쓴 document.json 그대로.
  private static let legacyJSON = """
    {"id":"leader","heads":5.5,"guideVisible":true,"guideOpacity":0.8,
     "layers":[{"id":"\(layerA)","name":"밑그림","isVisible":true,"opacity":0.4},
               {"id":"\(layerB)","name":"선","isVisible":false,"opacity":1}],
     "activeLayerID":"\(layerB)"}
    """

  @Test func 비율_키가_없는_옛_문서는_그_등신의_기본값으로_열고_레이어는_그대로다() throws {
    let document = try JSONDecoder().decode(
      CharacterDocument.self, from: Data(Self.legacyJSON.utf8))
    #expect(document.proportions == .defaults(heads: 5.5))
    #expect(document.heads == 5.5)
    #expect(document.id == "leader" && document.guideVisible && document.guideOpacity == 0.8)
    #expect(document.layers.map(\.name) == ["밑그림", "선"])
    #expect(document.layers.map(\.id.uuidString) == [Self.layerA, Self.layerB])
    #expect(document.layers[0].opacity == 0.4 && !document.layers[1].isVisible)
    #expect(document.activeLayerID.uuidString == Self.layerB)
  }

  @Test func 옛_문서를_다시_저장하면_비율이_들어가고_그대로_다시_열린다() throws {
    let legacy = try JSONDecoder().decode(
      CharacterDocument.self, from: Data(Self.legacyJSON.utf8))
    let saved = try JSONEncoder().encode(legacy)
    let object = try JSONSerialization.jsonObject(with: saved) as? [String: Any]
    #expect(object?["proportions"] != nil)
    #expect(try JSONDecoder().decode(CharacterDocument.self, from: saved) == legacy)
  }

  @Test func 고친_비율은_저장했다_열어도_그대로다() throws {
    var document = CharacterDocument.new(id: "leader")
    document.proportions.set(.shoulderWidth, to: 1.8)
    document.proportions.set(.crotch, to: 3.2)
    document.proportions.set(.armReach, to: 2.5)
    let reopened = try JSONDecoder().decode(
      CharacterDocument.self, from: JSONEncoder().encode(document))
    #expect(reopened == document)
    #expect(reopened.proportions.shoulderWidth == 1.8 && reopened.proportions.crotch == 3.2)
    #expect(!reopened.proportions.isDefault)
  }

  // 등신의 출처는 proportions 하나다. 같이 쓰는 heads 키는 이전 빌드용이라 읽지 않는다.
  @Test func 비율이_있으면_heads_키는_보지_않는다() throws {
    var proportions = ProportionSet.defaults(heads: 4)
    proportions.set(.knee, to: 0.7)
    let body = try JSONEncoder().encode(proportions)
    let json = """
      {"id":"c","heads":9,"proportions":\(String(decoding: body, as: UTF8.self)),
       "guideVisible":true,"guideOpacity":1,
       "layers":[{"id":"\(Self.layerA)","name":"레이어 1","isVisible":true,"opacity":1}],
       "activeLayerID":"\(Self.layerA)"}
      """
    let document = try JSONDecoder().decode(CharacterDocument.self, from: Data(json.utf8))
    #expect(document.heads == 4)
    #expect(document.proportions == proportions)
  }

  @Test func 새_문서는_처음_등신의_기본_비율이다() {
    let document = CharacterDocument.new(id: "c")
    #expect(document.heads == Format.headsDefault)
    #expect(document.proportions == .defaults(heads: Format.headsDefault))
    #expect(document.proportions.isDefault)
  }
}
