import CoreGraphics
import FolioCore
import Metal
import simd

// ShaderSource.swift의 구조체와 배치가 같아야 한다.
private struct ViewUniforms {
  var scale: SIMD2<Float>
  var offset: SIMD2<Float>
  var canvasSize: SIMD2<Float>
  var pad = SIMD2<Float>(0, 0)
}

private struct StampInstance {
  var center: SIMD2<Float>
  var diameter: Float
  var alpha: Float

  /// 좌우로 뒤집어 찍는 점은 지름을 음수로 보낸다(셰이더 `stampVertex`).
  init(_ s: Stamp) {
    center = SIMD2(Float(s.center.x), Float(s.center.y))
    diameter = Float(s.flipped ? -s.diameter : s.diameter)
    alpha = Float(s.alpha)
  }
}

private struct LayerStyle {
  var strokeColor: SIMD4<Float> = .zero
  var opacity: Float = 1
  var strokeOpacity: Float = 0
  var strokeMode: Int32 = 0
  var predicted: Int32 = 0
  /// 칠할 영역 마스크의 캔버스 px 사각형(x, y, 폭, 높이). 폭 0이면 자르지 않는다.
  var clipRect: SIMD4<Float> = .zero
  /// 떼어 낸 자리 마스크(옮기기). 폭 0이면 없다.
  var holeRect: SIMD4<Float> = .zero
}

/// 캔버스 px 사각형에 놓인 r8 마스크(칠할 영역·떼어 낸 자리). 사각형 밖은 0이다.
private struct PlacedMask {
  let texture: MTLTexture
  let rect: SIMD4<Float>

  init?(_ device: MTLDevice, _ mask: LassoMask) {
    guard mask.width > 0, mask.height > 0, mask.alpha.count == mask.width * mask.height else {
      return nil
    }
    let d = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .r8Unorm, width: mask.width, height: mask.height, mipmapped: false)
    d.usage = [.shaderRead]
    d.storageMode = .shared
    guard let t = device.makeTexture(descriptor: d) else { return nil }
    mask.alpha.withUnsafeBytes {
      t.replace(
        region: MTLRegionMake2D(0, 0, mask.width, mask.height), mipmapLevel: 0,
        withBytes: $0.baseAddress!, bytesPerRow: mask.width)
    }
    texture = t
    rect = SIMD4(Float(mask.x), Float(mask.y), Float(mask.width), Float(mask.height))
  }
}

struct StrokeStyle {
  var color: SIMD4<Float>
  var opacity: Float
  var erase: Bool
}

/// 캔버스 → 화면(드로어블 픽셀) 변환.
struct ViewTransform {
  var zoom: CGFloat
  var offset: CGPoint
}

enum RendererError: Error {
  case noDevice
  case textureCreation
}

/// 붓 엔진. 한 획은 획 버퍼(r8)에 쌓았다가 끝날 때 레이어에 합친다 — 명세의 「흐름」과 「불투명도」 구분이 여기서 나온다.
final class Renderer {
  let device: MTLDevice
  private let queue: MTLCommandQueue
  private let stampPipeline: MTLRenderPipelineState
  private let layerPipeline: MTLRenderPipelineState
  private let solidPipeline: MTLRenderPipelineState
  private let commitPaintPipeline: MTLRenderPipelineState
  private let commitErasePipeline: MTLRenderPipelineState
  private let pastePipeline: MTLRenderPipelineState
  private let linearSampler: MTLSamplerState
  /// 마스크는 사각형 밖을 0으로 읽는다.
  private let maskSampler: MTLSamplerState
  /// 마스크를 쓰지 않을 때 셰이더 자리에 묶어 두는 1×1.
  private let noMask: MTLTexture
  /// 칠할 영역(명세 10단계 「영역 안에만 칠하기」). 있으면 붓·지우개 획이 그 안에서만 묻는다.
  private var region: PlacedMask?
  /// 옮기는 동안 떼어 낸 자리(명세 10단계 「골라서 옮기기」) — 그 레이어를 화면에서만 비워 보인다.
  private var hole: (layerID: UUID, mask: PlacedMask)?

  /// 열린 문서의 캔버스 px. 설정화는 명세 「캔버스」의 고정값, 장면은 고른 화면 비율의 크기다.
  private(set) var width = Format.canvasWidth
  private(set) var height = Format.canvasHeight
  var canvasSize: CGSize { CGSize(width: width, height: height) }
  private var layers: [UUID: MTLTexture] = [:]
  private var guideTexture: MTLTexture?
  /// 비율 손잡이를 끄는 동안 기초선 대신 보이는 작은 그림. 캔버스 전체에 늘려 그린다.
  private var guidePreviewTexture: MTLTexture?
  /// 참고 그림 밑깔림(명세 6단계). 캔버스 비율로 잘라 둔 그림을 캔버스 전체에 늘려, 가이드보다도 아래에 깐다.
  private var underlayTexture: MTLTexture?
  private var strokeTexture: MTLTexture
  /// 예측 터치로 찍은 점만 담는다. 획 버퍼와 나눠 두어야 다음 입력이 올 때 흔적 없이 버릴 수 있다.
  private var predictionTexture: MTLTexture
  private var tipTexture: MTLTexture

  private struct ActiveStroke {
    let layerID: UUID
    let style: StrokeStyle
    /// 시작할 때 칠할 영역이 있었는지 — 영역 안에서만 묻는다.
    let clipped: Bool
    /// 좌우 대칭 축(캔버스 px). 있으면 받은 점마다 반대쪽 점을 같은 획 버퍼에 함께 찍는다 —
    /// 한 획으로 합쳐 되돌리기 한 번에 둘 다 돌아간다.
    var mirrorAxis: Double?
    var pending: [StampInstance] = []
    /// 처음, 그리고 필압 확정값으로 다시 찍을 때 — 점을 찍기 전에 획 버퍼를 비운다.
    var clearFirst = true

    func instances(_ stamps: [Stamp]) -> [StampInstance] {
      guard let axis = mirrorAxis else { return stamps.map(StampInstance.init) }
      return stamps.map(StampInstance.init)
        + stamps.map { StampInstance($0.mirrored(acrossX: axis)) }
    }
  }
  private var activeStroke: ActiveStroke?
  private var prediction: [StampInstance] = []
  private var predictionEncoded = false
  private var lastCommandBuffer: MTLCommandBuffer?

  /// 획 하나가 바꾼 영역들의 전후 픽셀(되돌리기 기록 한 칸). 대칭 획이나 옮기기처럼 떨어진 두 곳을 바꾸면 사각형이 둘이다.
  struct StrokeSnapshot {
    fileprivate struct Region {
      let origin: MTLOrigin
      let size: MTLSize
      let before: MTLBuffer
      let after: MTLBuffer
    }
    let layerID: UUID
    fileprivate let regions: [Region]
    var bytes: Int { regions.reduce(0) { $0 + $1.before.length + $1.after.length } }
  }

  /// 문서에서 빠진 레이어의 텍스처. 되돌리기 기록이 들고 있다가 그대로 다시 넣는다 —
  /// 픽셀을 복사하지 않으니 레이어가 커도 지우기·되돌리기가 바로 끝나고, 밉맵까지 그대로다.
  struct DetachedLayer {
    fileprivate let texture: MTLTexture
    /// 밉맵까지 RGBA 8비트로 센다. `allocatedSize`는 기기·시뮬레이터마다 달라(시뮬레이터는 0) 한도 계산에 쓰지 않는다.
    var bytes: Int {
      (0..<texture.mipmapLevelCount).reduce(0) { sum, level in
        sum + max(1, texture.width >> level) * max(1, texture.height >> level) * 4
      }
    }
  }

  init() throws {
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
      throw RendererError.noDevice
    }
    self.device = device
    self.queue = queue
    let library = try device.makeLibrary(source: shaderSource, options: nil)

    func pipeline(
      _ vertex: String, _ fragment: String, format: MTLPixelFormat,
      blend: (MTLRenderPipelineColorAttachmentDescriptor) -> Void
    ) throws -> MTLRenderPipelineState {
      let d = MTLRenderPipelineDescriptor()
      d.vertexFunction = library.makeFunction(name: vertex)
      d.fragmentFunction = library.makeFunction(name: fragment)
      d.colorAttachments[0].pixelFormat = format
      d.colorAttachments[0].isBlendingEnabled = true
      blend(d.colorAttachments[0])
      return try device.makeRenderPipelineState(descriptor: d)
    }
    let over: (MTLRenderPipelineColorAttachmentDescriptor) -> Void = {
      $0.sourceRGBBlendFactor = .one
      $0.destinationRGBBlendFactor = .oneMinusSourceAlpha
      $0.sourceAlphaBlendFactor = .one
      $0.destinationAlphaBlendFactor = .oneMinusSourceAlpha
    }
    stampPipeline = try pipeline("stampVertex", "stampFragment", format: .r8Unorm) {
      $0.sourceRGBBlendFactor = .one
      $0.destinationRGBBlendFactor = .oneMinusSourceColor
    }
    layerPipeline = try pipeline("quadVertex", "layerFragment", format: .bgra8Unorm, blend: over)
    solidPipeline = try pipeline("quadVertex", "solidFragment", format: .bgra8Unorm, blend: over)
    commitPaintPipeline = try pipeline(
      "quadVertex", "commitFragment", format: .rgba8Unorm, blend: over)
    commitErasePipeline = try pipeline("quadVertex", "commitFragment", format: .rgba8Unorm) {
      $0.sourceRGBBlendFactor = .zero
      $0.destinationRGBBlendFactor = .oneMinusSourceAlpha
      $0.sourceAlphaBlendFactor = .zero
      $0.destinationAlphaBlendFactor = .oneMinusSourceAlpha
    }
    exportPipeline = try pipeline("quadVertex", "layerFragment", format: .rgba8Unorm, blend: over)
    pastePipeline = try pipeline("quadVertex", "pasteFragment", format: .rgba8Unorm, blend: over)

    let s = MTLSamplerDescriptor()
    s.minFilter = .linear
    s.magFilter = .linear
    s.mipFilter = .linear
    linearSampler = device.makeSamplerState(descriptor: s)!
    let m = MTLSamplerDescriptor()
    m.minFilter = .linear
    m.magFilter = .linear
    m.sAddressMode = .clampToZero
    m.tAddressMode = .clampToZero
    maskSampler = device.makeSamplerState(descriptor: m)!
    noMask = try Self.makeTip(device, alpha: [0], size: 1)

    strokeTexture = try Self.makeTexture(
      device, format: .r8Unorm, mipmapped: false, width: Format.canvasWidth,
      height: Format.canvasHeight)
    predictionTexture = try Self.makeTexture(
      device, format: .r8Unorm, mipmapped: false, width: Format.canvasWidth,
      height: Format.canvasHeight)
    tipTexture = try Self.makeTip(device, alpha: roundTipAlpha(size: 128, hardness: 0.8), size: 128)
  }

  private let exportPipeline: MTLRenderPipelineState

  private static func makeTexture(
    _ device: MTLDevice, format: MTLPixelFormat, mipmapped: Bool, width: Int, height: Int
  ) throws -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: format, width: width, height: height, mipmapped: mipmapped)
    d.usage = [.shaderRead, .renderTarget]
    d.storageMode = .shared
    guard let t = device.makeTexture(descriptor: d) else { throw RendererError.textureCreation }
    return t
  }

  private static func makeTip(_ device: MTLDevice, alpha: [UInt8], size: Int) throws -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .r8Unorm, width: size, height: size, mipmapped: false)
    d.usage = [.shaderRead]
    d.storageMode = .shared
    guard let t = device.makeTexture(descriptor: d) else { throw RendererError.textureCreation }
    alpha.withUnsafeBytes {
      t.replace(
        region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, withBytes: $0.baseAddress!,
        bytesPerRow: size)
    }
    return t
  }

  private func makeCanvasTexture(_ format: MTLPixelFormat, mipmapped: Bool) throws -> MTLTexture {
    try Self.makeTexture(device, format: format, mipmapped: mipmapped, width: width, height: height)
  }

  /// 다른 문서를 열 때 — 지금 레이어·기초선 텍스처와 되돌리기 기록을 모두 놓고 새 크기로 바꾼다.
  /// 장면 캔버스는 레이어 한 장이 수십 MB라, 이전 문서의 것을 쥔 채로 새 텍스처를 만들지 않는다.
  func reset(width: Int, height: Int) throws {
    cancelStroke()
    layers.removeAll()
    guideTexture = nil
    guidePreviewTexture = nil
    underlayTexture = nil
    region = nil
    hole = nil
    guard width != self.width || height != self.height else { return }
    let stroke = try Self.makeTexture(
      device, format: .r8Unorm, mipmapped: false, width: width, height: height)
    let prediction = try Self.makeTexture(
      device, format: .r8Unorm, mipmapped: false, width: width, height: height)
    self.width = width
    self.height = height
    strokeTexture = stroke
    predictionTexture = prediction
  }

  // MARK: 레이어

  func setLayer(_ id: UUID, image: CGImage?) throws {
    let texture = try layers[id] ?? makeCanvasTexture(.rgba8Unorm, mipmapped: true)
    layers[id] = texture
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    if let image {
      bytes.withUnsafeMutableBytes { buffer in
        guard
          let ctx = CGContext(
            data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return }
        ctx.draw(image, in: CGRect(origin: .zero, size: canvasSize))
      }
    }
    bytes.withUnsafeBytes {
      texture.replace(
        region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
        withBytes: $0.baseAddress!, bytesPerRow: width * 4)
    }
    generateMipmaps(texture)
  }

  /// 캔버스 크기의 미리 곱한 RGBA(위에서 아래 행 순서)로 레이어를 채운다 — 이미 구운 그림을 다시 그리지 않고 올린다.
  func setLayer(_ id: UUID, rgba bytes: [UInt8]) throws {
    guard bytes.count == width * height * 4 else { throw RendererError.textureCreation }
    let texture = try layers[id] ?? makeCanvasTexture(.rgba8Unorm, mipmapped: true)
    layers[id] = texture
    bytes.withUnsafeBytes {
      texture.replace(
        region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
        withBytes: $0.baseAddress!, bytesPerRow: width * 4)
    }
    generateMipmaps(texture)
  }

  /// 레이어를 캔버스에서 빼서 돌려준다(없으면 nil).
  func detachLayer(_ id: UUID) -> DetachedLayer? {
    guard let texture = layers.removeValue(forKey: id) else { return nil }
    return DetachedLayer(texture: texture)
  }

  /// 크기가 지금 캔버스와 다르면 넣지 않는다 — 다른 문서의 기록이 섞여 들어오지 않게.
  @discardableResult
  func attachLayer(_ id: UUID, _ layer: DetachedLayer) -> Bool {
    guard layer.texture.width == width, layer.texture.height == height else { return false }
    layers[id] = layer.texture
    return true
  }

  /// 미리 곱한 RGBA, 위에서 아래 행 순서.
  func layerBytes(_ id: UUID) -> [UInt8]? {
    guard let texture = layers[id] else { return nil }
    lastCommandBuffer?.waitUntilCompleted()
    return readBytes(texture)
  }

  /// 레이어의 한 사각형만 읽는다(캔버스 밖이면 nil) — 옮길 곳만 읽으면 되는데 캔버스 전체를 읽으면 수십 MB를 옮긴다.
  func layerBytes(_ id: UUID, x: Int, y: Int, width w: Int, height h: Int) -> [UInt8]? {
    guard let texture = layers[id], w > 0, h > 0, x >= 0, y >= 0, x + w <= width, y + h <= height
    else { return nil }
    lastCommandBuffer?.waitUntilCompleted()
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    bytes.withUnsafeMutableBytes {
      texture.getBytes(
        $0.baseAddress!, bytesPerRow: w * 4, from: MTLRegionMake2D(x, y, w, h), mipmapLevel: 0)
    }
    return bytes
  }

  private func readBytes(_ texture: MTLTexture) -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    bytes.withUnsafeMutableBytes {
      texture.getBytes(
        $0.baseAddress!, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height),
        mipmapLevel: 0)
    }
    return bytes
  }

  /// 크기가 지금 캔버스와 다르면 버린다 — 다른 문서를 열기 전에 그리기 시작한 가이드가 늦게 올 수 있어서.
  func setGuide(rgba: [UInt8], width: Int, height: Int) throws {
    guard width == self.width, height == self.height, rgba.count == width * height * 4 else {
      return
    }
    let texture = try guideTexture ?? makeCanvasTexture(.rgba8Unorm, mipmapped: true)
    guideTexture = texture
    rgba.withUnsafeBytes {
      texture.replace(
        region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
        withBytes: $0.baseAddress!, bytesPerRow: width * 4)
    }
    generateMipmaps(texture)
  }

  /// 6000 × 2400 기초선을 끌 때마다 다시 그리면 무거워서, 끄는 동안은 작게 그린 그림을 이 자리에 대신 깐다.
  /// 크기가 캔버스와 달라도 캔버스 전체에 늘려 그리므로 그림 레이어 아래라는 자리는 그대로다.
  func setGuidePreview(rgba: [UInt8], width: Int, height: Int) throws {
    guard width > 0, height > 0, rgba.count == width * height * 4 else { return }
    if guidePreviewTexture?.width != width || guidePreviewTexture?.height != height {
      guidePreviewTexture = try Self.makeTexture(
        device, format: .rgba8Unorm, mipmapped: false, width: width, height: height)
    }
    guard let texture = guidePreviewTexture else { return }
    rgba.withUnsafeBytes {
      texture.replace(
        region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
        withBytes: $0.baseAddress!, bytesPerRow: width * 4)
    }
  }

  func clearGuidePreview() {
    guidePreviewTexture = nil
  }

  /// 밑깔림 그림을 올린다(nil이면 걷는다). 그림 크기 그대로 텍스처를 만들어 캔버스 전체에 늘려 그린다.
  func setUnderlay(_ image: CGImage?) throws {
    guard let image else {
      underlayTexture = nil
      return
    }
    let (w, h) = (image.width, image.height)
    let texture = try Self.makeTexture(
      device, format: .rgba8Unorm, mipmapped: true, width: w, height: h)
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    bytes.withUnsafeMutableBytes { buffer in
      guard
        let ctx = CGContext(
          data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return }
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    bytes.withUnsafeBytes {
      texture.replace(
        region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!,
        bytesPerRow: w * 4)
    }
    generateMipmaps(texture)
    underlayTexture = texture
  }

  var hasUnderlay: Bool { underlayTexture != nil }

  var showsGuidePreview: Bool { guidePreviewTexture != nil }

  func setTip(alpha: [UInt8], size: Int) throws {
    tipTexture = try Self.makeTip(device, alpha: alpha, size: size)
  }

  private func generateMipmaps(_ texture: MTLTexture) {
    guard let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else { return }
    blit.generateMipmaps(for: texture)
    blit.endEncoding()
    cb.commit()
    lastCommandBuffer = cb
  }

  // MARK: 칠할 영역 · 떼어 낸 자리 (명세 10단계)

  /// 칠할 영역을 깔거나(nil이면) 걷는다. 그다음 시작하는 획부터 적용된다 — 마스크는 GPU에서 곱하므로
  /// 펜슬 입력 쪽 일은 늘지 않는다.
  func setRegion(_ mask: LassoMask?) {
    region = mask.flatMap { PlacedMask(device, $0) }
  }

  var hasRegion: Bool { region != nil }

  /// 옮기는 동안 그 레이어의 떼어 낸 자리를 화면에서만 비운다(nil이면 되돌린다). 추출·썸네일·저장은 그대로의 레이어다.
  func setHole(_ mask: LassoMask?, layerID: UUID?) {
    if let mask, let layerID, let placed = PlacedMask(device, mask) {
      hole = (layerID, placed)
    } else {
      hole = nil
    }
  }

  // MARK: 획

  func beginStroke(layerID: UUID, style: StrokeStyle) {
    prediction = []
    guard layers[layerID] != nil else {
      activeStroke = nil
      return
    }
    activeStroke = ActiveStroke(layerID: layerID, style: style, clipped: region != nil)
  }

  /// 좌우 대칭 축(nil이면 대칭하지 않는다). 첫 점을 받기 전에 정한다 — 축은 획을 시작한 자리로 고르기 때문이다.
  func setStrokeMirror(_ axis: Double?) {
    guard activeStroke != nil else { return }
    activeStroke!.mirrorAxis = axis
  }

  func addStamps(_ stamps: [Stamp]) {
    guard let stroke = activeStroke, !stamps.isEmpty else { return }
    activeStroke!.pending += stroke.instances(stamps)
  }

  /// 획 버퍼를 비우고 이 점들로 다시 찍는다. 실제로 찍는 것은 다음에 그릴 때 한 번이라,
  /// 한 프레임 안에 여러 번 불려도 GPU 일은 늘지 않는다.
  func restartStroke(stamps: [Stamp]) {
    guard let stroke = activeStroke else { return }
    activeStroke!.pending = stroke.instances(stamps)
    activeStroke!.clearFirst = true
  }

  /// 예측 터치로 미리 그릴 점. 화면에만 보이고, 다음에 부를 때(빈 배열 포함) 앞의 것을 버린다.
  func setPrediction(_ stamps: [Stamp]) {
    guard activeStroke != nil || !prediction.isEmpty else { return }
    prediction = activeStroke?.instances(stamps) ?? []
    predictionEncoded = false
  }

  /// 획을 레이어에 합친다. 합친 레이어 id와 되돌리기용 전후 픽셀을 돌려준다. `bounds`는 받은 점들의 둘레이고,
  /// 대칭 획이면 반대쪽 둘레도 함께 적는다.
  func endStroke(bounds: CGRect) -> (layerID: UUID, snapshot: StrokeSnapshot?)? {
    prediction = []
    guard let stroke = activeStroke, let layer = layers[stroke.layerID],
      let cb = queue.makeCommandBuffer()
    else {
      activeStroke = nil
      return nil
    }
    encodePendingStamps(cb)
    activeStroke = nil
    let canvas = CGRect(origin: .zero, size: canvasSize)
    let rects = mirroredRegions(bounds, axis: stroke.mirrorAxis)
      .map { $0.intersection(canvas).integral }
      .filter { !$0.isNull && !$0.isEmpty }
    guard !rects.isEmpty else {
      cb.commit()
      lastCommandBuffer = cb
      return (stroke.layerID, nil)
    }
    let snapshot = commit(
      stroke.style, into: layer, layerID: stroke.layerID, rects: rects.map(Self.region),
      clip: stroke.clipped ? region : nil, cb: cb)
    return (stroke.layerID, snapshot)
  }

  private static func region(_ rect: CGRect) -> MTLRegion {
    MTLRegionMake2D(Int(rect.minX), Int(rect.minY), Int(rect.width), Int(rect.height))
  }

  private static func scissor(_ r: CGRect) -> MTLScissorRect {
    MTLScissorRect(x: Int(r.minX), y: Int(r.minY), width: Int(r.width), height: Int(r.height))
  }

  /// 올가미 지우기(명세 9단계): 지울 양(`mask`)을 획 버퍼에 그대로 올리고 지우개 획처럼 레이어에 합친다 —
  /// 되돌리기 기록도 획과 같은 전후 픽셀이다. 그 레이어가 없거나 지울 자리가 캔버스 밖이면 nil.
  func erase(layerID: UUID, mask: LassoMask) -> StrokeSnapshot? {
    cancelStroke()
    guard let layer = layers[layerID], mask.width > 0, mask.height > 0, mask.x >= 0, mask.y >= 0,
      mask.x + mask.width <= width, mask.y + mask.height <= height,
      mask.alpha.count == mask.width * mask.height
    else { return nil }
    // 획 버퍼는 CPU에서 바로 고쳐 쓰므로, 앞 획을 합치는 GPU 일이 아직 그 버퍼를 읽고 있으면 기다린다.
    lastCommandBuffer?.waitUntilCompleted()
    mask.alpha.withUnsafeBytes {
      strokeTexture.replace(
        region: MTLRegionMake2D(mask.x, mask.y, mask.width, mask.height), mipmapLevel: 0,
        withBytes: $0.baseAddress!, bytesPerRow: mask.width)
    }
    guard let cb = queue.makeCommandBuffer() else { return nil }
    return commit(
      StrokeStyle(color: .zero, opacity: 1, erase: true), into: layer, layerID: layerID,
      rects: [MTLRegionMake2D(mask.x, mask.y, mask.width, mask.height)], clip: nil, cb: cb)
  }

  /// 획 버퍼의 그 자리들을 레이어에 합치고 전후 픽셀을 떠 둔다. `cb`는 여기서 넘긴다.
  /// `clip`이 있으면 그 마스크만큼만 묻는다(칠할 영역).
  private func commit(
    _ strokeStyle: StrokeStyle, into layer: MTLTexture, layerID: UUID, rects: [MTLRegion],
    clip: PlacedMask?, cb: MTLCommandBuffer
  ) -> StrokeSnapshot? {
    let before = rects.map { copyRegion(layer, origin: $0.origin, size: $0.size, cb: cb) }
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = layer
    pass.colorAttachments[0].loadAction = .load
    pass.colorAttachments[0].storeAction = .store
    if let enc = cb.makeRenderCommandEncoder(descriptor: pass) {
      enc.setRenderPipelineState(strokeStyle.erase ? commitErasePipeline : commitPaintPipeline)
      var view = canvasTargetView()
      var quad = SIMD4<Float>(0, 0, Float(canvasSize.width), Float(canvasSize.height))
      var style = LayerStyle(
        strokeColor: strokeStyle.color, strokeOpacity: strokeStyle.opacity,
        strokeMode: strokeStyle.erase ? 2 : 1, clipRect: clip?.rect ?? .zero)
      enc.setVertexBytes(&view, length: MemoryLayout<ViewUniforms>.stride, index: 0)
      enc.setVertexBytes(&quad, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
      enc.setFragmentTexture(strokeTexture, index: 0)
      enc.setFragmentTexture(clip?.texture ?? noMask, index: 1)
      enc.setFragmentBytes(&style, length: MemoryLayout<LayerStyle>.stride, index: 0)
      for r in rects {
        enc.setScissorRect(
          MTLScissorRect(x: r.origin.x, y: r.origin.y, width: r.size.width, height: r.size.height))
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
      }
      enc.endEncoding()
    }
    return finishCommit(layer, layerID: layerID, rects: rects, before: before, cb: cb)
  }

  /// 바꾼 뒤의 픽셀을 떠 두고 밉맵을 다시 만들어 넘긴다.
  private func finishCommit(
    _ layer: MTLTexture, layerID: UUID, rects: [MTLRegion], before: [MTLBuffer?],
    cb: MTLCommandBuffer
  ) -> StrokeSnapshot? {
    let after = rects.map { copyRegion(layer, origin: $0.origin, size: $0.size, cb: cb) }
    if let blit = cb.makeBlitCommandEncoder() {
      blit.generateMipmaps(for: layer)
      blit.endEncoding()
    }
    cb.commit()
    lastCommandBuffer = cb
    var regions: [StrokeSnapshot.Region] = []
    for (i, r) in rects.enumerated() {
      guard let b = before[i], let a = after[i] else { return nil }
      regions.append(.init(origin: r.origin, size: r.size, before: b, after: a))
    }
    return StrokeSnapshot(layerID: layerID, regions: regions)
  }

  /// 떼어 낸 그림을 새 자리에 붙인다(명세 10단계 「골라서 옮기기·복제」): `erase`가 있으면 그 마스크만큼 먼저 지우고(옮기기),
  /// `paste`(구운 그림, 그 사각형 크기의 미리 곱한 RGBA)를 얹는다. 기록 한 칸 — 되돌리면 떼기 전으로 돌아간다.
  /// 그 레이어가 없거나 바꿀 곳이 캔버스 밖이면 nil.
  func liftAndPaste(
    layerID: UUID, erase: LassoMask?, paste: (rgba: [UInt8], rect: CGRect)?
  ) -> StrokeSnapshot? {
    cancelStroke()
    guard let layer = layers[layerID] else { return nil }
    let canvas = CGRect(origin: .zero, size: canvasSize)
    let eraseRect = erase.map {
      CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height).intersection(canvas)
    }.flatMap { $0.isNull || $0.isEmpty ? nil : $0 }
    // 붙일 그림은 캔버스 안에 든 사각형으로 구워 온다 — 크기가 맞지 않으면 붙이지 않는다.
    let paste = paste.flatMap { p -> (rgba: [UInt8], rect: CGRect)? in
      let r = p.rect
      guard !r.isNull, !r.isEmpty, canvas.contains(r), r == r.integral,
        p.rgba.count == Int(r.width) * Int(r.height) * 4
      else { return nil }
      return p
    }
    var rects = [eraseRect, paste?.rect].compactMap { $0 }
    if rects.count == 2, rects[0].intersects(rects[1]) { rects = [rects[0].union(rects[1])] }
    guard !rects.isEmpty else { return nil }
    let regions = rects.map(Self.region)
    // 획 버퍼는 CPU에서 바로 고쳐 쓰므로, 앞 획을 합치는 GPU 일이 아직 그 버퍼를 읽고 있으면 기다린다.
    lastCommandBuffer?.waitUntilCompleted()
    if let erase, eraseRect != nil {
      erase.alpha.withUnsafeBytes {
        strokeTexture.replace(
          region: MTLRegionMake2D(erase.x, erase.y, erase.width, erase.height), mipmapLevel: 0,
          withBytes: $0.baseAddress!, bytesPerRow: erase.width)
      }
    }
    var picture: MTLTexture?
    if let paste {
      let (w, h) = (Int(paste.rect.width), Int(paste.rect.height))
      picture = try? Self.makeTexture(
        device, format: .rgba8Unorm, mipmapped: false, width: w, height: h)
      paste.rgba.withUnsafeBytes {
        picture?.replace(
          region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!,
          bytesPerRow: w * 4)
      }
    }
    guard let cb = queue.makeCommandBuffer() else { return nil }
    let before = regions.map { copyRegion(layer, origin: $0.origin, size: $0.size, cb: cb) }
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = layer
    pass.colorAttachments[0].loadAction = .load
    pass.colorAttachments[0].storeAction = .store
    if let enc = cb.makeRenderCommandEncoder(descriptor: pass) {
      var view = canvasTargetView()
      enc.setVertexBytes(&view, length: MemoryLayout<ViewUniforms>.stride, index: 0)
      if let r = eraseRect {
        var quad = SIMD4<Float>(0, 0, Float(canvasSize.width), Float(canvasSize.height))
        var style = LayerStyle(strokeOpacity: 1, strokeMode: 2)
        enc.setRenderPipelineState(commitErasePipeline)
        enc.setVertexBytes(&quad, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
        enc.setFragmentTexture(strokeTexture, index: 0)
        enc.setFragmentTexture(noMask, index: 1)
        enc.setFragmentBytes(&style, length: MemoryLayout<LayerStyle>.stride, index: 0)
        enc.setScissorRect(Self.scissor(r))
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
      }
      if let picture, let r = paste?.rect {
        var quad = SIMD4<Float>(Float(r.minX), Float(r.minY), Float(r.maxX), Float(r.maxY))
        var origin = SIMD2<Float>(Float(r.minX), Float(r.minY))
        enc.setRenderPipelineState(pastePipeline)
        enc.setVertexBytes(&quad, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
        enc.setFragmentTexture(picture, index: 0)
        enc.setFragmentBytes(&origin, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
        enc.setScissorRect(Self.scissor(r))
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
      }
      enc.endEncoding()
    }
    return finishCommit(layer, layerID: layerID, rects: regions, before: before, cb: cb)
  }

  func cancelStroke() {
    activeStroke = nil
    prediction = []
  }

  private func copyRegion(
    _ texture: MTLTexture, origin: MTLOrigin, size: MTLSize, cb: MTLCommandBuffer
  )
    -> MTLBuffer?
  {
    let bytesPerRow = size.width * 4
    guard
      let buffer = device.makeBuffer(
        length: bytesPerRow * size.height, options: .storageModeShared),
      let blit = cb.makeBlitCommandEncoder()
    else { return nil }
    blit.copy(
      from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: origin, sourceSize: size,
      to: buffer, destinationOffset: 0, destinationBytesPerRow: bytesPerRow,
      destinationBytesPerImage: bytesPerRow * size.height)
    blit.endEncoding()
    return buffer
  }

  /// 획 전(`before`) 또는 후의 픽셀로 되돌린다. 그 레이어가 없으면 false.
  func restore(_ snap: StrokeSnapshot, before: Bool) -> Bool {
    guard let layer = layers[snap.layerID], let cb = queue.makeCommandBuffer(),
      let blit = cb.makeBlitCommandEncoder()
    else { return false }
    for r in snap.regions {
      let bytesPerRow = r.size.width * 4
      blit.copy(
        from: before ? r.before : r.after, sourceOffset: 0, sourceBytesPerRow: bytesPerRow,
        sourceBytesPerImage: bytesPerRow * r.size.height, sourceSize: r.size, to: layer,
        destinationSlice: 0, destinationLevel: 0, destinationOrigin: r.origin)
    }
    blit.generateMipmaps(for: layer)
    blit.endEncoding()
    cb.commit()
    lastCommandBuffer = cb
    return true
  }

  private func encodePendingStamps(_ cb: MTLCommandBuffer) {
    guard var stroke = activeStroke, stroke.clearFirst || !stroke.pending.isEmpty else { return }
    encodeStamps(stroke.pending, into: strokeTexture, clear: stroke.clearFirst, cb: cb)
    stroke.pending.removeAll(keepingCapacity: true)
    stroke.clearFirst = false
    activeStroke = stroke
  }

  /// 예측분은 바뀔 때마다 빈 버퍼에 처음부터 찍는다.
  private func encodePrediction(_ cb: MTLCommandBuffer) {
    guard !prediction.isEmpty, !predictionEncoded else { return }
    encodeStamps(prediction, into: predictionTexture, clear: true, cb: cb)
    predictionEncoded = true
  }

  private func encodeStamps(
    _ stamps: [StampInstance], into texture: MTLTexture, clear: Bool, cb: MTLCommandBuffer
  ) {
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = texture
    pass.colorAttachments[0].loadAction = clear ? .clear : .load
    pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    pass.colorAttachments[0].storeAction = .store
    guard let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { return }
    if !stamps.isEmpty {
      enc.setRenderPipelineState(stampPipeline)
      var view = canvasTargetView()
      enc.setVertexBytes(&view, length: MemoryLayout<ViewUniforms>.stride, index: 0)
      enc.setFragmentTexture(tipTexture, index: 0)
      enc.setFragmentSamplerState(linearSampler, index: 0)
      // setVertexBytes는 4KB까지라, 많이 쌓인 점은 버퍼로 넘긴다.
      let buffer = device.makeBuffer(
        bytes: stamps, length: MemoryLayout<StampInstance>.stride * stamps.count,
        options: .storageModeShared)
      enc.setVertexBuffer(buffer, offset: 0, index: 1)
      enc.drawPrimitives(
        type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: stamps.count)
    }
    enc.endEncoding()
  }

  private func canvasTargetView() -> ViewUniforms {
    ViewUniforms(
      scale: SIMD2(2 / Float(canvasSize.width), -2 / Float(canvasSize.height)),
      offset: SIMD2(-1, 1), canvasSize: SIMD2(Float(canvasSize.width), Float(canvasSize.height)))
  }

  // MARK: 화면

  /// 화면에 그릴 것: 그림 레이어와 그 아래 기초선(설정화) 또는 구도 가이드(장면), 맨 아래 참고 그림 밑깔림.
  struct Content {
    var layers: [LayerInfo]
    var guideVisible: Bool
    var guideOpacity: Double
    var underlayVisible = false
    var underlayOpacity = 1.0
  }

  /// `beforeCommit`는 이 프레임을 GPU에 넘기기 직전에 한 번 불린다(드로어블 present용).
  /// 넘기지 못했으면 false — 부른 쪽이 이 프레임 몫으로 잡아 둔 것을 풀 수 있게.
  @discardableResult
  func draw(
    to drawable: MTLTexture, passDescriptor: MTLRenderPassDescriptor, transform: ViewTransform,
    content: Content, beforeCommit: (MTLCommandBuffer) -> Void
  ) -> Bool {
    guard let cb = queue.makeCommandBuffer() else { return false }
    encodePendingStamps(cb)
    encodePrediction(cb)
    passDescriptor.colorAttachments[0].loadAction = .clear
    // 화면 바탕(`Theme.background`)과 같은 색 — 문서 밖이 바탕과 이어져 보이게.
    let ground = Theme.backgroundRGB
    passDescriptor.colorAttachments[0].clearColor = MTLClearColor(
      red: ground.r, green: ground.g, blue: ground.b, alpha: 1)
    guard let enc = cb.makeRenderCommandEncoder(descriptor: passDescriptor) else {
      // 위에서 찍은 획 점은 화면에 못 그려도 획 버퍼에는 남아야 한다.
      cb.commit()
      lastCommandBuffer = cb
      return false
    }
    let w = Float(drawable.width)
    let h = Float(drawable.height)
    let z = Float(transform.zoom)
    var view = ViewUniforms(
      scale: SIMD2(2 * z / w, -2 * z / h),
      offset: SIMD2(2 * Float(transform.offset.x) / w - 1, 1 - 2 * Float(transform.offset.y) / h),
      canvasSize: SIMD2(Float(canvasSize.width), Float(canvasSize.height)))
    var quad = SIMD4<Float>(0, 0, Float(canvasSize.width), Float(canvasSize.height))
    enc.setVertexBytes(&view, length: MemoryLayout<ViewUniforms>.stride, index: 0)
    enc.setVertexBytes(&quad, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)

    enc.setRenderPipelineState(solidPipeline)
    var paper = SIMD4<Float>(1, 1, 1, 1)
    enc.setFragmentBytes(&paper, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
    enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)

    enc.setRenderPipelineState(layerPipeline)
    enc.setFragmentSamplerState(linearSampler, index: 0)
    // 밑깔림은 화면에만 그린다 — 추출·썸네일은 그림 레이어만 합치므로(`drawLayers`) 들어가지 않는다.
    if content.underlayVisible, let underlay = underlayTexture {
      drawLayer(enc, underlay, style: LayerStyle(opacity: Float(content.underlayOpacity)))
    }
    if content.guideVisible, let guide = guidePreviewTexture ?? guideTexture {
      drawLayer(enc, guide, style: LayerStyle(opacity: Float(content.guideOpacity)))
    }
    drawLayers(enc, content.layers, liveStroke: true)
    enc.endEncoding()
    beforeCommit(cb)
    cb.commit()
    lastCommandBuffer = cb
    return true
  }

  /// 획 버퍼(1)·예측 버퍼(2)·마스크(3·4)는 셰이더가 늘 받으므로 쓰지 않는 레이어에도 묶어 둔다.
  /// `liveStroke`이면 화면처럼 그리는 중인 획과 옮기는 동안 떼어 낸 자리까지 보인다.
  private func drawLayers(_ enc: MTLRenderCommandEncoder, _ infos: [LayerInfo], liveStroke: Bool) {
    enc.setFragmentTexture(strokeTexture, index: 1)
    enc.setFragmentTexture(predictionTexture, index: 2)
    let clip = activeStroke?.clipped == true ? region : nil
    enc.setFragmentTexture(clip?.texture ?? noMask, index: 3)
    let hole = liveStroke ? hole : nil
    enc.setFragmentTexture(hole?.mask.texture ?? noMask, index: 4)
    enc.setFragmentSamplerState(maskSampler, index: 1)
    for info in infos where info.isVisible {
      guard let texture = layers[info.id] else { continue }
      var style = LayerStyle(opacity: Float(info.opacity))
      if liveStroke, let stroke = activeStroke, stroke.layerID == info.id {
        style.strokeColor = stroke.style.color
        style.strokeOpacity = stroke.style.opacity
        style.strokeMode = stroke.style.erase ? 2 : 1
        style.predicted = prediction.isEmpty ? 0 : 1
        style.clipRect = clip?.rect ?? .zero
      }
      if let hole, hole.layerID == info.id { style.holeRect = hole.mask.rect }
      drawLayer(enc, texture, style: style)
    }
  }

  private func drawLayer(_ enc: MTLRenderCommandEncoder, _ texture: MTLTexture, style: LayerStyle) {
    var style = style
    enc.setFragmentTexture(texture, index: 0)
    enc.setFragmentBytes(&style, length: MemoryLayout<LayerStyle>.stride, index: 0)
    enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
  }

  // MARK: 추출

  /// 보이는 그림 레이어만 합친 캔버스(기초선 제외). 미리 곱한 RGBA, 위에서 아래 행 순서.
  /// `liveStroke`이면 그리는 중인 획과 예측분까지 화면처럼 얹는다(시연에서 확인용).
  func flattenedBytes(layers infos: [LayerInfo], liveStroke: Bool = false) -> [UInt8]? {
    guard let target = try? makeCanvasTexture(.rgba8Unorm, mipmapped: false),
      let cb = queue.makeCommandBuffer()
    else { return nil }
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = target
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    pass.colorAttachments[0].storeAction = .store
    if liveStroke {
      encodePendingStamps(cb)
      encodePrediction(cb)
    }
    guard let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { return nil }
    enc.setRenderPipelineState(exportPipeline)
    var view = canvasTargetView()
    var quad = SIMD4<Float>(0, 0, Float(canvasSize.width), Float(canvasSize.height))
    enc.setVertexBytes(&view, length: MemoryLayout<ViewUniforms>.stride, index: 0)
    enc.setVertexBytes(&quad, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
    // 추출은 원본 해상도 그대로여야 하므로 밉맵 없이 가장 가까운 픽셀을 읽는다.
    let nearest = MTLSamplerDescriptor()
    enc.setFragmentSamplerState(device.makeSamplerState(descriptor: nearest), index: 0)
    drawLayers(enc, infos, liveStroke: liveStroke)
    enc.endEncoding()
    cb.commit()
    cb.waitUntilCompleted()
    return readBytes(target)
  }

  /// 보이는 그림 레이어를 `scale`만큼 줄여 합친다(썸네일용, 미리 곱한 RGBA). 레이어의 밉맵을 읽으므로
  /// 캔버스 전체를 읽어 내 줄이는 것보다 훨씬 가볍다 — 저장할 때마다 부른다.
  func thumbnailDrawing(layers infos: [LayerInfo], scale: Double) -> Thumbnailer.Drawing? {
    let w = max(1, Int((Double(width) * scale).rounded()))
    let h = max(1, Int((Double(height) * scale).rounded()))
    guard
      let target = try? Self.makeTexture(
        device, format: .rgba8Unorm, mipmapped: false, width: w, height: h),
      let cb = queue.makeCommandBuffer()
    else { return nil }
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = target
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    pass.colorAttachments[0].storeAction = .store
    guard let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { return nil }
    enc.setRenderPipelineState(exportPipeline)
    var view = canvasTargetView()
    var quad = SIMD4<Float>(0, 0, Float(canvasSize.width), Float(canvasSize.height))
    enc.setVertexBytes(&view, length: MemoryLayout<ViewUniforms>.stride, index: 0)
    enc.setVertexBytes(&quad, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
    enc.setFragmentSamplerState(linearSampler, index: 0)
    drawLayers(enc, infos, liveStroke: false)
    enc.endEncoding()
    cb.commit()
    cb.waitUntilCompleted()
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    bytes.withUnsafeMutableBytes {
      target.getBytes(
        $0.baseAddress!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
    }
    return Thumbnailer.Drawing(rgba: bytes, width: w, height: h)
  }
}
