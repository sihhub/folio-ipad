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
    #expect(Thumbnail.sheetScale == 0.25)
    #expect(Thumbnail.frameScale(width: 3840, height: 2880) == 600.0 / 3840)
  }

  @Test func 설정화는_그린_칸만_담고_빈_설정화는_정면_칸을_담는다() {
    let front = Format.panels[0].rect
    #expect(Thumbnail.sheetRect(painted: [false, false, false]) == front)
    #expect(Thumbnail.sheetRect(painted: [true, false, false]) == front)
    #expect(Thumbnail.sheetPanels(painted: [false, true, true]) == 1...2)
    // 사이 칸을 건너뛰지 않는다 — 그림의 자리가 어긋나 보이지 않게.
    #expect(Thumbnail.sheetPanels(painted: [true, false, true]) == 0...2)
    #expect(
      Thumbnail.sheetRect(painted: [true, true, true])
        == CGRect(x: 240, y: 0, width: 5760, height: 2400))
  }

  @Test func 칠한_칸을_줄인_그림에서_찾는다() {
    let (w, h) = (1500, 600)
    var rgba = [UInt8](repeating: 0, count: w * h * 4)
    #expect(Thumbnail.paintedPanels(rgba: rgba, width: w, height: h) == [false, false, false])
    #expect(Thumbnail.isBlank(rgba))
    // 옆 칸(캔버스 x 2160–4080 → 540–1020) 가운데 한 점.
    rgba[(300 * w + 800) * 4 + 3] = 40
    #expect(Thumbnail.paintedPanels(rgba: rgba, width: w, height: h) == [false, true, false])
    // 선 이름 칸(x 0–60)의 점은 칸으로 치지 않는다.
    rgba[(10 * w + 20) * 4 + 3] = 255
    #expect(Thumbnail.paintedPanels(rgba: rgba, width: w, height: h) == [false, true, false])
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
