import CoreGraphics
import Foundation

/// 갤러리 카드에 쓰는 작은 그림(명세 「서재와 책」 썸네일). 문서를 저장할 때 같이 쓰고, 갤러리는 이 파일만 읽는다 —
/// 레이어 PNG(장면 한 장이 수십 MB)를 열지 않고 갤러리가 바로 뜨게.
public enum Thumbnail {
  public static let fileName = "thumbnail.png"
  public static let longSide = 600
  /// 그림이 없을 때 깔 가이드의 진하기 — 빈 카드임을 알아보게 옅게.
  public static let guideOpacity = 0.35
  /// 캔버스 종이와 같은 색.
  public static let paper: (r: Double, g: Double, b: Double) = (1, 1, 1)

  /// 설정화는 칸 높이(2400)를 긴 변 600에 맞춘 배율로 줄여 그린다 — 정면 칸 하나만 담아도 600이 되게.
  public static let sheetScale = Double(longSide) / Double(Format.canvasHeight)

  /// 장면·세계관은 캔버스 긴 변을 600에 맞춘다.
  public static func frameScale(width: Int, height: Int) -> Double {
    Double(longSide) / Double(max(width, height, 1))
  }

  /// 긴 변을 600에 맞춘 크기. 그보다 작은 것은 키우지 않는다.
  public static func fittedSize(width: Double, height: Double) -> (width: Int, height: Int) {
    let scale = min(1, Double(longSide) / max(width, height, 1))
    return (max(1, Int((width * scale).rounded())), max(1, Int((height * scale).rounded())))
  }

  /// 설정화에서 담을 칸: 그린 칸 가운데 첫 칸부터 마지막 칸까지(사이 칸 포함). 아무것도 그리지 않았으면 정면 칸.
  /// 쓰지 않은 칸까지 담으면 카드가 빈 종이로 납작해지고, 칸을 건너뛰면 그림의 자리가 어긋나 보인다.
  public static func sheetPanels(painted: [Bool]) -> ClosedRange<Int> {
    let used = painted.indices.filter { painted[$0] && $0 < Format.panels.count }
    guard let first = used.first, let last = used.last else { return 0...0 }
    return first...last
  }

  /// `sheetPanels`의 영역(캔버스 px). 위아래는 칸 전체다.
  public static func sheetRect(painted: [Bool]) -> CGRect {
    let range = sheetPanels(painted: painted)
    let left = Format.panels[range.lowerBound].left
    let right = Format.panels[range.upperBound].left + Format.panelWidth
    return CGRect(x: left, y: 0, width: right - left, height: Double(Format.canvasHeight))
  }

  /// 설정화 전체를 줄여 그린 RGBA(미리 곱한 알파)에서 칸마다 칠한 픽셀이 있는지. 선 이름 칸은 보지 않는다.
  public static func paintedPanels(rgba: [UInt8], width: Int, height: Int) -> [Bool] {
    let scale = Double(width) / Double(Format.canvasWidth)
    return Format.panels.map { panel in
      let x0 = max(0, Int((panel.left * scale).rounded()))
      let x1 = min(width, Int(((panel.left + Format.panelWidth) * scale).rounded()))
      guard x0 < x1, rgba.count >= width * height * 4 else { return false }
      for y in 0..<height {
        var i = (y * width + x0) * 4 + 3
        for _ in x0..<x1 {
          if rgba[i] != 0 { return true }
          i += 4
        }
      }
      return false
    }
  }

  /// 칠한 픽셀이 하나도 없는지.
  public static func isBlank(_ rgba: [UInt8]) -> Bool {
    stride(from: 3, to: rgba.count, by: 4).allSatisfy { rgba[$0] == 0 }
  }

  /// `rgba`(미리 곱한 알파)의 `crop` 영역(그 그림의 px)을 종이 위에 `opacity`로 얹어 `size` 크기의 불투명 RGBA로 만든다.
  public static func compose(
    _ rgba: [UInt8], width: Int, height: Int, crop: CGRect? = nil, opacity: Double = 1,
    into size: (width: Int, height: Int)
  ) -> [UInt8] {
    let (w, h) = (size.width, size.height)
    var out = [UInt8](repeating: 0, count: w * h * 4)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let info = CGImageAlphaInfo.premultipliedLast.rawValue
    out.withUnsafeMutableBytes { buffer in
      guard
        let ctx = CGContext(
          data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: space, bitmapInfo: info)
      else { return }
      ctx.setFillColor(CGColor(srgbRed: paper.r, green: paper.g, blue: paper.b, alpha: 1))
      ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
      guard rgba.count >= width * height * 4,
        let provider = CGDataProvider(data: Data(rgba) as CFData),
        let image = CGImage(
          width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
          bytesPerRow: width * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: info),
          provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
        let source = crop == nil ? image : image.cropping(to: crop!.integral)
      else { return }
      ctx.interpolationQuality = .high
      ctx.setAlpha(opacity)
      ctx.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    return out
  }
}
