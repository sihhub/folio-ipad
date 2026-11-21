import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

@Suite("그림 레이어와 세 가지 보기 · 따라 그리기 문서")
struct PictureLayerTests {
  private let layerID = "5C1E3D2A-0000-4000-8000-000000000002"

  // MARK: 옛 문서 읽기

  @Test func 옛_레이어는_원본_없이_보통_레이어로_읽고_쓸_때도_그대로다() throws {
    let json = #"{"id":"\#(layerID)","name":"그림 · 바다","isVisible":true,"opacity":0.8}"#
    let layer = try JSONDecoder().decode(LayerInfo.self, from: Data(json.utf8))
    #expect(layer.original == nil && !layer.isPicture)
    #expect(layer.name == "그림 · 바다" && layer.opacity == 0.8)
    let keys = try JSONSerialization.jsonObject(with: JSONEncoder().encode(layer)) as? [String: Any]
    #expect(Set((keys ?? [:]).keys) == ["id", "name", "isVisible", "opacity"])
  }

  @Test func 그림_레이어는_원본_사각형과_함께_저장된다() throws {
    let layer = LayerInfo(
      name: "그림 · 성", original: PictureOriginal(x: 240, y: 0, width: 1800, height: 2400))
    let read = try JSONDecoder().decode(LayerInfo.self, from: JSONEncoder().encode(layer))
    #expect(read == layer && read.isPicture)
    #expect(read.original?.rect == CGRect(x: 240, y: 0, width: 1800, height: 2400))
  }

  @Test func 옛_장면은_구도가_있고_보기는_고친_그림이다() throws {
    let json = """
      {"id":"s1","name":"옛 장면","mode":"framing",
       "settings":{"aspect":"wide","motion":"walk","shot":"knee","angle":"low","yaw":45,"dutch":0,
                   "composition":"thirds","showsFloor":true},
       "layers":[{"id":"\(layerID)","name":"레이어 1","isVisible":true,"opacity":1}],
       "activeLayerID":"\(layerID)","guideVisible":true,"guideOpacity":1}
      """
    let scene = try JSONDecoder().decode(SceneDocument.self, from: Data(json.utf8))
    #expect(scene.tracing == nil && !scene.isTracing)
    #expect(scene.pictureView == nil)
    #expect(PictureView.resolved(scene.pictureView, layers: scene.layers) == .edited)
    let keys = try JSONSerialization.jsonObject(with: JSONEncoder().encode(scene)) as? [String: Any]
    #expect(keys?["tracing"] == nil && keys?["pictureView"] == nil)
  }

  @Test func 옛_미술_설정은_구도와_원근_격자가_그대로다() throws {
    let json = """
      {"id":"w1","name":"옛 미술","aspect":"wide","composition":"golden",
       "layers":[{"id":"\(layerID)","name":"레이어 1","isVisible":true,"opacity":1}],
       "activeLayerID":"\(layerID)","guideVisible":true,"guideOpacity":0.5,"mode":"framing"}
      """
    let world = try JSONDecoder().decode(WorldDocument.self, from: Data(json.utf8))
    #expect(!world.isTracing && world.isFraming)
    #expect(world.resolvedPerspective == .standard)
    #expect(world.pictureView == nil)
  }

  @Test func 옛_설정화와_물건_문서도_보기_없이_읽는다() throws {
    let sheet = """
      {"id":"leader","heads":7,"guideVisible":true,"guideOpacity":1,
       "layers":[{"id":"\(layerID)","name":"레이어 1","isVisible":true,"opacity":1}],
       "activeLayerID":"\(layerID)"}
      """
    let character = try JSONDecoder().decode(CharacterDocument.self, from: Data(sheet.utf8))
    #expect(character.pictureView == nil && !character.layers[0].isPicture)
    let object = """
      {"id":"d1","name":"수레","kind":"mecha","size":2,
       "layers":[{"id":"\(layerID)","name":"레이어 1","isVisible":true,"opacity":1}],
       "activeLayerID":"\(layerID)","guideVisible":true,"guideOpacity":1}
      """
    let design = try JSONDecoder().decode(DesignDocument.self, from: Data(object.utf8))
    #expect(design.pictureView == nil)
  }

  @Test func 모르는_보기_값이_있어도_문서는_열린다() throws {
    let json = """
      {"id":"leader","heads":7,"guideVisible":true,"guideOpacity":1,"pictureView":"someday",
       "layers":[{"id":"\(layerID)","name":"레이어 1","isVisible":true,"opacity":1}],
       "activeLayerID":"\(layerID)"}
      """
    let character = try JSONDecoder().decode(CharacterDocument.self, from: Data(json.utf8))
    #expect(character.pictureView == nil)
  }

  @Test func 마지막_보기는_문서마다_저장된다() throws {
    var character = CharacterDocument.new(id: "leader")
    character.pictureView = .originalAndPencil
    let readCharacter = try JSONDecoder().decode(
      CharacterDocument.self, from: JSONEncoder().encode(character))
    #expect(readCharacter.pictureView == .originalAndPencil)
    var scene = SceneDocument.new(name: "장면 1")
    scene.pictureView = .pencil
    let readScene = try JSONDecoder().decode(SceneDocument.self, from: JSONEncoder().encode(scene))
    #expect(readScene.pictureView == .pencil)
    var world = WorldDocument.new(name: "항구")
    world.pictureView = .pencil
    let readWorld = try JSONDecoder().decode(WorldDocument.self, from: JSONEncoder().encode(world))
    #expect(readWorld.pictureView == .pencil)
    var design = DesignDocument.new(name: "수레", category: .vehicle)
    design.pictureView = .originalAndPencil
    let readDesign = try JSONDecoder().decode(
      DesignDocument.self, from: JSONEncoder().encode(design))
    #expect(readDesign.pictureView == .originalAndPencil)
  }

  // MARK: 따라 그리기 문서

  @Test func 따라_그리기_장면은_표시를_저장하고_가이드는_구도선뿐이다() throws {
    var scene = SceneDocument.new(name: "바다", aspect: .tall)
    scene.mode = .drawing
    scene.tracing = true
    scene.settings.composition = .golden
    let read = try JSONDecoder().decode(SceneDocument.self, from: JSONEncoder().encode(scene))
    #expect(read.isTracing && read.mode == .drawing)
    let guide = tracingSceneGuide(read.settings)
    let (w, h) = FrameAspect.tall.canvasSize
    let size = CGSize(width: w, height: h)
    #expect(guide.canvasSize == size)
    #expect(guide.strokes == compositionStrokes(.golden, size: size))
    // 구도가 있는 장면 가이드는 지평선·마네킹도 깐다 — 따라 그리기 장면에는 없다.
    let framed = sceneGuide(read.settings, proportions: read.proportions)
    #expect(framed.strokes.contains { $0.kind != .composition })
    #expect(guide.strokes.allSatisfy { $0.kind == .composition })
  }

  @Test func 따라_그리기_미술은_구도_상태와_원근_격자가_없다() throws {
    var world = WorldDocument.new(name: "골목", aspect: .wide)
    world.tracing = true
    #expect(world.isTracing && !world.isFraming)
    #expect(world.resolvedPerspective == nil)
    // 어쩌다 구도 상태가 저장돼 있어도 구도로 열지 않는다.
    world.mode = .framing
    #expect(!world.isFraming)
    let read = try JSONDecoder().decode(WorldDocument.self, from: JSONEncoder().encode(world))
    #expect(read.isTracing && read.blockWorld == nil && read.resolvedPerspective == nil)
    // 구도선은 그대로 깐다.
    #expect(worldGuide(read).strokes.allSatisfy { $0.kind == .composition })
  }

  // MARK: 세 가지 보기

  @Test func 보기_이름은_명세대로다() {
    #expect(PictureView.allCases.map(\.label) == ["고친 그림", "내 펜슬만", "원본+내 펜슬"])
    #expect(PictureView.originalOpacity == 0.3)
  }

  @Test func 그림_레이어가_없으면_늘_고친_그림이고_있으면_마지막_보기다() {
    let plain = [LayerInfo(name: "레이어 1")]
    let picture =
      plain + [
        LayerInfo(name: "그림 · 바다", original: PictureOriginal(x: 0, y: 0, width: 4, height: 4))
      ]
    #expect(PictureView.resolved(.pencil, layers: plain) == .edited)
    #expect(PictureView.resolved(nil, layers: picture) == .edited)
    #expect(PictureView.resolved(.pencil, layers: picture) == .pencil)
    #expect(PictureView.resolved(.originalAndPencil, layers: picture) == .originalAndPencil)
  }

  @Test func 추출은_고친_그림이면_그대로_아니면_내_펜슬만이다() {
    #expect(PictureView.edited.export == .edited)
    #expect(PictureView.pencil.export == .pencil)
    #expect(PictureView.originalAndPencil.export == .pencil)
    // 옅은 원본은 ③의 화면에만 깔리고, 추출 보기(②)에는 없다.
    #expect(PictureView.allCases.filter(\.showsOriginal) == [.originalAndPencil])
    #expect(!PictureView.originalAndPencil.export.showsOriginal)
    #expect(PictureView.allCases.filter(\.pencilOnly) == [.pencil, .originalAndPencil])
  }

  @Test func 전환은_상태_전환이_없으면_가운데_있으면_보기_메뉴다() {
    let plain = [LayerInfo(name: "레이어 1")]
    let picture = [
      LayerInfo(name: "그림", original: PictureOriginal(x: 0, y: 0, width: 2, height: 2))
    ]
    #expect(PictureViewSwitch.placement(hasModeSwitch: false, layers: plain) == nil)
    #expect(PictureViewSwitch.placement(hasModeSwitch: true, layers: plain) == nil)
    #expect(PictureViewSwitch.placement(hasModeSwitch: false, layers: picture) == .center)
    #expect(PictureViewSwitch.placement(hasModeSwitch: true, layers: picture) == .menu)
  }

  // MARK: 펜슬 자리

  private typealias RGBA = SIMD4<Double>

  private func over(_ top: RGBA, _ under: RGBA) -> RGBA { top + under * (1 - top.w) }

  private func near(_ a: RGBA, _ b: RGBA, _ tolerance: Double = 1e-9) -> Bool {
    (0..<4).allSatisfy { abs(a[$0] - b[$0]) <= tolerance }
  }

  @Test func 불투명한_원본_위의_반투명_획은_원본_색이_섞이지_않고_획_색_그대로다() {
    let original = RGBA(0.8, 0.8, 0.8, 1)
    let stroke = RGBA(0, 0, 0.7, 0.7)  // 파랑, 알파 0.7(미리 곱함)
    let layer = over(stroke, original)
    let pencil = PencilMarks.painted(0, by: 0.7)
    #expect(near(PencilMarks.pencilOnly(layer: layer, original: original, pencil: pencil), stroke))
  }

  @Test func 손대지_않은_원본은_내_펜슬만에서_보이지_않는다() {
    let original = RGBA(0.3, 0.2, 0.1, 0.6)
    #expect(near(PencilMarks.pencilOnly(layer: original, original: original, pencil: 0), .zero))
  }

  @Test func 원본을_지운_자리에_그은_획은_그대로_보인다() {
    let original = RGBA(0.9, 0.5, 0.1, 1)
    var layer = original * (1 - 1.0)  // 다 지움
    var pencil = PencilMarks.erased(0, by: 1)
    let stroke = RGBA(0.4, 0, 0, 0.4)
    layer = over(stroke, layer)
    pencil = PencilMarks.painted(pencil, by: 0.4)
    #expect(near(PencilMarks.pencilOnly(layer: layer, original: original, pencil: pencil), stroke))
  }

  /// GPU가 하는 것과 같게 칠하기 · 지우기 · 붙이기를 뒤섞어도, 펜슬 자리 알파만으로 펜슬이 놓은 색이 그대로 되살아난다.
  @Test func 칠하고_지우고_붙이기를_섞어도_펜슬이_놓은_색이_그대로다() {
    var rng = SystemRandomNumberGenerator()
    for _ in 0..<500 {
      // 원본 알파는 비었거나(투명한 곳) 8비트 한 칸(1/255)보다 크다.
      let oa =
        Bool.random(using: &rng) && Bool.random(using: &rng)
        ? 0 : Double.random(in: 0.004...1, using: &rng)
      let original = RGBA(
        Double.random(in: 0...1, using: &rng) * oa, Double.random(in: 0...1, using: &rng) * oa,
        Double.random(in: 0...1, using: &rng) * oa, oa)
      var layer = original
      var pencilColor = RGBA.zero  // 펜슬만 따로 쌓은 참값
      var pencil = 0.0
      for _ in 0..<8 {
        let a = Double.random(in: 0...1, using: &rng)
        if Bool.random(using: &rng) {
          let color = RGBA(
            Double.random(in: 0...1, using: &rng) * a, Double.random(in: 0...1, using: &rng) * a,
            Double.random(in: 0...1, using: &rng) * a, a)
          layer = over(color, layer)
          pencilColor = over(color, pencilColor)
          pencil = PencilMarks.painted(pencil, by: a)
        } else {
          layer *= 1 - a
          pencilColor *= 1 - a
          pencil = PencilMarks.erased(pencil, by: a)
        }
      }
      #expect(abs(pencil - pencilColor.w) < 1e-9)
      let shown = PencilMarks.pencilOnly(layer: layer, original: original, pencil: pencil)
      #expect(near(shown, pencilColor, 1e-6), "\(shown) ≠ \(pencilColor)")
    }
  }

  @Test func 반올림으로_조금_어긋나도_범위를_넘지_않는다() {
    // 펜슬 알파가 레이어 알파를 조금 넘으면 원본 몫은 0 — 레이어 그대로.
    let layer = RGBA(0.2, 0.2, 0.2, 0.5)
    #expect(
      near(PencilMarks.pencilOnly(layer: layer, original: RGBA(1, 1, 1, 1), pencil: 0.52), layer))
    // 거의 투명한 원본으로 나누지 않는다.
    let faint = RGBA(0.001, 0, 0, 0.001)
    #expect(near(PencilMarks.pencilOnly(layer: layer, original: faint, pencil: 0), layer))
    let out = PencilMarks.pencilOnly(
      layer: RGBA(0.1, 0.9, 0.3, 0.9), original: RGBA(0.5, 0.2, 0.9, 1), pencil: 0.3)
    #expect((0..<3).allSatisfy { out[$0] >= 0 && out[$0] <= out.w })
  }

  // MARK: 원본 경계

  /// `width`×`height` 투명 캔버스에 `rect`를 불투명하게 칠한 RGBA.
  private func canvas(_ width: Int, _ height: Int, painted rects: [CGRect]) -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    for r in rects {
      for y in Int(r.minY)..<Int(r.maxY) {
        for x in Int(r.minX)..<Int(r.maxX) { bytes[(y * width + x) * 4 + 3] = 255 }
      }
    }
    return bytes
  }

  @Test func 원본은_비지_않은_픽셀을_덮는_가장_작은_사각형으로_자른다() {
    let rgba = canvas(
      40, 30,
      painted: [
        CGRect(x: 5, y: 7, width: 10, height: 4), CGRect(x: 20, y: 12, width: 3, height: 9),
      ])
    #expect(
      opaqueBounds(rgba: rgba, width: 40, height: 30)
        == PictureOriginal(x: 5, y: 7, width: 18, height: 14))
    // 찾을 곳을 주면 그 안만 본다.
    #expect(
      opaqueBounds(
        rgba: rgba, width: 40, height: 30, within: CGRect(x: 0, y: 0, width: 16, height: 30))
        == PictureOriginal(x: 5, y: 7, width: 10, height: 4))
    // 캔버스 밖까지 넓힌 곳도 캔버스 안만 본다.
    #expect(
      opaqueBounds(
        rgba: rgba, width: 40, height: 30, within: CGRect(x: -9, y: -9, width: 99, height: 99))
        == PictureOriginal(x: 5, y: 7, width: 18, height: 14))
  }

  @Test func 다_비었으면_원본이_없다() {
    let empty = canvas(8, 8, painted: [])
    #expect(opaqueBounds(rgba: empty, width: 8, height: 8) == nil)
    #expect(opaqueBounds(rgba: [], width: 8, height: 8) == nil)
    let one = canvas(8, 8, painted: [CGRect(x: 7, y: 7, width: 1, height: 1)])
    #expect(
      opaqueBounds(rgba: one, width: 8, height: 8)
        == PictureOriginal(x: 7, y: 7, width: 1, height: 1))
  }

  @Test func 원본_사각형_안의_좌표로_옮긴다() {
    let original = PictureOriginal(x: 240, y: 100, width: 1800, height: 2000)
    #expect(
      original.local(CGRect(x: 200, y: 50, width: 100, height: 100))
        == CGRect(x: 0, y: 0, width: 60, height: 50))
    #expect(original.local(CGRect(x: 0, y: 0, width: 240, height: 2400)) == nil)
    #expect(original.fits(canvasWidth: 6000, canvasHeight: 2400))
    #expect(!original.fits(canvasWidth: 2000, canvasHeight: 2400))
    #expect(!PictureOriginal(x: 0, y: 0, width: 0, height: 5).fits(canvasWidth: 9, canvasHeight: 9))
  }

  @Test func 한_채널을_사각형만큼_잘라_낸다() {
    let gray: [UInt8] = (0..<20).map { UInt8($0) }  // 5 × 4
    #expect(
      cropGray(gray, width: 5, rect: CGRect(x: 1, y: 2, width: 3, height: 2)) == [
        11, 12, 13, 16, 17, 18,
      ])
  }
}
