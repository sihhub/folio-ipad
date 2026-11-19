import CoreGraphics
import Foundation
import Testing
import simd

@testable import FolioCore

@Suite("설정화 기초선 세부 (명세 「가이드 그림체」: 머리·귀·손가락·발·관절 표시)")
struct SilhouetteDetailTests {
  private func strokes(_ view: PanelView, _ p: ProportionSet, _ kind: GuideStroke.Kind)
    -> [FigureStroke]
  {
    sheetFigure(view: view, proportions: p).filter { $0.kind == kind }
  }

  private func center(_ s: FigureStroke) -> FigurePoint {
    let n = Double(s.points.count)
    return FigurePoint(
      x: s.points.map(\.x).reduce(0, +) / n, y: s.points.map(\.y).reduce(0, +) / n)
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

  // MARK: 머리

  @Test(arguments: Format.headsOptions)
  func 머리_원과_턱선_얼굴_구성선이_있다(heads: Double) {
    let p = ProportionSet.defaults(heads: heads)
    let face = HeadAnatomy(heads: heads)
    let front = sheetFigure(view: .front, proportions: p)
    // 머리 원은 닫힌 선 하나, 머리 끝에 닿는다.
    let circles = front.filter { $0.kind == .head && $0.closed }
    #expect(circles.count == 1)
    #expect(abs(circles[0].points.map(\.y).max()! - heads) < 1e-9)
    // 턱선(얼굴 쐐기 윤곽)은 턱 높이(머리 끝 − 1)까지 내려온다.
    let jaw = front.filter { $0.kind == .head && !$0.closed }.flatMap(\.points)
    #expect(abs(jaw.map(\.y).min()! - (heads - 1)) < 0.01)
    // 눈높이선은 머리 가운데보다 낮다(애니메이션식 얼굴).
    let eyeLine = front.filter { $0.kind == .faceCross }.flatMap(\.points)
    #expect(eyeLine.contains { abs($0.y - (heads - face.eye)) < 1e-9 })
    #expect(face.eye > 0.5)
  }

  @Test(arguments: Format.headsOptions)
  func 귀는_눈높이와_코_높이_사이_머리_옆에_있다(heads: Double) {
    let p = ProportionSet.defaults(heads: heads)
    let face = HeadAnatomy(heads: heads)
    let (eye, nose) = (heads - face.eye, heads - face.nose)
    let radius = Skeleton(proportions: p).headRadius
    func ears(_ view: PanelView) -> [FigureStroke] {
      strokes(view, p, .headDetail).filter { s in
        s.closed && s.points.allSatisfy { $0.y >= nose - 1e-9 && $0.y <= eye + 1e-9 }
          && s.points.contains { abs($0.x) > radius * 0.85 }
      }
    }
    // 정면·뒤: 머리 양옆에 하나씩. 옆: 보이는 귀 하나, 얼굴 가운데보다 뒤(화면 오른쪽).
    for view in [PanelView.front, .back] {
      let pair = ears(view)
      #expect(pair.count == 2)
      #expect(pair.contains { center($0).x > 0 } && pair.contains { center($0).x < 0 })
    }
    let side = strokes(.side, p, .headDetail).filter { s in
      s.closed && s.points.allSatisfy { $0.y >= nose - 1e-9 && $0.y <= eye + 1e-9 }
        && s.points.allSatisfy { $0.x > 0 }
    }
    #expect(side.count == 1)
  }

  @Test(arguments: Format.headsOptions)
  func 데포르메일수록_눈높이가_내려가고_눈이_커진다(heads: Double) {
    let face = HeadAnatomy(heads: heads)
    #expect(face.eye > 0.5 && face.eye < face.nose && face.nose < face.mouth && face.mouth < 1)
    if heads >= 7 { #expect(face.eye == 0.56) }
    if heads > 3 {
      #expect(HeadAnatomy(heads: 3).eye > face.eye)
      #expect(HeadAnatomy(heads: 3).eyeHeight > face.eyeHeight)
    }
  }

  @Test(arguments: Format.headsOptions)
  func 머리카락_부피는_점선이고_머리_끝_위로_나간다(heads: Double) {
    let hair = strokes(.front, .defaults(heads: heads), .hair)
    #expect(!hair.isEmpty)
    #expect(hair.flatMap(\.points).map(\.y).max()! > heads)
    #expect(GuideInk.of(.hair).dashed)
  }

  // MARK: 손

  @Test(arguments: cases)
  func 손가락_마디마다_관절_표시가_있다_엄지_2마디_나머지_3마디(heads: Double, factor: Double) {
    let p = proportions(heads, factor)
    // 손 관절 원(손 선 종류의 작은 닫힌 원): 손 하나에 2 + 4 × 3 = 14개. 옆 칸은 먼 쪽 손이 가려진다.
    func knuckles(_ view: PanelView) -> Int {
      strokes(view, p, .hand).filter { $0.closed && $0.points.count == 20 }.count
    }
    #expect(knuckles(.front) == 28)
    #expect(knuckles(.back) == 28)
    #expect(knuckles(.side) == 14)
  }

  @Test(arguments: cases)
  func 정면_손은_엄지가_몸_바깥에_있고_손바닥이_앞을_본다(heads: Double, factor: Double) {
    let p = proportions(heads, factor)
    let body = sheetBody(p)
    let anatomy = HandAnatomy(body.skeleton.handSize)
    let wrist = body.joint(.leftHand)
    let frame = DetailFrame(
      origin: wrist, rotation: body.rotation[.leftHand], axes: HandSize.restAxes(.left))
    let pose = HandShape.open.pose
    // 손의 긴 축에 수직인 엄지 쪽 방향으로 재면 엄지 → 새끼 차례로 놓이고, 그 방향이 몸 바깥(+x)이다.
    let thumbSide = frame.direction(Vec3(0, 1, 0))
    #expect(thumbSide.x > 0.5)
    let offsets = Finger.allCases.map {
      dot(frame.point(anatomy.joints($0, pose: pose)[3]) - wrist, thumbSide)
    }
    #expect(zip(offsets, offsets.dropFirst()).allSatisfy { $0 > $1 })
    // 손바닥이 앞(+z)을 본다.
    #expect(frame.direction(Vec3(0, 0, 1)).z > 0.99)
  }

  @Test(arguments: Format.headsOptions)
  func 손_크기는_손목에서_가운뎃손가락_끝까지다(heads: Double) {
    let p = ProportionSet.defaults(heads: heads)
    let body = sheetBody(p)
    let shapes = handDetail(
      wrist: body.joint(.leftHand), rotation: body.rotation[.leftHand], side: .left,
      size: body.skeleton.handSize, pose: HandShape.open.pose)
    // 가운뎃손가락 면의 막힌 끝(마지막 줄)이 마네킹의 손끝이다.
    let middle = shapes.surfaces[1 + Finger.middle.rawValue]
    let tip = middle.points[middle.points.count - 1][0]
    #expect(simd_distance(tip, body.handTip(.left)) < 1e-9)
    #expect(abs(simd_distance(body.handTip(.left), body.joint(.leftHand)) - p.hand) < 1e-9)
  }

  // MARK: 발

  @Test(arguments: cases)
  func 발은_바닥에_닿고_발가락_선이_있다(heads: Double, factor: Double) {
    let p = proportions(heads, factor)
    for view in PanelView.allCases {
      let foot = strokes(view, p, .foot)
      #expect(foot.flatMap(\.points).map(\.y).min()! == 0)
    }
    // 정면: 발가락 관절선·사이 선이 발 덩어리 윤곽 말고도 더 있다.
    #expect(strokes(.front, p, .foot).count > 4)
  }

  @Test(arguments: Format.headsOptions)
  func 옆_발은_뒤꿈치와_발볼이_바닥에_닿는다(heads: Double) {
    let p = ProportionSet.defaults(heads: heads)
    let s = Skeleton(proportions: p)
    let points = strokes(.side, p, .foot).flatMap(\.points)
    let heelX = -s.heel[.left]!.z
    let ballX = -(s.heel[.left]!.z + 0.7 * p.foot)
    let floor = points.filter { $0.y < 0.004 * heads }
    #expect(floor.contains { abs($0.x - heelX) < 0.3 * p.foot })
    #expect(floor.contains { abs($0.x - ballX) < 0.1 * p.foot })
  }

  // MARK: 관절 표시

  @Test(arguments: cases)
  func 관절_표시는_어깨_팔꿈치_손목_고관절_무릎_발목에_있다(heads: Double, factor: Double) {
    let p = proportions(heads, factor)
    let body = sheetBody(p)
    let joints = strokes(.front, p, .joint).map(center)
    #expect(joints.count == 12)
    for chain in LimbChain.all {
      for bone in chain.bones {
        let j = PanelView.front.flat(body.joint(bone))
        #expect(joints.contains { hypot($0.x - j.x, $0.y - j.y) < 1e-6 })
      }
    }
    // 옆 칸은 보이는 쪽(캐릭터 왼쪽) 팔다리에만.
    #expect(strokes(.side, p, .joint).count == 6)
  }
}
