import Foundation
import Testing
import simd

@testable import FolioCore

/// 명세 「가이드 그림체」의 어깨: 승모근은 목 옆에서 어깨 끝으로 완만하게 내려가고, 어깨세모근이 그 끝에서 둥글게 이어진다.
/// 내린 팔에서는 어깨 끝과 위팔 윤곽이 어깨선 위로 솟지 않는다. 팔을 들면 어깨가 따라 올라가는 것이 자연스러우므로, 든 팔은
/// 솟는지 대신 위팔 윗끝이 몸통 안으로 이어지는지(관절에 꽂은 인형 팔이 아닌지)를 본다.
@Suite("어깨")
struct ShoulderTests {
  static let heads: [Double] = [3, 5, 6.5, 8, 9]
  static let arms = LimbChain.all.filter { $0.kind == .arm }

  /// 어깨선(관절 중심) 위로 봐주는 여유: 팔 굵기(w × 굵기)의 작은 몫 — 어깨 관절 표시 원(반지름 0.084 w)보다 작다.
  static func allowance(_ s: Skeleton) -> Double { 0.08 * s.width * s.volume.girth }

  /// 가슴 좌표 — 몸을 기울인 자세에서도 「위」는 가슴의 위다.
  func chest(_ body: PosedBody, _ p: Vec3) -> Vec3 {
    body.rotation[.chest].transpose * (p - body.origin[.chest])
  }

  /// 위팔이 몸통 세로선에서 들린 각(도): 0 = 내린 팔, 90 = 수평, 180 = 머리 위.
  func elevation(_ body: PosedBody, _ chain: LimbChain) -> Double {
    let d = chest(body, body.joint(chain.bones[1])) - chest(body, body.joint(chain.bones[0]))
    return acos(min(max(-d.y / length(d), -1), 1)) * 180 / .pi
  }

  func upperArm(_ forms: BodyForms, _ chain: LimbChain) -> SurfaceGrid {
    forms.limbs.first { $0.chain == chain }!.shapes.surfaces[0]
  }

  /// 위팔 면에서 가장 높은 점이 그 어깨 관절보다 높은 정도. 윤곽은 면 위의 점이라 어느 쪽에서 봐도 이보다 높지 않다.
  func armRise(_ forms: BodyForms, _ chain: LimbChain) -> Double {
    let body = forms.body
    let grid = upperArm(forms, chain)
    let joint = chest(body, body.joint(chain.bones[0])).y
    return grid.xs.indices.map { chest(body, grid.point($0)).y }.max()! - joint
  }

  /// 승모근 선(목 옆 → 어깨 끝). 몸통 겉선 가운데 승모근만 몸통 윤곽 종류로 긋는다.
  func trapezius(_ forms: BodyForms, _ side: Side) -> DetailCurve {
    forms.torso.curves.first {
      $0.kind == .torso && chest(forms.body, $0.points.last!).x * side.sign > 0
    }!
  }

  @Test(arguments: ProportionSet.Build.allCases)
  func 설정화_A자에서_위팔_윤곽이_어깨선_위로_솟지_않는다(build: ProportionSet.Build) {
    for heads in Self.heads {
      for e in [0.0, 0.5, 1] {
        let forms = BodyForms(sheetBody(.defaults(heads: heads, build: build, exaggeration: e)))
        let limit = Self.allowance(forms.body.skeleton)
        for chain in Self.arms {
          let rise = armRise(forms, chain)
          #expect(rise <= limit, "\(heads)등신 과장 \(e) \(chain.side): \(rise) > \(limit)")
        }
      }
    }
  }

  @Test(arguments: ProportionSet.Build.allCases)
  func 장면에서_내린_팔은_어느_모션에서도_어깨선_위로_솟지_않는다(build: ProportionSet.Build) {
    var checked: Set<Motion> = []
    for heads in [3.0, 6.5, 9] {
      let skeleton = Skeleton(proportions: .defaults(heads: heads, build: build, exaggeration: 0.5))
      let limit = Self.allowance(skeleton)
      for motion in Motion.allCases {
        let body = skeleton.pose(motion)
        let pose = preset(motion)
        let forms = BodyForms(body, hands: pose.hands, toeBend: pose.toeBend)
        for chain in Self.arms where elevation(body, chain) <= 35 {
          checked.insert(motion)
          let rise = armRise(forms, chain)
          #expect(rise <= limit, "\(heads)등신 \(motion.label) \(chain.side): \(rise) > \(limit)")
        }
      }
    }
    #expect(checked.isSuperset(of: [.attention, .stand]))
  }

  @Test(arguments: ProportionSet.Build.allCases)
  func 승모근은_목_옆에서_어깨_끝으로_완만하게_내려가_어깨세모근과_만난다(build: ProportionSet.Build) {
    for heads in Self.heads {
      for e in [0.0, 0.5, 1] {
        let p = ProportionSet.defaults(heads: heads, build: build, exaggeration: e)
        let forms = BodyForms(sheetBody(p))
        let l = p.lines
        let s = forms.body.skeleton
        for side in Side.allCases {
          let trap = trapezius(forms, side).points
          let label = "\(heads)등신 과장 \(e) \(side)"
          // 목 쪽에서 어깨 끝까지 내려가기만 한다 — 중간에 솟는 데가 없다.
          for (a, b) in zip(trap, trap.dropFirst()) {
            #expect(b.y <= a.y + 1e-9, "\(label): 승모근이 다시 올라간다")
          }
          // 목이 어깨에 묻히지 않는다: 턱선과 어깨선 사이 가운데쯤 아래에서 승모근이 시작한다.
          #expect(trap.first!.y <= l.chin - 0.4 * (l.chin - l.shoulder), "\(label)")
          // 어깨 끝은 어깨선 근처, 위팔 윗끝(어깨세모근) 겉면 위다.
          let end = trap.last!
          #expect(end.y - l.shoulder <= Self.allowance(s), "\(label)")
          let grid = upperArm(forms, LimbChain(kind: .arm, side: side))
          let gap = grid.xs.indices.map { length(grid.point($0) - end) }.min()!
          #expect(gap <= 0.05 * s.width * s.volume.girth, "\(label): 어깨 끝이 팔에서 \(gap) 떨어졌다")
        }
      }
    }
  }

  @Test(arguments: ProportionSet.Build.allCases)
  func 든_팔은_위팔_윗끝이_몸통으로_이어지고_어깨가_따라_올라간다(build: ProportionSet.Build) {
    var checked: Set<Motion> = []
    for heads in [3.0, 6.5, 9] {
      let skeleton = Skeleton(proportions: .defaults(heads: heads, build: build, exaggeration: 0.5))
      for motion in Motion.allCases {
        let body = skeleton.pose(motion)
        let pose = preset(motion)
        let forms = BodyForms(body, hands: pose.hands, toeBend: pose.toeBend)
        for chain in Self.arms where elevation(body, chain) >= 110 {
          checked.insert(motion)
          let b = chain.bones
          let joint = chest(body, body.joint(b[0])).y
          let label = "\(heads)등신 \(motion.label) \(chain.side)"
          // 위팔 윗끝(닫힌 끝)이 관절 아래 몸통 쪽으로 내려가 있다.
          let length = simd.length(skeleton.rest[b[1]] - skeleton.rest[b[0]])
          let pole = chest(body, upperArm(forms, chain).centers[0]).y - joint
          #expect(pole <= -0.08 * length, "\(label): 위팔 윗끝 \(pole)")
          // 어깨 끝(승모근 끝)은 어깨 관절보다 올라간다.
          let tip = chest(body, trapezius(forms, chain.side).points.last!).y - joint
          #expect(tip > 0, "\(label): 어깨 끝 \(tip)")
        }
      }
    }
    #expect(checked.isSuperset(of: [.jump, .swordHigh, .overheadBlock]))
  }
}
