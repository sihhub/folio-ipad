import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

@Suite("장면 문서")
struct SceneDocumentTests {
  @Test func 새_장면은_레이어_한_장과_보이는_구도_가이드로_시작한다() {
    let scene = SceneDocument.new(name: "장면 1", aspect: .tall)
    #expect(scene.layers.map(\.name) == ["레이어 1"])
    #expect(scene.activeLayerID == scene.layers[0].id)
    #expect(scene.guideVisible && scene.guideOpacity == 1)
    // 마네킹 비율은 캐릭터가 아니라 장면이 지니고, 처음은 0단계 기본값이다.
    #expect(scene.proportions == .defaults(heads: 7))
    #expect(scene.settings == SceneSettings(aspect: .tall))
    #expect(SceneDocument.isValidID(scene.id))
    // 새 장면은 구도 잡기로 열리고, 처음 열 때 빠른 구도(전신·눈높이·30°·표준 렌즈)로 카메라를 잡는다.
    #expect(scene.mode == .framing)
    #expect(scene.settings.camera == nil)
    var opened = scene
    let filled = opened.fillCamera()
    #expect(filled)
    #expect(
      opened.settings.camera
        == SceneCameraState.quick(
          shot: .full, angle: .eye, direction: 30, lens: .standard, motion: .stand, aspect: .tall,
          proportions: .defaults(heads: 7)))
    opened.proportions = .defaults(heads: 3)
    let refilled = opened.fillCamera()
    #expect(!refilled)
  }

  @Test func 캔버스는_고른_화면_비율의_크기다() {
    for aspect in FrameAspect.allCases {
      let scene = SceneDocument.new(name: "장면", aspect: aspect)
      #expect(scene.canvasSize == aspect.canvasSize)
      #expect(max(scene.canvasSize.width, scene.canvasSize.height) == 3840)
    }
  }

  @Test func 레이어_조작은_설정화와_같다() {
    var sheet = CharacterDocument.new(id: "c")
    var scene = SceneDocument.new(name: "장면 1")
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
    var scene = SceneDocument.new(
      name: "옥상 결투", aspect: .cinema,
      proportions: .defaults(heads: 5.5, build: .muscular, exaggeration: 0.4))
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

  @Test func 손대지_않은_빠른_구도는_몸을_바꾸면_새_몸에_다시_맞춘다() {
    var scene = SceneDocument.new(name: "장면 1")
    scene.fillCamera()
    let body = ProportionSet.defaults(heads: 4, build: .deformed, exaggeration: 0.5)
    scene.setProportions(body)
    #expect(scene.proportions == body)
    #expect(scene.settings.camera == scene.settings.quickCamera(lens: .standard, proportions: body))
    // 카메라를 아직 잡지 않은 장면은 열 때 새 몸으로 잡는다.
    var fresh = SceneDocument.new(name: "장면 2")
    fresh.setProportions(body)
    #expect(fresh.settings.camera == nil)
    fresh.fillCamera()
    #expect(fresh.settings.camera == fresh.settings.quickCamera(lens: .standard, proportions: body))
  }

  @Test func 손으로_잡은_카메라는_키가_바뀐_만큼_늘이고_줄인다() throws {
    var scene = SceneDocument.new(name: "장면 1")
    scene.fillCamera()
    var camera = try #require(scene.settings.camera)
    camera.direction = 200
    camera.pitch = -25
    camera.roll = 12
    camera.frame = CGPoint(x: 0.3, y: 0.6)
    camera.distance *= 1.5
    scene.settings.camera = camera

    scene.setProportions(.defaults(heads: 3.5))

    let moved = try #require(scene.settings.camera)
    #expect(abs(moved.distance - camera.distance * 0.5) < 1e-9)
    #expect(abs(moved.target.y - camera.target.y * 0.5) < 1e-9)
    // 손으로 찾은 각도·프레임 안 위치·기울기·렌즈는 그대로다.
    #expect(moved.direction == 200 && moved.pitch == -25 && moved.roll == 12)
    #expect(moved.frame == camera.frame && moved.lens == camera.lens)

    // 키가 그대로인 체형·과장은 카메라를 옮기지 않는다.
    scene.setProportions(.defaults(heads: 3.5, build: .heavy, exaggeration: 1))
    #expect(scene.settings.camera == moved)
  }

  @Test func 몸은_장면과_함께_저장된다() throws {
    var scene = SceneDocument.new(name: "장면 1")
    var body = ProportionSet.defaults(heads: 8, build: .feminine, exaggeration: 0.7)
    body.set(.shoulderWidth, to: body.shoulderWidth * 1.2)
    scene.setProportions(body)
    let read = try JSONDecoder().decode(SceneDocument.self, from: JSONEncoder().encode(scene))
    #expect(read.proportions == body)
    #expect(!read.proportions.isDefault)
  }

  /// 캐릭터에 딸려 있던 옛 장면 문서(`characterID`, 비율 없음)도 그대로 열린다.
  @Test func 옛_장면_문서는_0단계_기본값_몸으로_열린다() throws {
    let json = """
      {"id":"s1","name":"옛 장면","characterID":"leader",
       "settings":{"aspect":"tall","motion":"walk","shot":"knee","angle":"low","yaw":45,"dutch":0,
                   "composition":"diagonal","showsFloor":false},
       "layers":[{"id":"5C1E3D2A-0000-4000-8000-000000000002","name":"레이어 1","isVisible":true,"opacity":1}],
       "activeLayerID":"5C1E3D2A-0000-4000-8000-000000000002","guideVisible":true,"guideOpacity":1}
      """
    let scene = try JSONDecoder().decode(SceneDocument.self, from: Data(json.utf8))
    #expect(scene.proportions == .defaults(heads: 7))
    #expect(scene.settings.aspect == .tall && scene.name == "옛 장면")
    let keys = try JSONSerialization.jsonObject(with: JSONEncoder().encode(scene)) as? [String: Any]
    #expect(keys?["characterID"] == nil && keys?["proportions"] != nil)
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
