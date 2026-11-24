import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

@Suite("브러시")
struct BrushTests {
  let pen = Brush(
    name: "테스트", size: 10, minSize: 0.2, opacity: 1, flow: 0.8, pressureFlow: 0.5,
    spacing: 0.1, hardness: 1, smoothing: 0)

  @Test func 필압에_따라_크기와_흐름이_정해진다() {
    #expect(pen.diameter(pressure: 1) == 10)
    #expect(pen.diameter(pressure: 0) == 2)
    #expect(abs(pen.stampAlpha(pressure: 0) - 0.4) < 1e-9)
    #expect(abs(pen.stampAlpha(pressure: 1) - 0.8) < 1e-9)
    #expect(pen.diameter(pressure: 3) == 10)
  }

  @Test func 기본_브러시는_id가_겹치지_않고_JSON으로_오간다() throws {
    #expect(Set(Brush.presets.map(\.id)).count == Brush.presets.count)
    let data = try JSONEncoder().encode(Brush.presets)
    #expect(try JSONDecoder().decode([Brush].self, from: data) == Brush.presets)
    var custom = pen
    custom.tip = .image(fileName: "tip.png")
    let back = try JSONDecoder().decode(Brush.self, from: JSONEncoder().encode(custom))
    #expect(back.tip == .image(fileName: "tip.png"))
  }

  @Test func 둥근_끝은_가운데가_가득하고_모서리가_비어_있다() {
    let size = 32
    for hardness in [0.0, 0.5, 1.0] {
      let a = roundTipAlpha(size: size, hardness: hardness)
      #expect(a.count == size * size)
      #expect(a[0] == 0)
      #expect(a[(size / 2) * size + size / 2] > 240)
    }
    let soft = roundTipAlpha(size: size, hardness: 0)
    let hard = roundTipAlpha(size: size, hardness: 1)
    let ring = (size / 2) * size + size / 2 + 12
    #expect(hard[ring] > soft[ring])
  }
}

@Suite("획 샘플링")
struct StrokeSamplerTests {
  let brush = Brush(
    name: "테스트", size: 10, minSize: 1, opacity: 1, flow: 1, pressureFlow: 0, spacing: 0.1,
    hardness: 1, smoothing: 0)

  @Test func 첫_점에_바로_찍고_간격마다_찍는다() {
    var s = StrokeSampler(brush: brush)
    let first = s.add(StrokeInput(location: CGPoint(x: 100, y: 100), pressure: 1))
    #expect(first.count == 1)
    let rest = s.add(StrokeInput(location: CGPoint(x: 110, y: 100), pressure: 1))
    #expect(rest.count == 10)
    #expect(abs(rest.last!.center.x - 110) < 1e-9)
  }

  @Test func 좌표를_반올림하지_않는다() {
    var s = StrokeSampler(brush: brush)
    let stamps = s.add(StrokeInput(location: CGPoint(x: 10.25, y: 20.125), pressure: 1))
    #expect(stamps[0].center == CGPoint(x: 10.25, y: 20.125))
  }

  @Test func 점을_여러_번_나눠_받아도_간격이_이어진다() {
    var whole = StrokeSampler(brush: brush)
    _ = whole.add(StrokeInput(location: .zero, pressure: 1))
    let a = whole.add(StrokeInput(location: CGPoint(x: 9.5, y: 0), pressure: 1))

    var split = StrokeSampler(brush: brush)
    _ = split.add(StrokeInput(location: .zero, pressure: 1))
    var b: [Stamp] = []
    for x in stride(from: 0.5, through: 9.5, by: 0.5) {
      b += split.add(StrokeInput(location: CGPoint(x: x, y: 0), pressure: 1))
    }
    #expect(a.count == b.count)
    for (p, q) in zip(a, b) { #expect(abs(p.center.x - q.center.x) < 1e-9) }
  }

  @Test func 손떨림_보정은_뒤처지고_finish가_끝점까지_잇는다() {
    var smooth = brush
    smooth.smoothing = 1
    var s = StrokeSampler(brush: smooth)
    _ = s.add(StrokeInput(location: .zero, pressure: 1))
    let moved = s.add(StrokeInput(location: CGPoint(x: 100, y: 0), pressure: 1))
    #expect(moved.last!.center.x < 20)
    let tail = s.finish(at: StrokeInput(location: CGPoint(x: 100, y: 0), pressure: 1))
    #expect(abs(tail.last!.center.x - 100) < 1.01)
  }

  @Test func 영역은_찍은_점을_모두_덮는다() {
    var s = StrokeSampler(brush: brush)
    _ = s.add(StrokeInput(location: CGPoint(x: 50, y: 50), pressure: 1))
    _ = s.add(StrokeInput(location: CGPoint(x: 150, y: 80), pressure: 1))
    #expect(s.bounds.minX <= 45 && s.bounds.maxX >= 155)
    #expect(s.bounds.minY <= 45 && s.bounds.maxY >= 85)
  }
}

@Suite("작업 문서")
struct LayeredDocumentTests {
  @Test func 레이어를_더하면_고른_레이어_위에_들어가고_골라진다() {
    var doc = StudyDocument.blank(name: "캐릭터 1", kind: .character, aspect: .tall)
    let first = doc.layers[0].id
    let second = doc.addLayer()
    #expect(doc.layers.map(\.id) == [first, second.id])
    #expect(second.name == "레이어 2")
    doc.activeLayerID = first
    let third = doc.addLayer()
    #expect(doc.layers.map(\.id) == [first, third.id, second.id])
  }

  @Test func 마지막_한_장은_지우지_않는다() {
    var doc = StudyDocument.blank(name: "캐릭터 1", kind: .character, aspect: .tall)
    let onlyRemoved = doc.removeLayer(doc.layers[0].id)
    #expect(!onlyRemoved)
    let added = doc.addLayer()
    let removed = doc.removeLayer(added.id)
    #expect(removed)
    #expect(doc.activeLayerID == doc.layers[0].id)
  }

  @Test func 순서를_옮긴다() {
    var doc = StudyDocument.blank(name: "캐릭터 1", kind: .character, aspect: .tall)
    let a = doc.layers[0].id
    let b = doc.addLayer().id
    doc.moveLayer(b, by: -1)
    #expect(doc.layers.map(\.id) == [b, a])
    doc.moveLayer(b, by: -5)
    #expect(doc.layers.map(\.id) == [b, a])
  }

  @Test func 캐릭터_id는_폴더_이름으로_안전해야_한다() {
    #expect(SketchName.isValidCharacterID("leader"))
    #expect(SketchName.isValidCharacterID("주인공"))
    for bad in ["", " leader", "a/b", "a:b", ".hidden", String(repeating: "x", count: 65)] {
      #expect(!SketchName.isValidCharacterID(bad))
    }
  }
}
