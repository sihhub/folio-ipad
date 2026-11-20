import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

@Suite("미술 설정(옛 세계관 스케치)")
struct WorldDocumentTests {
  @Test func 새_세계관은_레이어_한_장과_3분할_구도선으로_시작한다() {
    let world = WorldDocument.new(name: "항구", aspect: .cinema)
    #expect(world.layers.map(\.name) == ["레이어 1"])
    #expect(world.activeLayerID == world.layers[0].id)
    #expect(world.guideVisible && world.guideOpacity == 1)
    #expect(world.composition == .thirds)
    #expect(world.canvasSize == FrameAspect.cinema.canvasSize)
    #expect(WorldDocument.isValidID(world.id))
  }

  @Test func 가이드는_고른_구도선뿐이다() {
    for aspect in FrameAspect.allCases {
      for grid in CompositionGrid.allCases {
        var world = WorldDocument.new(name: "w", aspect: aspect)
        world.composition = grid
        let guide = worldGuide(world)
        let size = CGSize(width: aspect.canvasSize.width, height: aspect.canvasSize.height)
        #expect(guide.canvasSize == size)
        #expect(guide.strokes == compositionStrokes(grid, size: size))
        #expect(guide.strokes.allSatisfy { $0.kind == .composition })
      }
    }
  }

  @Test func 레이어_조작은_다른_문서와_같다() {
    var world = WorldDocument.new(name: "w")
    let first = world.layers[0].id
    let added = world.addLayer()
    #expect(world.layers.map(\.name) == ["레이어 1", "레이어 2"])
    #expect(world.activeLayerID == added.id)
    world.moveLayer(added.id, by: -1)
    #expect(world.layers.map(\.id) == [added.id, first])
    let removed = world.removeLayer(added.id)
    let removedLast = world.removeLayer(first)
    #expect(removed && !removedLast)
  }

  @Test func 저장했다_읽으면_같다() throws {
    var world = WorldDocument.new(name: "숲 속 집", aspect: .tall)
    world.composition = .golden
    world.guideVisible = false
    world.guideOpacity = 0.4
    let read = try JSONDecoder().decode(
      WorldDocument.self, from: JSONEncoder().encode(world))
    #expect(read == world)
  }

  @Test func 기본_세계를_고르면_구도_잡기로_연다() throws {
    let world = WorldDocument.new(name: "절", aspect: .wide, world: .mountainTemple)
    #expect(world.mode == .framing && world.isFraming)
    #expect(world.blockWorld == WorldSketchState.new(.mountainTemple))
    #expect(world.resolvedBlockWorld.resolvedWorld.id == "mountainTemple")
    var moved = world
    moved.blockWorld?.camera.yaw = 123
    moved.blockWorld?.saveShot(named: "탑 정면")
    moved.mode = .drawing
    let read = try JSONDecoder().decode(
      WorldDocument.self, from: JSONEncoder().encode(moved))
    #expect(read == moved)
    #expect(read.blockWorld?.savedShots.map(\.name) == ["탑 정면"])
  }

  @Test func 세계를_고르지_않은_문서와_옛_문서는_빈_땅의_그리기로_읽는다() throws {
    let plain = WorldDocument.new(name: "참고에서")
    #expect(plain.blockWorld == nil && plain.mode == nil && !plain.isFraming)
    #expect(plain.resolvedBlockWorld.world == "empty")
    // 3D 칸이 생기기 전에 저장한 문서.
    let old = """
      {"id":"abc","name":"옛 세계관","aspect":"wide","composition":"golden",
       "layers":[{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","name":"레이어 1","isVisible":true,
       "opacity":1}],"activeLayerID":"6F9619FF-8B86-D011-B42D-00CF4FC964FF",
       "guideVisible":true,"guideOpacity":0.5}
      """
    let read = try JSONDecoder().decode(WorldDocument.self, from: Data(old.utf8))
    #expect(read.blockWorld == nil && read.mode == nil)
    #expect(read.composition == .golden && read.guideOpacity == 0.5)
    #expect(read.resolvedBlockWorld == WorldSketchState.new(.empty))
  }

  @Test func 기본_이름은_다음_번호다() {
    #expect(WorldDocument.defaultName(existing: []) == "미술 1")
    #expect(WorldDocument.defaultName(existing: ["미술 2", "항구", "미술 7"]) == "미술 8")
    // 탭 이름을 바꾸기 전의 「세계관 N」도 센다.
    #expect(WorldDocument.defaultName(existing: ["세계관 4", "미술 2"]) == "미술 5")
  }
}
