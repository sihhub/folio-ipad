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

  /// 한 채널(1바이트/픽셀, 위에서 아래 행 순서)을 회색 PNG로 — 그림 레이어의 펜슬 자리(명세 9단계). 비어 있는 곳이 많아 작게 눌린다.
  static func encodeGray(_ gray: [UInt8], width: Int, height: Int) -> Data? {
    guard gray.count == width * height, let provider = CGDataProvider(data: Data(gray) as CFData),
      let image = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider,
        decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    else { return nil }
    let data = NSMutableData()
    guard
      let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(dest, image, nil)
    return CGImageDestinationFinalize(dest) ? data as Data : nil
  }

  /// 그림을 그 크기 그대로 미리 곱한 RGBA로 푼다. 크기가 `width`×`height`가 아니면 nil.
  static func rgba(_ data: Data, width: Int, height: Int) -> [UInt8]? {
    guard let image = decode(data), image.width == width, image.height == height else { return nil }
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let ctx = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    return drawn ? bytes : nil
  }

  /// 회색 PNG를 한 채널로 푼다. 크기가 `width`×`height`가 아니면 nil.
  static func gray(_ data: Data, width: Int, height: Int) -> [UInt8]? {
    guard let image = decode(data), image.width == width, image.height == height else { return nil }
    var bytes = [UInt8](repeating: 0, count: width * height)
    let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let ctx = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
          bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return false }
      ctx.interpolationQuality = .none
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    return drawn ? bytes : nil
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
