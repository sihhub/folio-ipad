import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

@Suite("세계관 스케치")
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

  @Test func 기본_이름은_다음_번호다() {
    #expect(WorldDocument.defaultName(existing: []) == "세계관 1")
    #expect(WorldDocument.defaultName(existing: ["세계관 2", "항구", "세계관 7"]) == "세계관 8")
  }
}
