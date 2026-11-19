import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

@Suite("형식 (명세 「캔버스」 version 1)")
struct FormatTests {
  @Test func 세_칸이_선_이름_칸_뒤로_빈틈없이_이어진다() {
    #expect(Format.panels.map(\.view) == [.front, .side, .back])
    for (i, panel) in Format.panels.enumerated() {
      #expect(panel.left == Format.labelGutter + Double(i) * Format.panelWidth)
    }
    #expect(Format.labelGutter + 3 * Format.panelWidth == Double(Format.canvasWidth))
    #expect(Format.panels.map(\.centerX) == [1200, 3120, 5040])
  }

  @Test func 머리_끝과_발바닥의_y는_등신과_상관없이_고정이다() {
    for h in Format.headsOptions {
      #expect(abs(Format.heightToY(h, heads: h) - Format.headTopY) < 1e-9)
      #expect(Format.heightToY(0, heads: h) == Format.soleY)
    }
  }

  @Test func 등신은_3에서_9까지_0점5_단위() {
    #expect(Format.headsOptions == [3, 3.5, 4, 4.5, 5, 5.5, 6, 6.5, 7, 7.5, 8, 8.5, 9])
  }

  @Test func 추출_PNG는_칸_하나_크기와_명세의_파일_이름() {
    #expect(Format.panels.map(\.fileName) == ["front.png", "side.png", "back.png"])
    for panel in Format.panels {
      #expect(panel.rect.size == CGSize(width: 1920, height: 2400))
    }
  }
}

@Suite("기본 높이선")
struct ProportionTests {
  @Test func 칠등신은_명세_표의_값과_같다() {
    let l = HeightLines.defaults(heads: 7)
    #expect(abs(l.chin - 6) < 1e-9)
    #expect(abs(l.shoulder - 5.6) < 1e-9)
    #expect(abs(l.crotch - 3.5) < 1e-9)
    #expect(abs(l.knee - 1.75) < 1e-9)
    #expect(abs(l.guide.chest - 4.97) < 1e-9)
    #expect(abs(l.guide.waist - 4.235) < 1e-9)
  }

  @Test func 표에_있는_등신은_명세_표의_값이고_사이는_직선으로_잇는다() {
    let three = HeightLines.defaults(heads: 3)
    #expect(abs(three.shoulder - 1.85) < 1e-9)
    #expect(abs(three.crotch - 1.1) < 1e-9)
    #expect(abs(three.knee - 0.55) < 1e-9)
    let five = HeightLines.defaults(heads: 5)
    #expect(abs(five.shoulder - 3.7) < 1e-9)
    #expect(abs(five.crotch - 2.15) < 1e-9)
    let half = HeightLines.defaults(heads: 5.5)
    #expect(abs(half.crotch - (2.15 + 2.82) / 2) < 1e-9)
    #expect(abs(half.shoulder - (5.5 - 1.325)) < 1e-9)
  }

  @Test func 등신이_낮을수록_다리가_키에서_차지하는_몫이_작다() {
    let ratios = Format.headsOptions.map { HeightLines.defaults(heads: $0).crotch / $0 }
    for i in 1..<ratios.count { #expect(ratios[i] > ratios[i - 1]) }
  }

  @Test(arguments: Format.headsOptions)
  func 선이_위에서_아래_순서를_지킨다(heads: Double) {
    let heights = HeightLines.defaults(heads: heads).labeled.map(\.height)
    for i in 1..<heights.count { #expect(heights[i] < heights[i - 1]) }
  }

  @Test func 라벨_값은_명세_표와_같은_자릿수() {
    let l = HeightLines.defaults(heads: 7)
    #expect(formatHeight(l.guide.waist) == "4.235")
    #expect(formatHeight(l.guide.chest) == "4.97")
    #expect(formatHeight(7) == "7")
    #expect(formatHeight(1.875) == "1.875")
  }
}

@Suite("실루엣")
struct SilhouetteTests {
  @Test(arguments: Format.headsOptions)
  func 머리_끝과_발바닥에_닿고_칸_안에_든다(heads: Double) {
    let lines = HeightLines.defaults(heads: heads)
    let unit = Format.headPx(heads: heads)
    for panel in Format.panels {
      let b = bounds(of: silhouette(view: panel.view, lines: lines))
      #expect(abs(b.maxY - heads) < 1e-9)
      #expect(b.minY == 0)
      #expect(panel.centerX + b.minX * unit > panel.left + 40)
      #expect(panel.centerX + b.maxX * unit < panel.left + Format.panelWidth - 40)
    }
  }

  @Test(arguments: Format.headsOptions)
  func 손끝은_가랑이와_무릎_사이에_온다(heads: Double) {
    let lines = HeightLines.defaults(heads: heads)
    let limbs = Limbs(lines)
    let rad = Format.armAngleDegrees * .pi / 180
    let fingertip = lines.shoulder - cos(rad) * (limbs.reach + limbs.hand)
    #expect(fingertip < lines.crotch)
    #expect(fingertip > lines.knee)
  }

  @Test func 정면_팔은_명세의_각도로_벌어진다() {
    let arm = armLine(view: .front, lines: .defaults(heads: 7))
    #expect(abs(arm.shoulder.y - 5.6) < 1e-9)
    let deg = atan2(arm.wrist.x - arm.shoulder.x, arm.shoulder.y - arm.wrist.y) * 180 / .pi
    #expect(abs(deg - Format.armAngleDegrees) < 1e-9)
  }
}
