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
}

private struct LayerStyle {
  var strokeColor: SIMD4<Float> = .zero
  var opacity: Float = 1
  var strokeOpacity: Float = 0
  var strokeMode: Int32 = 0
  var pad: Float = 0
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
  private var strokeTexture: MTLTexture
  private var tipTexture: MTLTexture

  private var activeStroke:
    (layerID: UUID, style: StrokeStyle, pending: [StampInstance], bounds: CGRect)?
  private var lastCommandBuffer: MTLCommandBuffer?

  private struct Snapshot {
    let layerID: UUID
    let origin: MTLOrigin
    let size: MTLSize
    let before: MTLBuffer
    let after: MTLBuffer
    var bytes: Int { before.length + after.length }
  }
  private var undoStack: [Snapshot] = []
  private var redoStack: [Snapshot] = []
  // 되돌리기 기록이 메모리를 다 먹지 않게, 넘치면 오래된 것부터 버린다.
  private let undoBudgetBytes = 512 * 1024 * 1024

  var canUndo: Bool { !undoStack.isEmpty }
  var canRedo: Bool { !redoStack.isEmpty }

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
    activeStroke = nil
    removeAllLayers()
    guideTexture = nil
    guard width != self.width || height != self.height else { return }
    let stroke = try Self.makeTexture(
      device, format: .r8Unorm, mipmapped: false, width: width, height: height)
    self.width = width
    self.height = height
    strokeTexture = stroke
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

  func removeLayer(_ id: UUID) {
    layers[id] = nil
    undoStack.removeAll { $0.layerID == id }
    redoStack.removeAll { $0.layerID == id }
  }

  func removeAllLayers() {
    layers.removeAll()
    undoStack.removeAll()
    redoStack.removeAll()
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
    guard layers[layerID] != nil, let cb = queue.makeCommandBuffer() else { return }
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = strokeTexture
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    pass.colorAttachments[0].storeAction = .store
    cb.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
    cb.commit()
    lastCommandBuffer = cb
    activeStroke = (layerID, style, [], .null)
  }

  func addStamps(_ stamps: [Stamp]) {
    guard activeStroke != nil, !stamps.isEmpty else { return }
    for s in stamps {
      activeStroke!.pending.append(
        StampInstance(
          center: SIMD2(Float(s.center.x), Float(s.center.y)), diameter: Float(s.diameter),
          alpha: Float(s.alpha)))
    }
  }

  func endStroke(bounds: CGRect) {
    guard let stroke = activeStroke, let layer = layers[stroke.layerID],
      let cb = queue.makeCommandBuffer()
    else {
      activeStroke = nil
      return
    }
    encodePendingStamps(cb)
    let rect = bounds.intersection(CGRect(origin: .zero, size: canvasSize)).integral
    guard !rect.isEmpty else {
      cb.commit()
      activeStroke = nil
      return
    }
    let origin = MTLOrigin(x: Int(rect.minX), y: Int(rect.minY), z: 0)
    let size = MTLSize(width: Int(rect.width), height: Int(rect.height), depth: 1)
    let before = copyRegion(layer, origin: origin, size: size, cb: cb)

    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = layer
    pass.colorAttachments[0].loadAction = .load
    pass.colorAttachments[0].storeAction = .store
    if let enc = cb.makeRenderCommandEncoder(descriptor: pass) {
      enc.setRenderPipelineState(stroke.style.erase ? commitErasePipeline : commitPaintPipeline)
      enc.setScissorRect(
        MTLScissorRect(x: origin.x, y: origin.y, width: size.width, height: size.height))
      var view = canvasTargetView()
      var quad = SIMD4<Float>(0, 0, Float(canvasSize.width), Float(canvasSize.height))
      var style = LayerStyle(
        strokeColor: stroke.style.color, strokeOpacity: stroke.style.opacity,
        strokeMode: stroke.style.erase ? 2 : 1)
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
    activeStroke = nil

    if let before, let after {
      undoStack.append(
        Snapshot(layerID: stroke.layerID, origin: origin, size: size, before: before, after: after))
      redoStack.removeAll()
      var total = undoStack.reduce(0) { $0 + $1.bytes }
      while total > undoBudgetBytes, undoStack.count > 1 {
        total -= undoStack.removeFirst().bytes
      }
    }
  }

  func cancelStroke() {
    activeStroke = nil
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

  /// 되돌린 레이어 id를 돌려준다(저장할 레이어를 알리기 위해).
  func undo() -> UUID? { restore(from: &undoStack, to: &redoStack, useBefore: true) }
  func redo() -> UUID? { restore(from: &redoStack, to: &undoStack, useBefore: false) }

  private func restore(from: inout [Snapshot], to: inout [Snapshot], useBefore: Bool) -> UUID? {
    guard let snap = from.popLast(), let layer = layers[snap.layerID],
      let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder()
    else { return nil }
    let bytesPerRow = snap.size.width * 4
    blit.copy(
      from: useBefore ? snap.before : snap.after, sourceOffset: 0, sourceBytesPerRow: bytesPerRow,
      sourceBytesPerImage: bytesPerRow * snap.size.height, sourceSize: snap.size, to: layer,
      destinationSlice: 0, destinationLevel: 0, destinationOrigin: snap.origin)
    blit.generateMipmaps(for: layer)
    blit.endEncoding()
    cb.commit()
    lastCommandBuffer = cb
    to.append(snap)
    return snap.layerID
  }

  private func encodePendingStamps(_ cb: MTLCommandBuffer) {
    guard var stroke = activeStroke, !stroke.pending.isEmpty else { return }
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = strokeTexture
    pass.colorAttachments[0].loadAction = .load
    pass.colorAttachments[0].storeAction = .store
    guard let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { return }
    enc.setRenderPipelineState(stampPipeline)
    var view = canvasTargetView()
    enc.setVertexBytes(&view, length: MemoryLayout<ViewUniforms>.stride, index: 0)
    enc.setFragmentTexture(tipTexture, index: 0)
    enc.setFragmentSamplerState(linearSampler, index: 0)
    // setVertexBytes는 4KB까지라, 많이 쌓인 점은 버퍼로 넘긴다.
    let buffer = device.makeBuffer(
      bytes: stroke.pending, length: MemoryLayout<StampInstance>.stride * stroke.pending.count,
      options: .storageModeShared)
    enc.setVertexBuffer(buffer, offset: 0, index: 1)
    enc.drawPrimitives(
      type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: stroke.pending.count)
    enc.endEncoding()
    stroke.pending.removeAll(keepingCapacity: true)
    activeStroke = stroke
  }

  private func canvasTargetView() -> ViewUniforms {
    ViewUniforms(
      scale: SIMD2(2 / Float(canvasSize.width), -2 / Float(canvasSize.height)),
      offset: SIMD2(-1, 1), canvasSize: SIMD2(Float(canvasSize.width), Float(canvasSize.height)))
  }

  // MARK: 화면

  /// 화면에 그릴 것: 그림 레이어와 그 아래 기초선(설정화) 또는 구도 가이드(장면).
  struct Content {
    var layers: [LayerInfo]
    var guideVisible: Bool
    var guideOpacity: Double
  }

  func draw(
    to drawable: MTLTexture, passDescriptor: MTLRenderPassDescriptor, transform: ViewTransform,
    content: Content, present: (MTLCommandBuffer) -> Void
  ) {
    guard let cb = queue.makeCommandBuffer() else { return }
    encodePendingStamps(cb)
    passDescriptor.colorAttachments[0].loadAction = .clear
    passDescriptor.colorAttachments[0].clearColor = MTLClearColor(
      red: 0.957, green: 0.945, blue: 0.918, alpha: 1)
    guard let enc = cb.makeRenderCommandEncoder(descriptor: passDescriptor) else { return }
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
    enc.setFragmentTexture(strokeTexture, index: 1)
    if content.guideVisible, let guide = guideTexture {
      drawLayer(enc, guide, style: LayerStyle(opacity: Float(content.guideOpacity)))
    }
    for info in content.layers where info.isVisible {
      guard let texture = layers[info.id] else { continue }
      var style = LayerStyle(opacity: Float(info.opacity))
      if let stroke = activeStroke, stroke.layerID == info.id {
        style.strokeColor = stroke.style.color
        style.strokeOpacity = stroke.style.opacity
        style.strokeMode = stroke.style.erase ? 2 : 1
      }
      drawLayer(enc, texture, style: style)
    }
    enc.endEncoding()
    present(cb)
    cb.commit()
    lastCommandBuffer = cb
  }

  private func drawLayer(_ enc: MTLRenderCommandEncoder, _ texture: MTLTexture, style: LayerStyle) {
    var style = style
    enc.setFragmentTexture(texture, index: 0)
    enc.setFragmentBytes(&style, length: MemoryLayout<LayerStyle>.stride, index: 0)
    enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
  }

  // MARK: 추출

  /// 보이는 그림 레이어만 합친 캔버스(기초선 제외). 미리 곱한 RGBA, 위에서 아래 행 순서.
  func flattenedBytes(layers infos: [LayerInfo]) -> [UInt8]? {
    guard let target = try? makeCanvasTexture(.rgba8Unorm, mipmapped: false),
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
    // 추출은 원본 해상도 그대로여야 하므로 밉맵 없이 가장 가까운 픽셀을 읽는다.
    let nearest = MTLSamplerDescriptor()
    enc.setFragmentSamplerState(device.makeSamplerState(descriptor: nearest), index: 0)
    enc.setFragmentTexture(strokeTexture, index: 1)
    for info in infos where info.isVisible {
      guard let texture = layers[info.id] else { continue }
      drawLayer(enc, texture, style: LayerStyle(opacity: Float(info.opacity)))
    }
    enc.endEncoding()
    cb.commit()
    cb.waitUntilCompleted()
    return readBytes(target)
  }
}
