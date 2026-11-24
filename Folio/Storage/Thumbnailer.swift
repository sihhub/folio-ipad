import CoreGraphics
import FolioCore
import Foundation
import ImageIO

/// 갤러리 카드의 썸네일 PNG를 만든다(명세 「서재와 책」). 저장하는 actor에서 부르므로 메인 스레드에 묶지 않는다.
nonisolated enum Thumbnailer {
  /// 보이는 레이어를 합쳐 `Thumbnail.frameScale` 배율로 줄인 캔버스 전체(미리 곱한 RGBA).
  struct Drawing: Sendable {
    var rgba: [UInt8]
    var width: Int
    var height: Int
  }

  struct Input: Sendable {
    var drawing: Drawing?
    var canvas: (width: Int, height: Int)
    /// 트레이싱·모작 시절 그림 문서의 원본 파일 — 그린 것이 없을 때 옅게 보인다(명세 「예전 문서」).
    var original: URL?
  }

  /// 그린 레이어만 종이 색 위에 합친다. 그린 것이 없으면 원본을 옅게, 원본도 없으면 빈 종이다.
  static func png(_ input: Input) -> Data? {
    let (cw, ch) = input.canvas
    let size = Thumbnail.fittedSize(width: Double(cw), height: Double(ch))
    if let drawing = input.drawing, !Thumbnail.isBlank(drawing.rgba) {
      return encode(drawing.rgba, drawing.width, drawing.height, size: size, opacity: 1)
    }
    let image = original(input.original, size: size)
    return encode(
      image.rgba, image.width, image.height, size: size, opacity: Thumbnail.guideOpacity)
  }

  /// 원본을 썸네일 크기로 줄여 캔버스 자리에 늘려 깐 것(캔버스가 원본 비율이라 늘려도 모양이 같다). 없거나 못 읽으면 비어 있다.
  private static func original(_ url: URL?, size: (width: Int, height: Int)) -> (
    rgba: [UInt8], width: Int, height: Int
  ) {
    let (w, h) = size
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    guard let url, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: max(w, h),
        ] as CFDictionary)
    else { return (bytes, w, h) }
    bytes.withUnsafeMutableBytes { buffer in
      guard
        let ctx = CGContext(
          data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return }
      ctx.interpolationQuality = .high
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    return (bytes, w, h)
  }

  private static func encode(
    _ rgba: [UInt8], _ width: Int, _ height: Int, size: (width: Int, height: Int),
    opacity: Double
  ) -> Data? {
    let out = Thumbnail.compose(
      rgba, width: width, height: height, crop: nil, opacity: opacity, into: size)
    return PNG.encode(rgba: out, width: size.width, height: size.height)
  }

  /// 저장된 레이어 PNG를 줄여 합친다 — 썸네일이 생기기 전에 저장한 문서를 갤러리에 처음 보일 때 한 번 쓴다.
  /// 화면 엔진(Metal)과 같은 순서·불투명도로 합친다.
  static func drawing(layers: [LayerInfo], in base: URL, canvas: (width: Int, height: Int))
    -> Drawing
  {
    let (cw, ch) = canvas
    let scale = Thumbnail.frameScale(width: cw, height: ch)
    let (w, h) = (Int((Double(cw) * scale).rounded()), Int((Double(ch) * scale).rounded()))
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    bytes.withUnsafeMutableBytes { buffer in
      guard
        let ctx = CGContext(
          data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return }
      ctx.interpolationQuality = .high
      for layer in layers where layer.isVisible {
        let url = base.appending(path: "layers/\(layer.id.uuidString).png")
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(
            source, 0,
            [
              kCGImageSourceCreateThumbnailFromImageAlways: true,
              kCGImageSourceThumbnailMaxPixelSize: max(w, h),
            ] as CFDictionary)
        else { continue }
        ctx.setAlpha(layer.opacity)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
      }
    }
    return Drawing(rgba: bytes, width: w, height: h)
  }
}
