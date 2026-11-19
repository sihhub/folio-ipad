import CoreGraphics
import Foundation
import simd

/// 자세 잡은 마네킹을 카메라로 투영해 구도 가이드 획으로 만든다. 몸은 설정화와 같은 작화 밑그림 덩어리(`BodyForms`)다.
struct MannequinDrawing {
  let body: PosedBody
  let support: PosePreset.Support
  let camera: SceneCamera
  let clip: CGRect
  /// 모션의 손 모양·발가락 젖힘(`PosePreset`). 적지 않은 손은 느슨히 굽힌 손, 발가락은 펴 둔다.
  var hands: [Side: HandShape] = [:]
  var toeBend: [Side: Double] = [:]
  /// 미리 만든 몸 덩어리(`BodyFormsCache`). 없으면 여기서 만든다.
  var forms: BodyForms? = nil

  var drawing: ConstructionDrawing {
    ConstructionDrawing(
      forms: forms ?? BodyForms(body, hands: hands, toeBend: toeBend), view: .perspective(camera))
  }

  var strokes: [GuideStroke] {
    let lines = drawing.lines
    // 뒤쪽 선을 먼저 내보내 앞쪽 선이 그 위에 그려지게 한다.
    let ordered = lines.filter(\.isBehind) + lines.filter { !$0.isBehind }
    return ordered.flatMap(project) + actionLineStrokes
  }

  func project(_ line: GuideLine) -> [GuideStroke] {
    camera.strokes(
      line.points, closed: line.closed, kind: line.kind, isBehind: line.isBehind, clip: clip)
  }

  var visibility: LimbVisibility { LimbVisibility(body: body, view: .perspective(camera)) }

  func isFarSide(_ chain: LimbChain) -> Bool { visibility.isFarSide(chain) }

  func isBehind(_ point: Vec3, in chain: LimbChain) -> Bool {
    visibility.isBehind(point, in: chain)
  }

  /// 줄기 하나(팔다리 면·관절·손·발)의 획.
  func chainStrokes(_ chain: LimbChain) -> [GuideStroke] {
    let d = drawing
    guard let shapes = d.forms.limbs.first(where: { $0.chain == chain })?.shapes else { return [] }
    return d.draw(shapes, default: .limb) { d.isBehind($0, in: chain) }.flatMap(project)
  }

  // MARK: 행동선

  /// 머리 → 목 → 가슴 → 골반 → 디딤발을 지나는 곡선. 3D에서 이어 투영해야 원근과 함께 매끈하다.
  var actionLineStrokes: [GuideStroke] {
    let foot: Vec3
    switch support {
    case .left: foot = body.joint(.leftFoot)
    case .right: foot = body.joint(.rightFoot)
    case .both: foot = (body.joint(.leftFoot) + body.joint(.rightFoot)) / 2
    }
    let keys = [
      body.headCenter, body.joint(.neck), body.joint(.chest), body.joint(.hips), foot,
    ]
    return camera.strokes(catmullRom(keys, samples: 12), kind: .actionLine, clip: clip)
  }
}

/// 구심(centripetal) Catmull–Rom — 점 간격이 고르지 않아도(목~가슴은 짧고 골반~발은 길다) 고리가 생기지 않는다.
func catmullRom(_ keys: [Vec3], samples: Int) -> [Vec3] {
  guard keys.count >= 2 else { return keys }
  let points = [keys[0] * 2 - keys[1]] + keys + [keys[keys.count - 1] * 2 - keys[keys.count - 2]]
  func knot(_ t: Double, _ a: Vec3, _ b: Vec3) -> Double { t + max(sqrt(length(b - a)), 1e-6) }
  var result: [Vec3] = []
  for i in 1..<(points.count - 2) {
    let (p0, p1, p2, p3) = (points[i - 1], points[i], points[i + 1], points[i + 2])
    let t0 = 0.0
    let t1 = knot(t0, p0, p1)
    let t2 = knot(t1, p1, p2)
    let t3 = knot(t2, p2, p3)
    for s in 0..<samples {
      let t = t1 + (t2 - t1) * Double(s) / Double(samples)
      let a1 = p0 * ((t1 - t) / (t1 - t0)) + p1 * ((t - t0) / (t1 - t0))
      let a2 = p1 * ((t2 - t) / (t2 - t1)) + p2 * ((t - t1) / (t2 - t1))
      let a3 = p2 * ((t3 - t) / (t3 - t2)) + p3 * ((t - t2) / (t3 - t2))
      let b1 = a1 * ((t2 - t) / (t2 - t0)) + a2 * ((t - t0) / (t2 - t0))
      let b2 = a2 * ((t3 - t) / (t3 - t1)) + a3 * ((t - t1) / (t3 - t1))
      result.append(b1 * ((t2 - t) / (t2 - t1)) + b2 * ((t - t1) / (t2 - t1)))
    }
  }
  result.append(keys[keys.count - 1])
  return result
}
