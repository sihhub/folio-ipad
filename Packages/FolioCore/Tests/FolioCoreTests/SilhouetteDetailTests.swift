import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

@Suite("실루엣 세부 (명세 0단계: 귀·손가락·발가락·관절 표시)")
struct SilhouetteDetailTests {
  private func shapes(_ view: PanelView, _ p: ProportionSet) -> [FigureShape] {
    silhouette(view: view, proportions: p)
  }

  private func polygons(_ view: PanelView, _ p: ProportionSet) -> [[FigurePoint]] {
    shapes(view, p).compactMap {
      if case .polygon(let points) = $0 { return points }
      return nil
    }
  }

  private func joints(_ view: PanelView, _ p: ProportionSet) -> [FigurePoint] {
    shapes(view, p).compactMap {
      if case .joint(let c, _) = $0 { return c }
      return nil
    }
  }

  private func distance(_ a: FigurePoint, _ b: FigurePoint) -> Double {
    hypot(a.x - b.x, a.y - b.y)
  }

  /// 범위 끝까지 고친 비율도 같이 본다 — 기본값에서만 맞는 모양이면 고친 캐릭터에서 어색해진다.
  private static let cases: [(Double, Double)] = Format.headsOptions.flatMap { h in
    [(h, 1.0), (h, 0.5), (h, 1.5)]
  }

  private func proportions(_ heads: Double, _ factor: Double) -> ProportionSet {
    var p = ProportionSet.defaults(heads: heads)
    for m in [ProportionSet.Measure.shoulderWidth, .hipWidth, .armReach, .hand, .foot] {
      p.set(m, to: p[m] * factor)
    }
    return p
  }

  // MARK: 귀

  @Test(arguments: Format.headsOptions)
  func 귀는_눈높이와_코_높이_사이에_있다(heads: Double) {
    let p = ProportionSet.defaults(heads: heads)
    let face = HeadAnatomy(heads: heads)
    let (eye, nose) = (heads - face.eye, heads - face.nose)
    // 정면·뒤: 머리 다음의 귀 두 개(몸, 팔 둘 뒤).
    for view in [PanelView.front, .back] {
      let ears = polygons(view, p)[3...4]
      for ear in ears {
        #expect(ear.allSatisfy { $0.y >= nose - 1e-12 && $0.y <= eye + 1e-12 })
        #expect(abs(ear.map(\.y).max()! - eye) < 1e-12)
        #expect(abs(ear.map(\.y).min()! - nose) < 1e-12)
      }
      // 귀는 머리 옆선(반폭 0.4) 밖으로 나온다.
      #expect(ears.first!.map(\.x).max()! > 0.4)
      #expect(ears.last!.map(\.x).min()! < -0.4)
    }
    // 옆: 머리 안쪽, 머리 가운데보다 뒤(화면 오른쪽, 턱 뒤쪽).
    let side = SheetEar(heads: heads).side(heads: heads)
    #expect(side.outline.allSatisfy { $0.y >= nose - 1e-12 && $0.y <= eye + 1e-12 })
    #expect(side.outline.allSatisfy { $0.x > 0.06 })
    #expect(
      side.outline.allSatisfy { hypot(($0.x - 0.06) / 0.46, ($0.y - (heads - 0.5)) / 0.5) < 1 })
  }

  @Test(arguments: Format.headsOptions)
  func 데포르메일수록_눈높이가_아래로_내려간다(heads: Double) {
    let face = HeadAnatomy(heads: heads)
    #expect(face.eye >= 0.5 && face.eye < face.nose && face.nose < face.mouth && face.mouth < 1)
    if heads >= 7 { #expect(face.eye == 0.5) }
    if heads > 3 { #expect(HeadAnatomy(heads: 3).eye > face.eye) }
  }

  // MARK: 손

  @Test(arguments: cases)
  func 손가락_끝이_손바닥보다_손목에서_멀다(heads: Double, factor: Double) {
    let p = proportions(heads, factor)
    for view in PanelView.allCases {
      let hand = SheetHand(view: view, proportions: p)
      let wrist = armLine(view: view, proportions: p).wrist
      for finger in Finger.allCases {
        let j = hand.joints(finger)
        // 마디가 손목에서 차례로 멀어진다 — 손가락이 손바닥 안으로 접혀 들어가지 않는다.
        for k in 1..<4 { #expect(distance(j[k], wrist) > distance(j[k - 1], wrist)) }
      }
      // 손바닥 끝(손가락 밑동 가운데 가장 먼 것)보다 모든 손가락 끝이 멀다.
      let fingers = [Finger.index, .middle, .ring, .little]
      let palm = fingers.map { distance(hand.joints($0)[0], wrist) }.max()!
      for finger in fingers { #expect(distance(hand.tip(finger), wrist) > palm) }
      // 정면·뒤에서는 가운뎃손가락이 가장 길다(옆에서는 손가락이 겹쳐 기울어 보인다).
      if view != .side {
        let tips = Finger.allCases.map { distance(hand.tip($0), wrist) }
        #expect(tips.max() == tips[Finger.middle.rawValue])
      }
    }
  }

  @Test(arguments: cases)
  func 정면_손은_엄지가_몸_바깥에_있고_손가락이_차례로_놓인다(heads: Double, factor: Double) {
    let p = proportions(heads, factor)
    for view in [PanelView.front, .back] {
      let hand = SheetHand(view: view, proportions: p)
      // 칸 오른쪽 팔에서 엄지 쪽 = 손 축을 반시계로 돌린 방향(몸 바깥·위).
      let t = hand.axes.t
      let order = Finger.allCases.map { finger in
        let tip = hand.tip(finger)
        return (tip.x - hand.origin.x) * t.x + (tip.y - hand.origin.y) * t.y
      }
      for i in 1..<order.count { #expect(order[i] < order[i - 1]) }
      #expect(t.x > 0)
    }
  }

  @Test(arguments: Format.headsOptions)
  func 마디마다_관절_표시가_있다_엄지_2마디_나머지_3마디(heads: Double) {
    let p = ProportionSet.defaults(heads: heads)
    let hand = SheetHand(view: .front, proportions: p)
    let marks = joints(.front, p)
    for finger in Finger.allCases {
      let j = hand.joints(finger)
      let expected = finger == .thumb ? [1, 2] : [0, 1, 2]
      for k in expected {
        #expect(marks.contains { distance($0, j[k]) < 1e-12 })
        // 칸 왼쪽 손에도 거울상으로 있다.
        #expect(marks.contains { distance($0, FigurePoint(x: -j[k].x, y: j[k].y)) < 1e-12 })
      }
    }
    #expect(hand.knuckles(Finger.allCases).count == 2 + 4 * 3)
  }

  @Test(arguments: Format.headsOptions)
  func 손_크기는_손목에서_가운뎃손가락_끝까지다(heads: Double) {
    var p = ProportionSet.defaults(heads: heads)
    p.set(.hand, to: p.hand * 1.3)
    let hand = SheetHand(view: .front, proportions: p)
    let wrist = armLine(view: .front, proportions: p).wrist
    #expect(abs(distance(hand.tip(.middle), wrist) - p.hand) < 1e-12)
  }

  // MARK: 발

  @Test(arguments: cases)
  func 정면_발가락은_엄지발가락이_가장_크고_안쪽이다(heads: Double, factor: Double) {
    let p = proportions(heads, factor)
    let foot = FootAnatomy(length: p.foot, heads: heads)
    let toes = foot.toes
    #expect(toes.count == 5)
    #expect(toes.dropFirst().allSatisfy { $0.width < toes[0].width })
    // 엄지발가락이 가장 안쪽(가운데 선 쪽), 새끼발가락이 가장 바깥.
    for i in 1..<toes.count { #expect(toes[i].center > toes[i - 1].center) }
    // 엄지발가락이 가장 길고, 밑동 줄은 새끼 쪽으로 갈수록 뒤로 물러난다.
    for i in 1..<toes.count {
      #expect(toes[i].tip < toes[i - 1].tip)
      #expect(toes[i].joint < toes[i - 1].joint)
    }
    // 정면 칸의 발가락 선은 모두 발바닥과 발목 사이, 가운데 선 오른쪽에 있다.
    let details = shapes(.front, p).compactMap { shape -> [FigurePoint]? in
      if case .detail(let points, _) = shape { return points }
      return nil
    }
    let ankle = p.knee * 0.16
    let low = details.filter { $0.allSatisfy { $0.y < ankle } }
    #expect(low.count >= 2 * 7)
    #expect(low.allSatisfy { $0.allSatisfy { $0.y >= 0 } })
  }

  @Test(arguments: Format.headsOptions)
  func 옆_발은_뒤꿈치와_발볼이_바닥에_닿고_발등이_발목에서_내려온다(heads: Double) {
    let p = ProportionSet.defaults(heads: heads)
    let foot = SideFoot(p)
    let outline = foot.outline(ankleFront: -0.14 * widthScale(heads))
    let ground = outline.filter { $0.y == 0 }.map(\.x)
    // 발볼(밑동 줄 아래)과 뒤꿈치 아래가 모두 바닥이다.
    #expect(ground.contains { abs($0 - foot.x(0.8)) < 1e-12 })
    #expect(ground.contains { abs($0 - foot.x(0.16)) < 1e-12 })
    // 그 사이 아치는 떠 있다.
    #expect(outline.contains { $0.y > 0 && abs($0.x - foot.x(0.48)) < 1e-12 })
    // 발등은 발목에서 발가락 밑동까지 낮아진다.
    let instep = outline.prefix(2).map(\.y)
    #expect(instep[0] < foot.ankle && instep[1] < instep[0])
  }

  // MARK: 관절 표시

  @Test(arguments: cases)
  func 정면_관절_표시는_어깨_팔꿈치_손목_고관절_무릎_발목에_있다(heads: Double, factor: Double) {
    let p = proportions(heads, factor)
    let marks = joints(.front, p)
    let arm = armLine(view: .front, proportions: p)
    let elbow = FigurePoint(
      x: arm.shoulder.x + (arm.wrist.x - arm.shoulder.x) * Limbs.upperArmShare,
      y: arm.shoulder.y + (arm.wrist.y - arm.shoulder.y) * Limbs.upperArmShare)
    let hip = FigurePoint(x: p.hipWidth / 2, y: p.crotch)
    for point in [arm.shoulder, elbow, arm.wrist, hip] {
      #expect(marks.contains { distance($0, point) < 1e-12 })
      #expect(marks.contains { distance($0, FigurePoint(x: -point.x, y: point.y)) < 1e-12 })
    }
    #expect(marks.contains { abs($0.y - p.knee) < 1e-12 && $0.x > 0 })
    #expect(marks.contains { abs($0.y - p.knee * 0.16) < 1e-12 && $0.x > 0 })
    // 다리 관절 표시는 다리 안(가운데 선 오른쪽)에 있다.
    #expect(marks.filter { $0.y <= p.crotch && $0.x > 0 }.count >= 3)
  }

  @Test(arguments: Format.headsOptions)
  func 옆_칸은_보이는_쪽_팔다리에만_관절_표시가_있다(heads: Double) {
    let p = ProportionSet.defaults(heads: heads)
    let marks = joints(.side, p)
    // 어깨·팔꿈치·손목·고관절·무릎·발목 하나씩 + 엄지 2 + 검지 3.
    #expect(marks.count == 6 + 2 + 3)
  }

  @Test(arguments: cases)
  func 세부를_더해도_머리_끝과_발바닥에_닿고_뒤집히지_않는다(heads: Double, factor: Double) {
    let p = proportions(heads, factor)
    for view in PanelView.allCases {
      let b = bounds(of: shapes(view, p))
      #expect(abs(b.maxY - heads) < 1e-9)
      #expect(b.minY == 0)
      for shape in shapes(view, p) {
        switch shape {
        case .polygon(let points), .detail(let points, _):
          #expect(points.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        case .joint(let c, let r):
          #expect(c.x.isFinite && c.y.isFinite && r > 0)
        case .ellipse: break
        }
      }
    }
  }
}
