import CoreGraphics
import Testing

@testable import FolioCore

@Suite("썸네일")
struct ThumbnailTests {
  @Test func 긴_변을_600에_맞추고_작은_것은_키우지_않는다() {
    #expect(Thumbnail.fittedSize(width: 3840, height: 2160) == (600, 338))
    #expect(Thumbnail.fittedSize(width: 2160, height: 3840) == (338, 600))
    #expect(Thumbnail.fittedSize(width: 3840, height: 1608) == (600, 251))
    #expect(Thumbnail.fittedSize(width: 1920, height: 2400) == (480, 600))
    #expect(Thumbnail.fittedSize(width: 300, height: 200) == (300, 200))
    #expect(Thumbnail.frameScale(width: 3840, height: 2880) == 600.0 / 3840)
  }

  @Test func 칠한_픽셀이_없으면_빈_그림이다() {
    var rgba = [UInt8](repeating: 0, count: 40 * 20 * 4)
    #expect(Thumbnail.isBlank(rgba))
    rgba[(10 * 40 + 20) * 4 + 3] = 40
    #expect(!Thumbnail.isBlank(rgba))
  }

  @Test func 종이_위에_얹는다() {
    let (w, h) = (40, 20)
    // 왼쪽 절반만 불투명한 검정.
    var rgba = [UInt8](repeating: 0, count: w * h * 4)
    for y in 0..<h {
      for x in 0..<(w / 2) { rgba[(y * w + x) * 4 + 3] = 255 }
    }
    let blank = Thumbnail.compose(
      [UInt8](repeating: 0, count: w * h * 4), width: w, height: h, into: (10, 5))
    #expect(blank.allSatisfy { $0 == 255 })

    let full = Thumbnail.compose(rgba, width: w, height: h, into: (w, h))
    #expect(Array(full[0..<4]) == [0, 0, 0, 255])
    #expect(Array(full[(w - 1) * 4..<w * 4]) == [255, 255, 255, 255])

    // 오른쪽 절반만 잘라 내면 종이뿐이다.
    let cropped = Thumbnail.compose(
      rgba, width: w, height: h, crop: CGRect(x: 20, y: 0, width: 20, height: 20), into: (20, 20))
    #expect(cropped.allSatisfy { $0 == 255 })

    // 옅게 깔면 검정이 종이와 섞인다.
    let faint = Thumbnail.compose(
      rgba, width: w, height: h, opacity: Thumbnail.guideOpacity, into: (w, h))
    let gray = Int(faint[0])
    #expect(abs(gray - Int((1 - Thumbnail.guideOpacity) * 255)) <= 2)
    #expect(faint[3] == 255)
  }
}
