import CoreGraphics
import FolioCore
import Metal
import simd

// WorldShaderSource.swift의 구조체와 배치가 같아야 한다.
private struct SceneUniforms {
  var clip: simd_float4x4
  var eye: SIMD4<Float>
  var forward: SIMD4<Float>
  var grid: SIMD4<Float>
}

enum WorldRendererError: Error {
  case noQueue
}

private struct CompositeUniforms {
  var paper: SIMD4<Float>
  var ink: SIMD4<Float>
  var horizon: SIMD4<Float>
  var frame: SIMD4<Float>
  var fade: SIMD4<Float>
  var light: SIMD4<Float>
}

/// 세계의 덩어리를 선 위주로 그리는 실시간 렌더러(명세 5단계 「카메라」). 한 프레임에 두 번 그린다 —
/// 덩어리와 땅의 법선·깊이·덩어리 번호를 텍스처에 담고, 화면 한 장에서 이웃 칸과 견줘 윤곽·모서리·땅과 만나는 선을 뽑는다.
/// 삼각형 수만 개라 iPad에서 한 프레임에 1 ms 남짓이면 끝난다. UIKit에 묶이지 않아 Mac에서도 그려 볼 수 있다.
@MainActor
final class WorldRenderer {
  /// 그릴 것 하나.
  struct Frame {
    var viewpoint: WorldViewpoint
    /// 「이 구도로 그리기」로 굳힐 캔버스 크기(px). 렌즈의 세로 화각이 이 높이에 맞는다.
    var canvasSize: CGSize
    /// 드로어블 안에서 캔버스가 놓이는 사각형(px). 밖은 어둡게 누른다.
    var frame: CGRect
    var fade: (near: Double, far: Double)
    var gridCell: Double
    /// 선 굵기(드로어블 px). 레티나에서 1 pt 남짓이 되게.
    var lineWidth: Double
  }

  let device: MTLDevice
  let queue: MTLCommandQueue
  private let worldPipeline: MTLRenderPipelineState
  private let groundPipeline: MTLRenderPipelineState
  private let compositePipeline: MTLRenderPipelineState
  private let depthState: MTLDepthStencilState
  private var mesh: MTLBuffer?
  private var vertexCount = 0
  private(set) var world: World?
  private var normalGrid: MTLTexture?
  private var depthShape: MTLTexture?
  private var depth: MTLTexture?

  static let paper = SIMD4<Float>(0.965, 0.957, 0.937, 1)
  static let ink = SIMD4<Float>(
    Float(WorldGuideRaster.color.r), Float(WorldGuideRaster.color.g),
    Float(WorldGuideRaster.color.b), 0.95)

  init(device: MTLDevice, pixelFormat: MTLPixelFormat = .bgra8Unorm) throws {
    guard let queue = device.makeCommandQueue() else { throw WorldRendererError.noQueue }
    self.device = device
    self.queue = queue
    let library = try device.makeLibrary(source: worldShaderSource, options: nil)

    func gbuffer(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
      let d = MTLRenderPipelineDescriptor()
      d.vertexFunction = library.makeFunction(name: vertex)
      d.fragmentFunction = library.makeFunction(name: fragment)
      d.colorAttachments[0].pixelFormat = .rgba16Float
      d.colorAttachments[1].pixelFormat = .rg32Float
      d.depthAttachmentPixelFormat = .depth32Float
      return try device.makeRenderPipelineState(descriptor: d)
    }
    worldPipeline = try gbuffer("worldVertex", "worldFragment")
    groundPipeline = try gbuffer("groundVertex", "groundFragment")
    let c = MTLRenderPipelineDescriptor()
    c.vertexFunction = library.makeFunction(name: "fullscreenVertex")
    c.fragmentFunction = library.makeFunction(name: "compositeFragment")
    c.colorAttachments[0].pixelFormat = pixelFormat
    compositePipeline = try device.makeRenderPipelineState(descriptor: c)

    // 깊이를 거꾸로 둔다(가까운 면이 1) — 먼 산까지 한 버퍼에 정밀하게 담으려고.
    let ds = MTLDepthStencilDescriptor()
    ds.depthCompareFunction = .greater
    ds.isDepthWriteEnabled = true
    depthState = device.makeDepthStencilState(descriptor: ds)!
  }

  func setWorld(_ world: World) {
    guard self.world?.id != world.id else { return }
    self.world = world
    let vertices = world.renderMesh.vertices
    vertexCount = vertices.count / WorldRenderMesh.floatsPerVertex
    mesh =
      vertices.isEmpty
      ? nil
      : vertices.withUnsafeBytes {
        device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)
      }
  }

  private func prepareTextures(width: Int, height: Int) {
    guard normalGrid?.width != width || normalGrid?.height != height else { return }
    func make(_ format: MTLPixelFormat, _ usage: MTLTextureUsage) -> MTLTexture? {
      let d = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: format, width: width, height: height, mipmapped: false)
      d.usage = usage
      d.storageMode = .private
      return device.makeTexture(descriptor: d)
    }
    normalGrid = make(.rgba16Float, [.renderTarget, .shaderRead])
    depthShape = make(.rg32Float, [.renderTarget, .shaderRead])
    depth = make(.depth32Float, [.renderTarget])
  }

  /// `target`(드로어블) 전체를 그린다.
  func encode(_ commandBuffer: MTLCommandBuffer, target: MTLTexture, frame: Frame) {
    prepareTextures(width: target.width, height: target.height)
    guard let normalGrid, let depthShape, let depth else { return }
    let drawable = CGSize(width: target.width, height: target.height)
    let vp = frame.viewpoint
    let basis = vp.basis
    let near = 0.05
    var scene = SceneUniforms(
      clip: vp.clipMatrix(
        canvasSize: frame.canvasSize, frame: frame.frame, drawableSize: drawable, near: near),
      eye: SIMD4(Float(vp.eye.x), Float(vp.eye.y), Float(vp.eye.z), 1),
      forward: SIMD4(Float(basis.forward.x), Float(basis.forward.y), Float(basis.forward.z), 0),
      grid: SIMD4(
        Float(frame.gridCell), Float(min(frame.fade.far, frame.gridCell * 40)), 0, 0))

    let g = MTLRenderPassDescriptor()
    g.colorAttachments[0].texture = normalGrid
    g.colorAttachments[0].loadAction = .clear
    g.colorAttachments[0].storeAction = .store
    g.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    g.colorAttachments[1].texture = depthShape
    g.colorAttachments[1].loadAction = .clear
    g.colorAttachments[1].storeAction = .store
    g.colorAttachments[1].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    g.depthAttachment.texture = depth
    g.depthAttachment.loadAction = .clear
    g.depthAttachment.storeAction = .dontCare
    g.depthAttachment.clearDepth = 0
    if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: g) {
      enc.setDepthStencilState(depthState)
      // 덩어리는 모두 닫혀 있어 뒷면은 앞면에 가린다. 캔버스 좌표는 y가 아래로 +라 앞면이 시계 반대로 맺힌다.
      enc.setFrontFacing(.counterClockwise)
      enc.setCullMode(.back)
      if vp.eye.y > 0 {
        enc.setRenderPipelineState(groundPipeline)
        enc.setVertexBytes(&scene, length: MemoryLayout<SceneUniforms>.stride, index: 1)
        enc.setFragmentBytes(&scene, length: MemoryLayout<SceneUniforms>.stride, index: 1)
        enc.setCullMode(.none)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        enc.setCullMode(.back)
      }
      if let mesh, vertexCount > 0 {
        enc.setRenderPipelineState(worldPipeline)
        enc.setVertexBuffer(mesh, offset: 0, index: 0)
        enc.setVertexBytes(&scene, length: MemoryLayout<SceneUniforms>.stride, index: 1)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertexCount)
      }
      enc.endEncoding()
    }

    var composite = CompositeUniforms(
      paper: Self.paper, ink: Self.ink, horizon: horizonLine(frame, drawable: drawable),
      frame: SIMD4(
        Float(frame.frame.minX), Float(frame.frame.minY), Float(frame.frame.maxX),
        Float(frame.frame.maxY)),
      fade: SIMD4(Float(frame.fade.near), Float(frame.fade.far), Float(frame.lineWidth), 0),
      light: SIMD4(0.35, 0.85, 0.4, 0))
    let c = MTLRenderPassDescriptor()
    c.colorAttachments[0].texture = target
    c.colorAttachments[0].loadAction = .dontCare
    c.colorAttachments[0].storeAction = .store
    if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: c) {
      enc.setRenderPipelineState(compositePipeline)
      enc.setFragmentTexture(normalGrid, index: 0)
      enc.setFragmentTexture(depthShape, index: 1)
      enc.setFragmentBytes(&composite, length: MemoryLayout<CompositeUniforms>.stride, index: 0)
      enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      enc.endEncoding()
    }
  }

  /// 지평선을 드로어블 px의 직선(ax + by + c = 0, a² + b² = 1)으로. 기울기만큼 돈다.
  private func horizonLine(_ frame: Frame, drawable: CGSize) -> SIMD4<Float> {
    let vp = frame.viewpoint
    let k = frame.frame.width / frame.canvasSize.width
    let focal = vp.focalLength(canvasHeight: frame.canvasSize.height) * k
    let center = CGPoint(x: frame.frame.midX, y: frame.frame.midY)
    // 기울이기 전 화면에서 지평선은 광축보다 focal·tan(pitch)만큼 아래인 가로선이다.
    let offset = focal * tan(vp.pitch * .pi / 180)
    guard offset.isFinite, abs(offset) < 1e6 else { return .zero }
    let roll = vp.roll * .pi / 180
    // 가로선의 법선 (0, 1)을 기울기만큼 돌린다.
    let n = SIMD2(-sin(roll), cos(roll))
    let point = SIMD2(center.x - sin(roll) * offset, center.y + cos(roll) * offset)
    let c = -(n.x * point.x + n.y * point.y)
    return SIMD4(Float(n.x), Float(n.y), Float(c), 1)
  }
}
