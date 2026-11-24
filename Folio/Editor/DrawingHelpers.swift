import CoreGraphics
import FolioCore
import Foundation

/// 그리기 도우미(명세 10단계): 영역 안에만 칠하기, 좌우 대칭, 골라서 옮기기·복제. 모양 그리기는 획 경로(`EditorModel` 「획」)에 있다.
/// 다섯 문서 모두 같다. 영역·대칭 켜기는 저장하지 않고, 미술·장면의 대칭 축만 문서에 저장한다.
extension EditorModel {
  // MARK: 영역 안에만 칠하기

  /// 「이 안에만 그리기」: 두른 올가미가 칠할 영역이 된다. 붓·지우개는 그 안에서만 묻고(가장자리 1 px쯤 부드럽게),
  /// 레이어를 바꿔도 그대로다. 올가미 전에 쓰던 붓·지우개로 돌아가 바로 칠한다. 기록에는 들지 않는다.
  func paintInsideLasso() async {
    guard let shape = lasso, !isLassoBusy else { return }
    isLassoBusy = true
    defer { isLassoBusy = false }
    let (width, height) = (Int(renderer.canvasSize.width), Int(renderer.canvasSize.height))
    let mask = await Task.detached(priority: .userInitiated) {
      shape.regionMask(canvasWidth: width, canvasHeight: height)
    }.value
    guard lasso == shape, Int(renderer.canvasSize.width) == width,
      Int(renderer.canvasSize.height) == height
    else { return }
    guard let mask else {
      message = "캔버스 안을 둘러 주세요"
      return
    }
    settleStroke()
    renderer.setRegion(mask)
    paintRegion = shape
    cancelLasso()
    tool = paintTool
    canvasView?.updateHandles()
    canvasView?.requestRedraw()
  }

  /// 「풀기」.
  func releaseRegion() {
    guard paintRegion != nil else { return }
    settleStroke()
    renderer.setRegion(nil)
    paintRegion = nil
    canvasView?.updateHandles()
    canvasView?.requestRedraw()
  }

  // MARK: 좌우 대칭

  /// 축을 손잡이로 옮길 수 있는 문서(미술·장면). 칸이 있는 문서는 칸 가운데에 고정이다.
  var mirrorAxisIsMovable: Bool { isWorld || isScene || isStudy }

  /// 미술·장면의 지금 축(끄는 중이면 끄는 값). 없던 문서는 캔버스 가운데.
  var freeMirrorX: Double {
    liveMirrorX
      ?? MirrorAxis.freeAxis(
        saved: scene?.mirrorX ?? world?.mirrorX ?? study?.mirrorX,
        canvasWidth: Double(renderer.canvasSize.width))
  }

  /// 화면에 보일 축들(캔버스 px).
  var mirrorAxes: [Double] { mirrorAxisIsMovable ? [freeMirrorX] : MirrorAxis.panelAxes }

  /// `start`에서 시작한 획의 축. 대칭을 껐거나 옆 칸에서 시작했으면 nil.
  func mirrorAxis(forStrokeAt start: CGPoint) -> Double? {
    guard mirrorEnabled else { return nil }
    return mirrorAxisIsMovable ? freeMirrorX : MirrorAxis.panelAxis(startX: Double(start.x))
  }

  func dragMirrorAxis(to x: Double) {
    guard mirrorAxisIsMovable else { return }
    liveMirrorX = min(max(x, 0), Double(renderer.canvasSize.width))
  }

  /// 손을 뗐을 때 — 끄던 축을 문서에 넣는다(저장한다). 되돌리기 기록에는 넣지 않는다(문서 설정이다).
  func endMirrorAxisDrag() {
    guard let x = liveMirrorX else { return }
    liveMirrorX = nil
    if var document = scene {
      guard document.mirrorX != x else { return }
      document.mirrorX = x
      page = document
    } else if var document = world {
      guard document.mirrorX != x else { return }
      document.mirrorX = x
      page = document
    } else if var document = study {
      guard document.mirrorX != x else { return }
      document.mirrorX = x
      page = document
    } else {
      return
    }
    documentChanged()
  }

  // MARK: 골라서 옮기기 · 복제

  /// 「옮기기」(`duplicate` false)·「복제」: 두른 모양 안의 지금 레이어 그림을 떼어 놓기 상태로 띄운다.
  /// 옮기기는 화면에서만 그 자리를 비우고, 레이어는 「놓기」 때 한 번에 고친다 — 「취소」하면 떼기 전 그대로다.
  func liftLasso(duplicate: Bool) async {
    guard let shape = lasso, !isLassoBusy, !isPlacing, let layer = activeLayer else { return }
    guard layer.isVisible else {
      message = duplicate ? "숨긴 레이어에서는 복제할 수 없습니다" : "숨긴 레이어에서는 옮길 수 없습니다"
      return
    }
    isLassoBusy = true
    defer { isLassoBusy = false }
    settleStroke()
    let (width, height) = (Int(renderer.canvasSize.width), Int(renderer.canvasSize.height))
    let mask = await Task.detached(priority: .userInitiated) {
      shape.eraseMask(canvasWidth: width, canvasHeight: height, side: .inside)
    }.value
    guard lasso == shape, Int(renderer.canvasSize.width) == width,
      Int(renderer.canvasSize.height) == height
    else { return }
    guard let mask,
      let pixels = renderer.layerBytes(
        layer.id, x: mask.x, y: mask.y, width: mask.width, height: mask.height)
    else {
      message = "고른 곳에 그림이 없습니다"
      return
    }
    let lifted = await Task.detached(priority: .userInitiated) {
      LiftedPixels.cut(pixels, mask: mask)
    }.value
    guard lasso == shape else { return }
    guard let lifted, let image = Self.image(lifted) else {
      message = "고른 곳에 그림이 없습니다"
      return
    }
    cancelLasso()
    if !duplicate { renderer.setHole(mask, layerID: layer.id) }
    let start = lifted.startPlacement
    placement = start
    placing = PlacingPicture(
      image: image, name: layer.name, start: start,
      lift: PlacingPicture.Lift(layerID: layer.id, erase: duplicate ? nil : mask))
    canvasView?.updateInputMode()
    canvasView?.updatePlacement()
    canvasView?.requestRedraw()
  }

  /// 「놓기」(떼어 낸 그림): 새 자리를 덮는 사각형만 구워 같은 레이어에 붙인다. 옮기기만 했으면 픽셀에 맞춰 놓아 흐려지지 않는다.
  func commitLift(_ picture: PlacingPicture, lift: PlacingPicture.Lift, placement: PicturePlacement)
    async
  {
    isBaking = true
    defer { isBaking = false }
    let placed = placement.pixelAligned
    let canvas = CGRect(origin: .zero, size: renderer.canvasSize)
    let rect = placed.coveredRect(in: canvas)
    let image = picture.image
    var paste: (rgba: [UInt8], rect: CGRect)?
    if !rect.isNull, !rect.isEmpty {
      let transform = placed.bitmapTransform(into: rect)
      let (w, h) = (Int(rect.width), Int(rect.height))
      // 배율 1로 옮기기만 했으면 다시 찍지 않고 픽셀 그대로 옮긴다(보간하면 반 픽셀씩 번진다).
      let exact = placed.scale == 1 && placed.rotation == 0
      let rgba = await Task.detached(priority: .userInitiated) {
        PictureBaker.rgba(image, transform: transform, width: w, height: h, exact: exact)
      }.value
      paste = rgba.map { ($0, rect) }
    }
    // 굽는 사이에 다른 문서를 열었으면(놓던 그림이 사라졌으면) 버린다.
    guard placing?.id == picture.id else { return }
    // 캔버스 밖으로 다 끌어냈으면 붙일 것은 없고, 옮기기면 떼어 낸 자리만 지운다.
    guard paste != nil || lift.erase != nil,
      pasteLifted(lift.layerID, erase: lift.erase, paste: paste)
    else {
      message = "그림을 붙이지 못했습니다"
      endPlacing()
      return
    }
    endPlacing()
  }

  /// 떼어 낸 픽셀(미리 곱한 RGBA)을 놓기 상태에 띄울 그림으로.
  nonisolated static func image(_ lifted: LiftedPixels) -> CGImage? {
    guard let provider = CGDataProvider(data: Data(lifted.rgba) as CFData) else { return nil }
    return CGImage(
      width: lifted.width, height: lifted.height, bitsPerComponent: 8, bitsPerPixel: 32,
      bytesPerRow: lifted.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }
}
