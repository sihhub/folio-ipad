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

  init(_ s: Stamp) {
    center = SIMD2(Float(s.center.x), Float(s.center.y))
    diameter = Float(s.diameter)
    alpha = Float(s.alpha)
  }
}

private struct LayerStyle {
  var strokeColor: SIMD4<Float> = .zero
  var opacity: Float = 1
  var strokeOpacity: Float = 0
  var strokeMode: Int32 = 0
  var predicted: Int32 = 0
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
  private let linearSampler: MTLSamplerState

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
    var pending: [StampInstance] = []
    /// 처음, 그리고 필압 확정값으로 다시 찍을 때 — 점을 찍기 전에 획 버퍼를 비운다.
    var clearFirst = true
  }
  private var activeStroke: ActiveStroke?
  private var prediction: [StampInstance] = []
  private var predictionEncoded = false
  private var lastCommandBuffer: MTLCommandBuffer?

  /// 획 하나가 바꾼 영역의 전후 픽셀(되돌리기 기록 한 칸).
  struct StrokeSnapshot {
    let layerID: UUID
    fileprivate let origin: MTLOrigin
    fileprivate let size: MTLSize
    fileprivate let before: MTLBuffer
    fileprivate let after: MTLBuffer
    var bytes: Int { before.length + after.length }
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

    let s = MTLSamplerDescriptor()
    s.minFilter = .linear
    s.magFilter = .linear
    s.mipFilter = .linear
    linearSampler = device.makeSamplerState(descriptor: s)!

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

  // MARK: 획

  func beginStroke(layerID: UUID, style: StrokeStyle) {
    prediction = []
    guard layers[layerID] != nil else {
      activeStroke = nil
      return
    }
    activeStroke = ActiveStroke(layerID: layerID, style: style)
  }

  func addStamps(_ stamps: [Stamp]) {
    guard activeStroke != nil, !stamps.isEmpty else { return }
    activeStroke!.pending += stamps.map(StampInstance.init)
  }

  /// 획 버퍼를 비우고 이 점들로 다시 찍는다. 실제로 찍는 것은 다음에 그릴 때 한 번이라,
  /// 한 프레임 안에 여러 번 불려도 GPU 일은 늘지 않는다.
  func restartStroke(stamps: [Stamp]) {
    guard activeStroke != nil else { return }
    activeStroke!.pending = stamps.map(StampInstance.init)
    activeStroke!.clearFirst = true
  }

  /// 예측 터치로 미리 그릴 점. 화면에만 보이고, 다음에 부를 때(빈 배열 포함) 앞의 것을 버린다.
  func setPrediction(_ stamps: [Stamp]) {
    guard activeStroke != nil || !prediction.isEmpty else { return }
    prediction = activeStroke == nil ? [] : stamps.map(StampInstance.init)
    predictionEncoded = false
  }

  /// 획을 레이어에 합친다. 합친 레이어 id와 되돌리기용 전후 픽셀을 돌려준다.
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
    let rect = bounds.intersection(CGRect(origin: .zero, size: canvasSize)).integral
    guard !rect.isEmpty else {
      cb.commit()
      lastCommandBuffer = cb
      return (stroke.layerID, nil)
    }
    let snapshot = commit(
      stroke.style, into: layer, layerID: stroke.layerID,
      origin: MTLOrigin(x: Int(rect.minX), y: Int(rect.minY), z: 0),
      size: MTLSize(width: Int(rect.width), height: Int(rect.height), depth: 1), cb: cb)
    return (stroke.layerID, snapshot)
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
      origin: MTLOrigin(x: mask.x, y: mask.y, z: 0),
      size: MTLSize(width: mask.width, height: mask.height, depth: 1), cb: cb)
  }

  /// 획 버퍼의 그 자리를 레이어에 합치고 전후 픽셀을 떠 둔다. `cb`는 여기서 넘긴다.
  private func commit(
    _ strokeStyle: StrokeStyle, into layer: MTLTexture, layerID: UUID, origin: MTLOrigin,
    size: MTLSize, cb: MTLCommandBuffer
  ) -> StrokeSnapshot? {
    let before = copyRegion(layer, origin: origin, size: size, cb: cb)
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = layer
    pass.colorAttachments[0].loadAction = .load
    pass.colorAttachments[0].storeAction = .store
    if let enc = cb.makeRenderCommandEncoder(descriptor: pass) {
      enc.setRenderPipelineState(strokeStyle.erase ? commitErasePipeline : commitPaintPipeline)
      enc.setScissorRect(
        MTLScissorRect(x: origin.x, y: origin.y, width: size.width, height: size.height))
      var view = canvasTargetView()
      var quad = SIMD4<Float>(0, 0, Float(canvasSize.width), Float(canvasSize.height))
      var style = LayerStyle(
        strokeColor: strokeStyle.color, strokeOpacity: strokeStyle.opacity,
        strokeMode: strokeStyle.erase ? 2 : 1)
      enc.setVertexBytes(&view, length: MemoryLayout<ViewUniforms>.stride, index: 0)
      enc.setVertexBytes(&quad, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
      enc.setFragmentTexture(strokeTexture, index: 0)
      enc.setFragmentBytes(&style, length: MemoryLayout<LayerStyle>.stride, index: 0)
      enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
      enc.endEncoding()
    }
    let after = copyRegion(layer, origin: origin, size: size, cb: cb)
    if let blit = cb.makeBlitCommandEncoder() {
      blit.generateMipmaps(for: layer)
      blit.endEncoding()
    }
    cb.commit()
    lastCommandBuffer = cb
    guard let before, let after else { return nil }
    return StrokeSnapshot(
      layerID: layerID, origin: origin, size: size, before: before, after: after)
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
    let bytesPerRow = snap.size.width * 4
    blit.copy(
      from: before ? snap.before : snap.after, sourceOffset: 0, sourceBytesPerRow: bytesPerRow,
      sourceBytesPerImage: bytesPerRow * snap.size.height, sourceSize: snap.size, to: layer,
      destinationSlice: 0, destinationLevel: 0, destinationOrigin: snap.origin)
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

  /// 획 버퍼(1)·예측 버퍼(2)는 셰이더가 늘 받으므로 쓰지 않는 레이어에도 묶어 둔다.
  private func drawLayers(_ enc: MTLRenderCommandEncoder, _ infos: [LayerInfo], liveStroke: Bool) {
    enc.setFragmentTexture(strokeTexture, index: 1)
    enc.setFragmentTexture(predictionTexture, index: 2)
    for info in infos where info.isVisible {
      guard let texture = layers[info.id] else { continue }
      var style = LayerStyle(opacity: Float(info.opacity))
      if liveStroke, let stroke = activeStroke, stroke.layerID == info.id {
        style.strokeColor = stroke.style.color
        style.strokeOpacity = stroke.style.opacity
        style.strokeMode = stroke.style.erase ? 2 : 1
        style.predicted = prediction.isEmpty ? 0 : 1
      }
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
