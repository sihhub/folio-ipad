import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated enum PNG {
  /// 미리 곱한 RGBA(위에서 아래 행 순서)를 PNG로. PNG는 곱하지 않은 알파로 저장된다.
  static func encode(rgba: [UInt8], width: Int, height: Int) -> Data? {
    guard let image = cgImage(rgba: rgba, width: width, height: height) else { return nil }
    let data = NSMutableData()
    guard
      let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(dest, image, nil)
    return CGImageDestinationFinalize(dest) ? data as Data : nil
  }

  static func cgImage(rgba: [UInt8], width: Int, height: Int) -> CGImage? {
    guard let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }

  static func decode(_ data: Data) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
  }

  /// 이미지를 정사각형 `size`에 맞춰(비율 유지, 가운데) RGBA로 그린다.
  static func rgba(of image: CGImage, fittingSquare size: Int) -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: size * size * 4)
    bytes.withUnsafeMutableBytes { buffer in
      guard
        let ctx = CGContext(
          data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8,
          bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return }
      let scale = min(Double(size) / Double(image.width), Double(size) / Double(image.height))
      let w = Double(image.width) * scale
      let h = Double(image.height) * scale
      ctx.interpolationQuality = .high
      ctx.draw(
        image, in: CGRect(x: (Double(size) - w) / 2, y: (Double(size) - h) / 2, width: w, height: h)
      )
    }
    return bytes
  }
}
