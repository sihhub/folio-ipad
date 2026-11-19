import Foundation
import Testing

@testable import FolioCore

@Suite("장면 문서")
struct SceneDocumentTests {
  @Test func 새_장면은_레이어_한_장과_보이는_구도_가이드로_시작한다() {
    let scene = SceneDocument.new(name: "장면 1", characterID: "leader", aspect: .tall)
    #expect(scene.layers.map(\.name) == ["레이어 1"])
    #expect(scene.activeLayerID == scene.layers[0].id)
    #expect(scene.guideVisible && scene.guideOpacity == 1)
    #expect(scene.characterID == "leader")
    #expect(scene.settings == SceneSettings(aspect: .tall))
    #expect(SceneDocument.isValidID(scene.id))
    // 새 장면은 구도 잡기로 열리고, 처음 열 때 빠른 구도(전신·눈높이·30°·표준 렌즈)로 카메라를 잡는다.
    #expect(scene.mode == .framing)
    #expect(scene.settings.camera == nil)
    var opened = scene
    let filled = opened.fillCamera(proportions: .defaults(heads: 7))
    #expect(filled)
    #expect(
      opened.settings.camera
        == SceneCameraState.quick(
          shot: .full, angle: .eye, direction: 30, lens: .standard, motion: .stand, aspect: .tall,
          proportions: .defaults(heads: 7)))
    let refilled = opened.fillCamera(proportions: .defaults(heads: 3))
    #expect(!refilled)
  }

  @Test func 캔버스는_고른_화면_비율의_크기다() {
    for aspect in FrameAspect.allCases {
      let scene = SceneDocument.new(name: "장면", characterID: "c", aspect: aspect)
      #expect(scene.canvasSize == aspect.canvasSize)
      #expect(max(scene.canvasSize.width, scene.canvasSize.height) == 3840)
    }
  }

  @Test func 레이어_조작은_설정화와_같다() {
    var sheet = CharacterDocument.new(id: "c")
    var scene = SceneDocument.new(name: "장면 1", characterID: "c")
    func names() -> ([String], [String]) {
      (sheet.layers.map(\.name), scene.layers.map(\.name))
    }
    func activeNames() -> (String?, String?) {
      (
        sheet.activeIndex.map { sheet.layers[$0].name },
        scene.activeIndex.map { scene.layers[$0].name }
      )
    }

    sheet.addLayer()
    scene.addLayer()
    sheet.addLayer()
    scene.addLayer()
    #expect(names().0 == ["레이어 1", "레이어 2", "레이어 3"])
    #expect(names().0 == names().1)
    #expect(activeNames().0 == "레이어 3" && activeNames().0 == activeNames().1)

    sheet.moveLayer(sheet.layers[2].id, by: -2)
    scene.moveLayer(scene.layers[2].id, by: -2)
    #expect(names().0 == ["레이어 3", "레이어 1", "레이어 2"])
    #expect(names().0 == names().1)

    #expect(sheet.removeLayer(sheet.layers[1].id) == scene.removeLayer(scene.layers[1].id))
    #expect(names().0 == names().1)
    #expect(activeNames().0 == activeNames().1)

    sheet.removeLayer(sheet.layers[0].id)
    scene.removeLayer(scene.layers[0].id)
    #expect(sheet.removeLayer(sheet.layers[0].id) == false)
    #expect(scene.removeLayer(scene.layers[0].id) == false)
    #expect(names().1.count == 1)
  }

  @Test func 저장했다_다시_읽으면_같다() throws {
    var scene = SceneDocument.new(name: "옥상 결투", characterID: "leader", aspect: .cinema)
    scene.settings.motion = .swing
    scene.settings.applyQuick(
      shot: .bust, angle: .low, direction: 135, proportions: .defaults(heads: 6))
    scene.settings.camera?.roll = -12.5
    scene.settings.camera?.lens = .wide
    scene.mode = .drawing
    scene.settings.showsFloor = false
    scene.guideOpacity = 0.4
    scene.addLayer()
    let data = try JSONEncoder().encode(scene)
    #expect(try JSONDecoder().decode(SceneDocument.self, from: data) == scene)
  }

  @Test func 폴더_이름으로_위험한_id는_받지_않는다() {
    #expect(SceneDocument.isValidID(SceneDocument.makeID()))
    #expect(SceneDocument.isValidID("scene_01"))
    for bad in [
      "", "..", "../x", "a/b", "a:b", ".hidden", "-x", "장면", String(repeating: "a", count: 65),
    ] {
      #expect(!SceneDocument.isValidID(bad), "\(bad)")
    }
  }

  @Test func 이름은_앞뒤_공백을_빼고_비면_받지_않는다() {
    #expect(SceneDocument.cleanedName("  달리기 컷 ") == "달리기 컷")
    #expect(SceneDocument.cleanedName(" \n ") == nil)
  }

  @Test func 기본_이름은_다음_번호다() {
    #expect(SceneDocument.defaultName(existing: []) == "장면 1")
    #expect(SceneDocument.defaultName(existing: ["장면 1", "장면 3", "옥상"]) == "장면 4")
  }

  // 이미 저장된 설정화 문서가 장면이 들어온 뒤에도 그대로 열려야 한다.
  @Test func 설정화_문서_형식은_그대로다() throws {
    let json = """
      {"id":"leader","heads":6.5,"guideVisible":false,"guideOpacity":0.5,
       "layers":[{"id":"8C1D4C3E-2B7A-4E55-9F0B-3C2E1A0D9B11","name":"레이어 1",
                  "isVisible":true,"opacity":1}],
       "activeLayerID":"8C1D4C3E-2B7A-4E55-9F0B-3C2E1A0D9B11"}
      """
    let document = try JSONDecoder().decode(CharacterDocument.self, from: Data(json.utf8))
    #expect(document.id == "leader" && document.heads == 6.5 && !document.guideVisible)
    let keys =
      try JSONSerialization.jsonObject(with: JSONEncoder().encode(document)) as? [String: Any]
    // 비율(3단계)이 더해졌다. heads는 이전 빌드가 읽을 수 있게 함께 쓴다.
    #expect(
      Set((keys ?? [:]).keys)
        == [
          "id", "heads", "proportions", "guideVisible", "guideOpacity", "layers", "activeLayerID",
        ])
  }
}
