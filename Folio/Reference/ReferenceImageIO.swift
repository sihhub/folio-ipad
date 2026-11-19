import CoreGraphics
import FolioCore
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 참고 그림 파일 읽고 쓰기. 큰 사진도 통째로 풀지 않고 ImageIO로 줄여 읽는다. 메인 스레드에 묶지 않는다.
nonisolated enum ReferenceImageIO {
  struct Info: Sendable {
    /// 방향(EXIF)을 바로 세운 크기.
    var width: Int
    var height: Int
    /// 원본 파일 확장자(형식에서).
    var fileExtension: String
  }

  static func info(_ data: Data) -> Info? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      CGImageSourceGetCount(source) > 0,
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let w = properties[kCGImagePropertyPixelWidth] as? Int,
      let h = properties[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0
    else { return nil }
    // 5~8은 90° 돌린 방향이라 가로·세로가 바뀐다.
    let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
    let turned = (5...8).contains(orientation)
    let type = CGImageSourceGetType(source).flatMap { UTType($0 as String) }
    let ext = type?.preferredFilenameExtension ?? "jpg"
    return Info(width: turned ? h : w, height: turned ? w : h, fileExtension: ext)
  }

  /// 긴 변을 `maxPixel`에 맞춰(그보다 작으면 그대로) 방향을 바로 세운 그림.
  static func image(_ source: CGImageSource, maxPixel: Int) -> CGImage? {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: maxPixel,
      kCGImageSourceShouldCacheImmediately: true,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
  }

  static func image(data: Data, maxPixel: Int) -> CGImage? {
    CGImageSourceCreateWithData(data as CFData, nil).flatMap { image($0, maxPixel: maxPixel) }
  }

  static func image(url: URL, maxPixel: Int) -> CGImage? {
    CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { image($0, maxPixel: maxPixel) }
  }

  static func jpeg(_ image: CGImage, quality: Double = 0.88) -> Data? {
    encode(image, type: .jpeg, options: [kCGImageDestinationLossyCompressionQuality: quality])
  }

  static func png(_ image: CGImage) -> Data? { encode(image, type: .png, options: [:]) }

  private static func encode(_ image: CGImage, type: UTType, options: [CFString: Any]) -> Data? {
    let data = NSMutableData()
    guard
      let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(dest, image, options as CFDictionary)
    return CGImageDestinationFinalize(dest) ? data as Data : nil
  }

  /// 투명한 곳이 있을 수 있는 그림인지 — JPEG로 다시 쓰면 투명이 검게 메워진다.
  static func hasAlpha(_ image: CGImage) -> Bool {
    switch image.alphaInfo {
    case .none, .noneSkipFirst, .noneSkipLast: false
    default: true
    }
  }

  /// 갤러리 카드용(긴 변 600). 투명한 곳은 캔버스 종이처럼 흰색으로 메운다.
  static func thumbnail(_ data: Data) -> Data? {
    guard let image = image(data: data, maxPixel: Thumbnail.longSide) else { return nil }
    return jpeg(onPaper(image), quality: 0.82)
  }

  private static func onPaper(_ image: CGImage) -> CGImage {
    guard hasAlpha(image) else { return image }
    let (w, h) = (image.width, image.height)
    guard
      let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return image }
    ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    return ctx.makeImage() ?? image
  }

  /// 밑깔림 그림: 참고 그림을 캔버스 비율로 덮게 놓고(`ReferenceFrame`) 잘라, 긴 변 2560으로 줄인다.
  /// 참고 구도와 같은 자리에 놓아야 선이 그림에 맞는다. 투명이 있으면 PNG, 아니면 JPEG.
  static func underlay(from url: URL, canvas: (width: Int, height: Int)) -> (
    data: Data, fileExtension: String
  )? {
    let (w, h) = ReferenceUnderlay.pixelSize(canvas: canvas)
    // 덮게 놓으면 넘치는 쪽이 있어 긴 변을 조금 넉넉히 읽는다.
    guard let image = image(url: url, maxPixel: max(w, h) * 2) else { return nil }
    let frame = ReferenceFrame(
      aspect: Double(image.width) / Double(image.height), canvas: CGSize(width: w, height: h))
    let alpha = hasAlpha(image)
    guard
      let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: alpha
          ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    ctx.interpolationQuality = .high
    // `frame.rect`는 위가 0인 캔버스 좌표라 CoreGraphics(아래가 0)로 뒤집어 놓는다.
    let r = frame.rect
    ctx.draw(
      image, in: CGRect(x: r.minX, y: Double(h) - r.maxY, width: r.width, height: r.height))
    guard let cropped = ctx.makeImage() else { return nil }
    if alpha { return png(cropped).map { ($0, "png") } }
    return jpeg(cropped).map { ($0, "jpg") }
  }
}
