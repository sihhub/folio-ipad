import CoreGraphics
import FolioCore
import Foundation
import UIKit
import UniformTypeIdentifiers

/// 넣어서 자리를 잡는 그림 하나(명세 9단계 「놓기」). 넣은 그림 파일 자체는 문서에 두지 않는다 — 「놓기」로 구운 것만
/// 그림 레이어의 원본으로 남는다.
struct PlacingPicture: Identifiable {
  let id = UUID()
  let image: CGImage
  /// 레이어 이름 「그림 · <이름>」의 이름.
  let name: String
  /// 「처음 자리로」가 돌아갈 자리.
  let start: PicturePlacement
  /// 올가미로 떼어 낸 그림(명세 10단계 「골라서 옮기기·복제」)이면 그 레이어와, 옮기기일 때 지울 자리.
  /// 「놓기」하면 새 레이어가 아니라 그 레이어의 새 자리에 붙인다.
  var lift: Lift?

  struct Lift {
    let layerID: UUID
    /// 옮기기면 떼어 낸 자리의 마스크(놓을 때 지운다), 복제면 nil.
    let erase: LassoMask?
  }
}

/// 「그림 넣기 ▾」의 길(명세 9단계).
enum PictureSource: Hashable {
  case reference, photos, files, paste
}

/// 그림 넣기(명세 9단계): 그림을 넣어 자리를 잡고(놓기) 그림 레이어로 굽기, 올가미로 지우기.
extension EditorModel {
  /// 넣을 그림 긴 변의 한도(px). 캔버스 긴 변(예전 설정화 6000)을 넘는 그림은 굽기만 무겁고, 캔버스에 맞춰 넣어도 더 선명해지지 않는다.
  nonisolated static let pictureMaxPixel = 4096

  /// 「참고 스케치에서」가 보이는 참고 그림 — 이 문서와 같은 탭의 참고.
  var referenceKind: ReferenceKind { study?.kind ?? legacy?.kind.tab ?? .character }

  var isPlacing: Bool { placing != nil }

  // MARK: 그림 넣기

  /// 그림 파일 바이트(방향 정보 포함)를 풀어 놓기로 간다.
  func insertPicture(data: Data, name: String) async {
    let side = Self.pictureMaxPixel
    let image = await Task.detached(priority: .userInitiated) {
      ReferenceImageIO.image(data: data, maxPixel: side)
    }.value
    guard let image else {
      message = "그림을 읽지 못했습니다"
      return
    }
    beginPlacing(image, name: name)
  }

  /// 파일 앱에서 고른 파일이나 참고 그림 원본. 이름을 주지 않으면 파일 이름(확장자 뺌)이다.
  func insertPicture(fileAt url: URL, name: String? = nil) async {
    let access = url.startAccessingSecurityScopedResource()
    let data = try? Data(contentsOf: url)
    if access { url.stopAccessingSecurityScopedResource() }
    guard let data else {
      message = "그림을 읽지 못했습니다"
      return
    }
    await insertPicture(data: data, name: name ?? url.deletingPathExtension().lastPathComponent)
  }

  /// 「붙여넣기」 — 클립보드의 첫 그림.
  func pastePicture() async {
    let board = UIPasteboard.general
    guard board.hasImages,
      let provider = board.itemProviders.first(where: {
        $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
      })
    else {
      message = "붙여넣을 그림이 없습니다"
      return
    }
    let name = provider.suggestedName ?? "붙여넣은 그림"
    let data = await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
      _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
        continuation.resume(returning: data)
      }
    }
    guard let data else {
      message = "붙여넣을 그림을 읽지 못했습니다"
      return
    }
    await insertPicture(data: data, name: name)
  }

  // MARK: 놓기

  /// 그림을 캔버스 위에 띄운다. 처음 자리는 캔버스 안에 다 들어오는 가장 큰 크기로, 가운데.
  func beginPlacing(_ image: CGImage, name: String) {
    guard !isSwitching, image.width > 0, image.height > 0 else { return }
    settleStroke()
    cancelLasso()
    let area = CGRect(origin: .zero, size: renderer.canvasSize)
    let start = PicturePlacement.fitting(
      pictureSize: CGSize(width: image.width, height: image.height), in: area)
    placement = start
    placing = PlacingPicture(image: image, name: name, start: start)
    canvasView?.updateInputMode()
    // 확대해 둔 곳과 상관없이 캔버스 전체가 다 보이게.
    canvasView?.fit()
    canvasView?.updatePlacement()
  }

  func movePlacement(by delta: CGVector) {
    placement?.move(by: delta)
  }

  func followPlacement(from: (CGPoint, CGPoint), to: (CGPoint, CGPoint)) {
    placement?.follow(from: from, to: to)
  }

  /// 「좌우 뒤집기」.
  func flipPlacement() {
    placement?.flipHorizontally()
    canvasView?.updatePlacement()
  }

  /// 「처음 자리로」.
  func resetPlacement() {
    guard let placing else { return }
    placement = placing.start
    canvasView?.updatePlacement()
  }

  /// 「취소」 — 아무것도 넣지 않는다. 떼어 낸 그림이면 떼기 전 그대로다(레이어는 아직 고치지 않았다).
  func cancelPlacing() {
    guard placing != nil, !isBaking else { return }
    endPlacing()
  }

  /// 「놓기」: 그림을 캔버스 px로 구워 지금 레이어 바로 위에 「그림 · <이름>」 그림 레이어로 넣고 고른다.
  /// 떼어 낸 그림이면 그 레이어의 새 자리에 붙인다.
  func commitPlacing() async {
    guard let picture = placing, let placement, !isBaking else { return }
    if let lift = picture.lift {
      await commitLift(picture, lift: lift, placement: placement)
      return
    }
    isBaking = true
    defer { isBaking = false }
    let (width, height) = (Int(renderer.canvasSize.width), Int(renderer.canvasSize.height))
    let transform = placement.bitmapTransform(canvasHeight: Double(height))
    // 원본은 그림이 덮는 곳만 잘라 둔다(명세 9단계 「그림 레이어」) — 비지 않은 픽셀만 찾으면 되므로 그 둘레만 본다.
    let covered = placement.coveredRect(in: CGRect(x: 0, y: 0, width: width, height: height))
      .insetBy(dx: -2, dy: -2)
    let image = picture.image
    let baked = await Task.detached(priority: .userInitiated) {
      () -> (rgba: [UInt8], original: (rect: PictureOriginal, rgba: [UInt8])?)? in
      guard let rgba = PictureBaker.rgba(image, transform: transform, width: width, height: height)
      else { return nil }
      let bounds = opaqueBounds(rgba: rgba, width: width, height: height, within: covered)
      return (rgba, bounds.map { ($0, cropRGBA(rgba, width: width, rect: $0.rect)) })
    }.value
    // 굽는 사이에 다른 문서를 열었으면(놓던 그림이 사라졌으면) 버린다.
    guard placing?.id == picture.id else { return }
    guard let baked,
      insertLayer(
        named: LayerInfo.pictureName(picture.name), rgba: baked.rgba, original: baked.original)
    else {
      message = "그림을 넣지 못했습니다"
      return
    }
    endPlacing()
  }

  func endPlacing() {
    placing = nil
    placement = nil
    renderer.setHole(nil, layerID: nil)
    canvasView?.updateInputMode()
    canvasView?.updatePlacement()
    canvasView?.requestRedraw()
  }

  // MARK: 올가미

  /// 손을 뗐을 때 — 닫힌 모양이 되면 두고 작은 막대를 띄운다. 넓이가 없으면(점·선) 버린다.
  func closeLasso(_ shape: Lasso) {
    lasso = shape.canClose ? shape : nil
    if lasso == nil { lassoFrame = nil }
    canvasView?.updateLasso()
  }

  /// 「취소」나 다른 도구·상태로 바꿀 때.
  func cancelLasso() {
    guard lasso != nil || lassoFrame != nil else { return }
    lasso = nil
    lassoFrame = nil
    canvasView?.updateLasso()
  }

  /// 「안쪽 지우기」 · 「바깥 지우기」 — 지금 레이어에서만, 가장자리는 살짝 부드럽게. 되돌리기 한 칸.
  func eraseLasso(_ side: LassoSide) async {
    guard let shape = lasso, !isLassoBusy, let layer = activeLayer else { return }
    guard layer.isVisible else {
      message = "숨긴 레이어에서는 지울 수 없습니다"
      return
    }
    isLassoBusy = true
    defer { isLassoBusy = false }
    let (width, height) = (Int(renderer.canvasSize.width), Int(renderer.canvasSize.height))
    let mask = await Task.detached(priority: .userInitiated) {
      shape.eraseMask(canvasWidth: width, canvasHeight: height, side: side)
    }.value
    // 기다리는 사이에 올가미를 다시 둘렀거나 문서를 바꿨으면 지우지 않는다.
    guard lasso == shape, Int(renderer.canvasSize.width) == width,
      Int(renderer.canvasSize.height) == height
    else { return }
    // 캔버스 밖에만 두른 올가미의 안쪽은 지울 곳이 없다.
    if let mask { erase(layer.id, mask: mask) }
    cancelLasso()
  }
}

#if DEBUG
  /// 시뮬레이터에는 펜슬이 없어, 놓기·올가미를 실행 인자로 손대지 않고 해 보인다(`scripts/sim-shots.sh`).
  extension EditorModel {
    /// 놓기 상태에서: `adjust`면 두 손가락으로 줄이고 돌린 것처럼 옮긴 뒤 좌우로 뒤집고, `place`면 「놓기」를 누른다.
    /// `lasso`가 있으면 정해 둔 모양으로 올가미를 두르고(`open`), 안쪽·바깥을 지운다. `check`면 되돌리기·다시 하기를 확인한다.
    /// 준비 신호에 적을 줄을 돌려준다.
    func runTracingDemo(adjust: Bool, place: Bool, lasso: String?, check: Bool) async -> [String] {
      var lines: [String] = []
      if let placing, let placement {
        lines.append(
          "놓기: 「\(placing.name)」 \(placing.image.width)×\(placing.image.height) px · 처음 자리 가운데 (\(Int(placement.center.x)), \(Int(placement.center.y))) · 배율 \(String(format: "%.3f", placement.scale))"
        )
      }
      if adjust, let placement {
        let c = placement.center
        let turn = 12.0 * .pi / 180
        let a1 = CGPoint(x: c.x - 300 * 0.8 * cos(turn) + 40, y: c.y - 300 * 0.8 * sin(turn) + 30)
        let b1 = CGPoint(x: c.x + 300 * 0.8 * cos(turn) + 40, y: c.y + 300 * 0.8 * sin(turn) + 30)
        followPlacement(
          from: (CGPoint(x: c.x - 300, y: c.y), CGPoint(x: c.x + 300, y: c.y)), to: (a1, b1))
        flipPlacement()
        canvasView?.updatePlacement()
        if let p = self.placement {
          lines.append(
            "옮김: 배율 \(String(format: "%.3f", p.scale)) · 돌림 \(String(format: "%.1f", p.rotation * 180 / .pi))° · 뒤집음 \(p.flipped)"
          )
        }
      }
      // 놓는 그림이 없으면(「이 그림 고치기」로 만든 그림처럼) 지금 레이어에 올가미를 두른다.
      let placed = placing != nil && (place || lasso != nil)
      let layerID = placed ? await placeForDemo() : activeLayer?.id
      if placed {
        lines.append(layerID == nil ? "놓기 실패" : "놓음: \(layersForDemo)")
      }
      guard let lasso, let layerID else {
        lines.append("레이어(위부터): \(layersForDemo)")
        return lines
      }
      showLassoForDemo()
      let side: LassoSide? =
        switch lasso {
        case "inside", "안쪽": .inside
        case "outside", "바깥": .outside
        default: nil
        }
      guard let side else {
        lines.append("올가미: 둘렀음(막대) · \(self.lasso?.points.count ?? 0)점")
        lines.append("레이어(위부터): \(layersForDemo)")
        return lines
      }
      let before = opaquePixelsForDemo(layerID)
      await eraseLasso(side)
      let after = opaquePixelsForDemo(layerID)
      lines.append("올가미 \(side == .inside ? "안쪽" : "바깥") 지우기: 불투명 픽셀 \(before) → \(after)")
      if check {
        lines +=
          placed
          ? await undoCheckForDemo(layerID: layerID, placed: before, erased: after)
          : startingLayerCheckForDemo(layerID: layerID, before: before, erased: after)
      }
      lines.append("레이어(위부터): \(layersForDemo)")
      return lines
    }

    /// 「놓기」를 누르고 넣은 레이어를 돌려준다.
    private func placeForDemo() async -> UUID? {
      guard placing != nil else { return nil }
      let count = page.layers.count
      await commitPlacing()
      guard page.layers.count == count + 1 else { return nil }
      return activeLayer?.id
    }

    /// 캔버스 가운데의 물결진 달걀 모양. 점은 캔버스 px 실수 그대로다.
    func showLassoForDemo() {
      let area = CGRect(origin: .zero, size: renderer.canvasSize)
      let (rx, ry) = (area.width * 0.3, area.height * 0.36)
      let points = (0..<240).map { i -> CGPoint in
        let t = Double(i) / 240 * 2 * .pi
        let wobble = 1 + 0.06 * sin(5 * t)
        return CGPoint(
          x: area.midX + 0.37 + rx * wobble * cos(t),
          y: area.midY - 0.21 + ry * wobble * sin(t) * (sin(t) < 0 ? 0.9 : 1))
      }
      tool = .lasso
      closeLasso(Lasso(points: points))
    }

    var layersForDemo: String {
      page.layers.reversed().map { layer in
        (layer.id == page.activeLayerID ? "▶" : "") + layer.name
      }.joined(separator: " · ")
    }

    func opaquePixelsForDemo(_ id: UUID) -> Int {
      guard let bytes = renderer.layerBytes(id) else { return -1 }
      return bytes.withUnsafeBytes { raw in
        raw.bindMemory(to: UInt32.self).reduce(0) { $0 + ($1 >> 24 != 0 ? 1 : 0) }
      }
    }

    /// 처음부터 있는 그림 레이어(「이 그림 고치기」): 되돌리기 한 번에 올가미 지우기가 돌아가고, 더 되돌릴 것이 없어 레이어가
    /// 남고, 다시 하기로 지운 그대로 돌아오는지.
    private func startingLayerCheckForDemo(layerID: UUID, before: Int, erased: Int) -> [String] {
      let layerCount = page.layers.count
      undo()
      let undone = opaquePixelsForDemo(layerID)
      let nothingLeft = !canUndo
      undo()
      let kept = page.layers.contains { $0.id == layerID } && page.layers.count == layerCount
      let still = opaquePixelsForDemo(layerID)
      redo()
      let redone = opaquePixelsForDemo(layerID)
      let ok = undone == before && nothingLeft && kept && still == before && redone == erased
      return [
        "되돌리기 확인 \(ok ? "통과" : "실패"): 올가미 되돌림 \(undone)(지우기 전 \(before)) · 더 되돌릴 것 없음 \(nothingLeft) · 한 번 더 되돌려도 레이어 남음 \(kept)·그대로 \(still == before) · 다시 하기 \(redone)(지운 뒤 \(erased))"
      ]
    }

    /// 되돌리기 한 번에 올가미 지우기가, 한 번 더에 그림 넣기 전체가 돌아가고, 다시 하기로 그대로 돌아오는지.
    private func undoCheckForDemo(layerID: UUID, placed: Int, erased: Int) async -> [String] {
      let layerCount = page.layers.count
      undo()
      let undoErase = opaquePixelsForDemo(layerID)
      undo()
      let removed =
        !page.layers.contains { $0.id == layerID } && page.layers.count == layerCount - 1
      redo()
      let back = opaquePixelsForDemo(layerID)
      let reselected = page.activeLayerID == layerID
      redo()
      let redoErase = opaquePixelsForDemo(layerID)
      let ok =
        undoErase == placed && removed && back == placed && reselected && redoErase == erased
      return [
        "되돌리기 확인 \(ok ? "통과" : "실패"): 올가미 되돌림 \(undoErase)(넣은 직후 \(placed)) · 그림 넣기 되돌림 레이어 빠짐 \(removed) · 다시 하기 \(back)·고름 \(reselected) · 다시 지움 \(redoErase)(지운 뒤 \(erased))"
      ]
    }
  }
#endif

/// 넣은 그림을 캔버스 px로 굽는다. 메인 스레드에 묶지 않는다.
nonisolated enum PictureBaker {
  /// 「이 그림 고치기」(명세 9단계): 그림 파일을 `width`×`height` 캔버스에 꼭 채워 굽는다. 캔버스가 그림 비율이라 늘려도 모양이
  /// 같다. 원본으로 둘 사각형은 비지 않은 곳만이다(배경 없는 PNG의 투명한 둘레를 덜어 낸다, 다 비었으면 nil). 읽지 못하면 nil.
  static func filling(url: URL, width: Int, height: Int) -> (
    rgba: [UInt8], bounds: PictureOriginal?
  )? {
    guard width > 0, height > 0,
      let image = ReferenceImageIO.image(url: url, maxPixel: max(width, height)),
      image.width > 0, image.height > 0
    else { return nil }
    let scale = CGAffineTransform(
      scaleX: Double(width) / Double(image.width), y: Double(height) / Double(image.height))
    guard let rgba = rgba(image, transform: scale, width: width, height: height) else {
      return nil
    }
    return (rgba, opaqueBounds(rgba: rgba, width: width, height: height))
  }

  /// `width`×`height` 미리 곱한 RGBA(위에서 아래 행 순서). `transform`은 `PicturePlacement.bitmapTransform`.
  /// `exact`면 보간하지 않는다 — 픽셀에 맞춰 옮기기만 한 그림을 그대로 옮길 때.
  static func rgba(
    _ image: CGImage, transform: CGAffineTransform, width: Int, height: Int, exact: Bool = false
  ) -> [UInt8]? {
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let ctx = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      ctx.interpolationQuality = exact ? .none : .high
      ctx.concatenate(transform)
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      return true
    }
    return drawn ? bytes : nil
  }
}
