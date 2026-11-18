import CoreGraphics
import Testing

@testable import SketchCore

@Suite("픽셀")
struct PixelsTests {
  @Test func 영역을_정확히_잘라_낸다() {
    // 4×3 이미지, 픽셀마다 R = x, G = y.
    var bytes: [UInt8] = []
    for y in 0..<3 { for x in 0..<4 { bytes += [UInt8(x), UInt8(y), 0, 255] } }
    let out = cropRGBA(bytes, width: 4, rect: CGRect(x: 1, y: 1, width: 2, height: 2))
    #expect(out == [1, 1, 0, 255, 2, 1, 0, 255, 1, 2, 0, 255, 2, 2, 0, 255])
  }

  @Test func 잘라_낸_크기는_영역_크기와_같다() {
    let bytes = [UInt8](repeating: 7, count: 6 * 2 * 4)
    let out = cropRGBA(bytes, width: 6, rect: CGRect(x: 2, y: 0, width: 3, height: 2))
    #expect(out.count == 3 * 2 * 4)
  }

  @Test func 투명한_이미지는_알파를_쓰고_불투명한_이미지는_어두운_곳을_쓴다() {
    let transparent: [UInt8] = [255, 255, 255, 0, 0, 0, 0, 128]
    #expect(tipAlpha(fromRGBA: transparent) == [0, 128])
    let opaque: [UInt8] = [255, 255, 255, 255, 0, 0, 0, 255]
    #expect(tipAlpha(fromRGBA: opaque) == [0, 255])
  }
}
