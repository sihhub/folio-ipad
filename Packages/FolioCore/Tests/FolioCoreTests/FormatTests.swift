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
    let unit = Format.headPx(heads: heads)
    for panel in Format.panels {
      let b = bounds(of: silhouette(view: panel.view, proportions: .defaults(heads: heads)))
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
    let arm = armLine(view: .front, proportions: .defaults(heads: 7))
    #expect(abs(arm.shoulder.y - 5.6) < 1e-9)
    let deg = atan2(arm.wrist.x - arm.shoulder.x, arm.shoulder.y - arm.wrist.y) * 180 / .pi
    #expect(abs(deg - Format.armAngleDegrees) < 1e-9)
  }
}

@Suite("실루엣 — 고친 비율 (명세 3단계)")
struct SilhouetteProportionTests {
  private func polygons(_ view: PanelView, _ p: ProportionSet) -> [[FigurePoint]] {
    silhouette(view: view, proportions: p).compactMap {
      if case .polygon(let points) = $0 { return points }
      return nil
    }
  }

  private func edited(_ heads: Double, factor: Double) -> ProportionSet {
    var p = ProportionSet.defaults(heads: heads)
    for m in [ProportionSet.Measure.shoulderWidth, .hipWidth, .armReach, .hand, .foot] {
      p.set(m, to: p[m] * factor)
    }
    return p
  }

  @Test func 팔은_어깨_폭의_절반에서_팔_길이만큼_명세의_각도로_뻗는다() {
    var p = ProportionSet.defaults(heads: 6)
    p.set(.shoulderWidth, to: 1.7)
    p.set(.armReach, to: 1.9)
    p.set(.shoulder, to: 4.5)
    let arm = armLine(view: .front, proportions: p)
    #expect(arm.shoulder.x == 0.85 && arm.shoulder.y == 4.5)
    let dx = arm.wrist.x - arm.shoulder.x
    let dy = arm.shoulder.y - arm.wrist.y
    #expect(abs((dx * dx + dy * dy).squareRoot() - 1.9) < 1e-12)
    #expect(abs(atan2(dx, dy) * 180 / .pi - Format.armAngleDegrees) < 1e-9)
    // 뒤 칸은 정면과 같은 자리, 옆 칸은 폭과 상관없다.
    #expect(armLine(view: .back, proportions: p) == arm)
    #expect(armLine(view: .side, proportions: p).shoulder.x == 0.04)
  }

  @Test func 손끝은_손목에서_손_크기만큼_더_간다() {
    var p = ProportionSet.defaults(heads: 7)
    p.set(.hand, to: 0.9)
    let arm = armLine(view: .front, proportions: p)
    // 손의 긴 축은 가운뎃손가락을 지나므로 그 끝이 팔 줄의 연장선 위, 손목에서 손 크기만큼이다.
    let tip = SheetHand(view: .front, proportions: p).tip(.middle)
    let length = hypot(tip.x - arm.shoulder.x, tip.y - arm.shoulder.y)
    #expect(abs(length - (p.armReach + 0.9)) < 1e-12)
    // 그 점이 팔 윤곽(팔과 손을 한 줄로 이은 다각형)에 들어 있다.
    #expect(polygons(.front, p)[1].contains { hypot($0.x - tip.x, $0.y - tip.y) < 1e-12 })
  }

  @Test(arguments: [3.0, 5, 7, 9])
  func 옆_칸의_발은_발_크기를_따른다(heads: Double) {
    var p = ProportionSet.defaults(heads: heads)
    p.set(.foot, to: p.foot * 1.4)
    let w = widthScale(heads)
    let ankle = p.knee * 0.16
    let foot = polygons(.side, p)[0].filter { $0.y < ankle }
    // 발끝은 뒤꿈치(0.24 × 폭 비율)에서 발 크기만큼 앞(화면 왼쪽)이다.
    #expect(abs(foot.map(\.x).min()! - (0.24 * w - p.foot)) < 1e-12)
    #expect(abs(foot.map(\.x).max()! - 0.24 * w) < 1e-12)
  }

  @Test(arguments: [3.0, 5, 7, 9])
  func 어깨와_골반_폭을_고치면_윤곽이_관절과_함께_옮겨_간다(heads: Double) {
    let base = ProportionSet.defaults(heads: heads)
    var p = base
    p.set(.shoulderWidth, to: base.shoulderWidth * 1.3)
    p.set(.hipWidth, to: base.hipWidth * 1.4)
    let (before, after) = (polygons(.front, base)[0], polygons(.front, p)[0])
    let shoulderMove = (p.shoulderWidth - base.shoulderWidth) / 2
    let hipMove = (p.hipWidth - base.hipWidth) / 2
    // 2: 어깨 위(승모근), 8: 허벅지 바깥, 0: 목(그대로).
    #expect(abs(after[2].x - before[2].x - shoulderMove) < 1e-12)
    #expect(abs(after[8].x - before[8].x - hipMove) < 1e-12)
    #expect(after[0] == before[0])
    #expect(zip(before, after).allSatisfy { $0.y == $1.y })
  }

  @Test(arguments: Format.headsOptions)
  func 폭과_팔다리를_범위_끝까지_고쳐도_몸이_뒤집히지_않고_머리_끝과_발바닥에_닿는다(heads: Double) {
    for factor in [0.5, 1.5] {
      let p = edited(heads, factor: factor)
      let body = polygons(.front, p)[0]
      // 오른쪽 절반(가운데 점 앞)은 모두 가운데 선 오른쪽에 있다 — 좁은 골반에서도 다리가 엇갈리지 않는다.
      let half = body.count / 2
      #expect(body[..<half].allSatisfy { $0.x > 0 })
      for view in PanelView.allCases {
        let b = bounds(of: silhouette(view: view, proportions: p))
        #expect(abs(b.maxY - heads) < 1e-9)
        #expect(b.minY == 0)
      }
    }
  }

  @Test(arguments: Format.headsOptions)
  func 기본_비율의_실루엣은_높이선_기본값으로_그린_것과_같다(heads: Double) {
    // 기본값에서는 옮겨 갈 거리가 정확히 0이라 고치기 전과 점 하나하나가 같아야 한다.
    let p = ProportionSet.defaults(heads: heads)
    let shift = JointShift(p)
    #expect(shift.shoulder == 0 && shift.hip == 0 && shift.hipRatio == 1)
    let arm = armLine(view: .front, proportions: p)
    let expected = 0.75 * widthScale(heads)
    #expect(Double(arm.shoulder.x) == expected)
  }
}
