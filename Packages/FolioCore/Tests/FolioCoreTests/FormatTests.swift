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

@Suite("설정화 기초선")
struct SilhouetteTests {
  @Test(arguments: Format.headsOptions)
  func 머리_끝과_발바닥에_닿고_칸_안에_든다(heads: Double) {
    let unit = Format.headPx(heads: heads)
    let figures = sheetFigures(proportions: .defaults(heads: heads))
    for panel in Format.panels {
      let strokes = figures[panel.view]!
      let body = bounds(of: strokes)
      #expect(abs(body.maxY - heads) < 1e-9)
      #expect(body.minY == 0)
      // 머리카락 부피(점선)까지 칸 안에 든다.
      let all = bounds(of: strokes, includingHair: true)
      #expect(panel.centerX + all.minX * unit > panel.left + 40)
      #expect(panel.centerX + all.maxX * unit < panel.left + Format.panelWidth - 40)
      #expect(all.maxY > heads)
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

  @Test(arguments: [3.0, 7, 9])
  func 그린_A자_자세의_손목은_명세의_팔_줄_위에_있다(heads: Double) {
    // 설정화 몸은 3D 뼈대를 A자로 세운 것이다 — 손목 관절이 팔 줄(명세의 30°)과 같은 자리여야 기초선과 약속이 맞는다.
    let p = ProportionSet.defaults(heads: heads)
    let body = sheetBody(p)
    for (side, sign) in [(Side.left, 1.0), (.right, -1.0)] {
      let wrist = body.joint(LimbChain(kind: .arm, side: side).bones[2])
      let arm = armLine(view: .front, proportions: p)
      #expect(abs(wrist.x - sign * arm.wrist.x) < 1e-9)
      #expect(abs(wrist.y - arm.wrist.y) < 1e-9)
      #expect(abs(wrist.z) < 1e-9)
    }
  }
}

@Suite("설정화 기초선 — 고친 비율 (명세 3단계)")
struct SilhouetteProportionTests {
  private func edited(_ heads: Double, factor: Double) -> ProportionSet {
    var p = ProportionSet.defaults(heads: heads)
    for m in [ProportionSet.Measure.shoulderWidth, .hipWidth, .armReach, .hand, .foot] {
      p.set(m, to: p[m] * factor)
    }
    return p
  }

  /// 관절 표시 원의 가운데(칸 좌표).
  private func jointCenters(_ view: PanelView, _ p: ProportionSet) -> [FigurePoint] {
    sheetFigure(view: view, proportions: p).filter { $0.kind == .joint }.map { s in
      let n = Double(s.points.count)
      return FigurePoint(
        x: s.points.map(\.x).reduce(0, +) / n, y: s.points.map(\.y).reduce(0, +) / n)
    }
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
    let body = sheetBody(p)
    let arm = armLine(view: .front, proportions: p)
    // 손의 긴 축은 가운뎃손가락을 지나므로 그 끝이 팔 줄의 연장선 위, 손목에서 손 크기만큼이다.
    let tip = body.handTip(.left)
    #expect(abs(hypot(tip.x - arm.shoulder.x, tip.y - arm.shoulder.y) - (p.armReach + 0.9)) < 1e-9)
    // 그린 손(손 선)이 그 끝까지 닿는다.
    let hand = sheetFigure(view: .front, proportions: p).filter { $0.kind == .hand }
      .flatMap(\.points)
    #expect(hand.contains { hypot($0.x - tip.x, $0.y - tip.y) < 0.02 })
  }

  @Test(arguments: [3.0, 5, 7, 9])
  func 옆_칸의_발은_발_크기를_따른다(heads: Double) {
    var p = ProportionSet.defaults(heads: heads)
    p.set(.foot, to: p.foot * 1.4)
    let skeleton = Skeleton(proportions: p)
    let foot = sheetFigure(view: .side, proportions: p).filter { $0.kind == .foot }
      .flatMap(\.points)
    // 옆 칸은 앞이 화면 왼쪽: 뒤꿈치가 오른쪽 끝, 엄지발가락 끝이 왼쪽 끝이고 그 사이가 발 크기다.
    let heel = -skeleton.heel[.left]!.z
    let toe = -skeleton.toeSole[.left]!.z
    #expect(abs(foot.map(\.x).max()! - heel) < 0.01 * p.foot)
    #expect(abs(foot.map(\.x).min()! - toe) < 0.01 * p.foot)
  }

  @Test(arguments: [3.0, 5, 7, 9])
  func 어깨와_골반_폭을_고치면_관절과_윤곽이_함께_옮겨_간다(heads: Double) {
    let base = ProportionSet.defaults(heads: heads)
    var p = base
    p.set(.shoulderWidth, to: base.shoulderWidth * 1.3)
    p.set(.hipWidth, to: base.hipWidth * 1.4)
    let joints = jointCenters(.front, p)
    for x in [p.shoulderWidth / 2, -p.shoulderWidth / 2] {
      #expect(joints.contains { abs($0.x - x) < 1e-6 && abs($0.y - p.shoulder) < 1e-6 })
    }
    for x in [p.hipWidth / 2, -p.hipWidth / 2] {
      #expect(joints.contains { abs($0.x - x) < 1e-6 && abs($0.y - p.crotch) < 1e-6 })
    }
    // 팔다리 윤곽이 넓어진 만큼 바깥으로 간다.
    let width = { (q: ProportionSet) in
      bounds(of: sheetFigure(view: .front, proportions: q).filter { $0.kind == .limb }).width
    }
    #expect(width(p) > width(base))
  }

  @Test(arguments: Format.headsOptions)
  func 폭과_팔다리를_범위_끝까지_고쳐도_머리_끝과_발바닥에_닿는다(heads: Double) {
    for factor in [0.5, 1.5] {
      let p = edited(heads, factor: factor)
      for view in PanelView.allCases {
        let strokes = sheetFigure(view: view, proportions: p)
        let b = bounds(of: strokes)
        #expect(abs(b.maxY - heads) < 1e-9)
        #expect(b.minY == 0)
        #expect(strokes.allSatisfy { $0.points.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
      }
    }
  }

  @Test(arguments: Format.headsOptions)
  func 기본_비율에서는_관절이_옮겨_가지_않는다(heads: Double) {
    // 기본값에서는 옮겨 갈 거리가 정확히 0이라 몸통 덩어리가 등신의 폭 비율 그대로다.
    let p = ProportionSet.defaults(heads: heads)
    let shift = JointShift(p)
    #expect(shift.shoulder == 0 && shift.hip == 0)
    let arm = armLine(view: .front, proportions: p)
    #expect(Double(arm.shoulder.x) == 0.75 * widthScale(heads))
  }
}
