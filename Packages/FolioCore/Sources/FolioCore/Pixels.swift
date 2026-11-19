import CoreGraphics

/// RGBA(4바이트/픽셀, 위에서 아래 행 순서)에서 `rect` 영역을 잘라 낸다. `rect`는 정수 px이어야 한다.
public func cropRGBA(_ bytes: [UInt8], width: Int, rect: CGRect) -> [UInt8] {
  let x0 = Int(rect.minX)
  let y0 = Int(rect.minY)
  let w = Int(rect.width)
  let h = Int(rect.height)
  var out = [UInt8](repeating: 0, count: w * h * 4)
  for row in 0..<h {
    let src = ((y0 + row) * width + x0) * 4
    out.replaceSubrange(row * w * 4..<(row + 1) * w * 4, with: bytes[src..<src + w * 4])
  }
  return out
}

/// 가져온 이미지(RGBA)를 브러시 끝 알파로 바꾼다.
/// 투명한 곳이 있는 이미지는 알파를 그대로 쓰고, 불투명한 이미지는 어두운 곳을 칠하는 곳으로 본다(흰 종이에 그린 끝 모양).
public func tipAlpha(fromRGBA rgba: [UInt8]) -> [UInt8] {
  let count = rgba.count / 4
  let hasTransparency = (0..<count).contains { rgba[$0 * 4 + 3] < 250 }
  return (0..<count).map { i in
    if hasTransparency { return rgba[i * 4 + 3] }
    let r = Double(rgba[i * 4])
    let g = Double(rgba[i * 4 + 1])
    let b = Double(rgba[i * 4 + 2])
    return UInt8((255 - (0.2126 * r + 0.7152 * g + 0.0722 * b)).rounded())
  }
}
