import CoreGraphics
import Foundation
import simd

/// 자세 잡은 마네킹을 카메라로 투영해 구도 가이드 획으로 만든다.
struct MannequinDrawing {
  let body: PosedBody
  let support: PosePreset.Support
  let camera: SceneCamera
  let clip: CGRect

  var strokes: [GuideStroke] {
    let limbs = LimbChain.all.flatMap { limbStrokes($0) + jointStrokes($0) }
    // 뒤쪽 선을 먼저 내보내 앞쪽 선이 그 위에 그려지게 한다.
    let ordered = limbs.filter(\.isBehind) + torsoStrokes + limbs.filter { !$0.isBehind }
    return ordered + neckStrokes + headStrokes + faceCrossStrokes + actionLineStrokes
  }

  // MARK: 뒤쪽 판정

  // 몸 뒤쪽 판정: 줄기마다 뿌리 관절(어깨·고관절)이 반대쪽 뿌리에 비해 카메라 반대편으로 20° 넘게 돌아가 있으면
  // 먼 쪽 줄기로 본다. 먼 쪽 줄기 가운데서도 몸통 뼈(팔은 가슴, 다리는 골반)보다 카메라에서 먼 마디만 뒤쪽으로 둔다 —
  // 먼 쪽 팔이라도 앞으로 뻗으면 몸통 앞으로 나와 보이기 때문이다. 정면·뒤에서는 양쪽이 같은 깊이라 아무것도 뒤로 가지 않는다.
  private static let farSide = sin(20.0 * Double.pi / 180)

  func isFarSide(_ chain: LimbChain) -> Bool {
    let opposite = LimbChain(kind: chain.kind, side: chain.side == .left ? .right : .left)
    let root = body.joint(chain.bones[0])
    let other = body.joint(opposite.bones[0])
    let outward = horizontal(root - other)
    let toCamera = horizontal(camera.eye - (root + other) / 2)
    guard length(outward) > 1e-9, length(toCamera) > 1e-9 else { return false }
    return dot(normalize(outward), normalize(toCamera)) < -Self.farSide
  }

  func isBehind(_ point: Vec3, in chain: LimbChain) -> Bool {
    isFarSide(chain) && camera.depth(point) > camera.depth(body.joint(chain.core))
  }

  // MARK: 팔다리

  /// 마디의 양 끝: 뼈 시작 → 다음 뼈 시작, 손은 손목 → 손끝, 발은 뒤꿈치 → 발끝.
  private func segments(_ chain: LimbChain) -> [(bone: Bone, from: Vec3, to: Vec3)] {
    let b = chain.bones
    let side = chain.side
    let last =
      chain.kind == .arm
      ? (b[2], body.joint(b[2]), body.handTip(side)) : (b[2], body.heelCenter(side), body.toe(side))
    return [
      (b[0], body.joint(b[0]), body.joint(b[1])), (b[1], body.joint(b[1]), body.joint(b[2])), last,
    ]
  }

  func limbStrokes(_ chain: LimbChain) -> [GuideStroke] {
    segments(chain).flatMap { s in
      cylinder(
        s.from, s.to, radii: body.skeleton.radii(s.bone),
        isBehind: isBehind((s.from + s.to) / 2, in: chain))
    }
  }

  func jointStrokes(_ chain: LimbChain) -> [GuideStroke] {
    chain.bones.flatMap { bone in
      let center = body.joint(bone)
      let ring = sphereOutline(
        center: center, radius: body.skeleton.jointRadius(bone), eye: camera.eye, count: 24)
      return camera.strokes(
        ring, closed: true, kind: .joint, isBehind: isBehind(center, in: chain), clip: clip)
    }
  }

  /// 원통의 양옆 윤곽선. 축과 시선에 모두 수직인 방향으로 반지름만큼 벌린 두 선이다.
  private func cylinder(_ a: Vec3, _ b: Vec3, radii: (Double, Double), isBehind: Bool)
    -> [GuideStroke]
  {
    let axis = b - a
    guard length(axis) > 1e-9 else { return [] }
    func side(_ p: Vec3) -> Vec3 {
      let c = cross(axis, p - camera.eye)
      let n = length(c)
      return n > 1e-9 ? c / n : perpendiculars(normalize(axis)).0
    }
    let (sa, sb) = (side(a), side(b))
    return [1.0, -1.0].flatMap { s in
      camera.strokes(
        [a + sa * (radii.0 * s), b + sb * (radii.1 * s)], kind: .limb, isBehind: isBehind,
        clip: clip)
    }
  }

  var neckStrokes: [GuideStroke] {
    cylinder(
      body.joint(.neck), body.joint(.head), radii: body.skeleton.radii(.neck), isBehind: false)
  }

  // MARK: 몸통

  /// 가슴·골반 상자. 모서리는 붙은 두 면이 모두 카메라 반대쪽을 볼 때만 가려진다(볼록한 상자라서).
  var torsoStrokes: [GuideStroke] {
    var visible: [GuideStroke] = []
    var hidden: [GuideStroke] = []
    for block in body.skeleton.blocks {
      let corners = [(block.bottom, block.bottomHalf), (block.top, block.topHalf)].flatMap {
        y, half in
        [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { sx, sz in
          body.attached(Vec3(sx * half.x, y, sz * half.z), to: block.bone)
        }
      }
      let center = corners.reduce(Vec3(0, 0, 0), +) / Double(corners.count)
      let faces = [
        [0, 1, 2, 3], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7],
      ]
      let facing = faces.map { face -> Bool in
        let p = face.map { corners[$0] }
        let faceCenter = p.reduce(Vec3(0, 0, 0), +) / 4
        var normal = cross(p[1] - p[0], p[3] - p[0])
        if dot(normal, faceCenter - center) < 0 { normal = -normal }
        return dot(normal, camera.eye - faceCenter) > 0
      }
      let edges =
        [(0, 1), (1, 2), (2, 3), (3, 0), (4, 5), (5, 6), (6, 7), (7, 4)]
        + (0..<4).map { ($0, $0 + 4) }
      for (a, b) in edges {
        let touching = faces.indices.filter { faces[$0].contains(a) && faces[$0].contains(b) }
        let shown = touching.contains { facing[$0] }
        let stroke = camera.strokes(
          [corners[a], corners[b]], kind: .torso, isBehind: !shown, clip: clip)
        if shown { visible += stroke } else { hidden += stroke }
      }
    }
    return hidden + visible
  }

  // MARK: 머리

  var headStrokes: [GuideStroke] {
    let outline = sphereOutline(
      center: body.headCenter, radius: body.skeleton.headRadius, eye: camera.eye,
      count: headOutlineCount)
    return camera.strokes(outline, closed: true, kind: .head, clip: clip)
  }

  /// 얼굴 쪽 반구에 그은 세로 중심선(이마~턱)과 가로 중심선(눈높이). 카메라에서 안 보이는 쪽은 뒤쪽으로 나눈다.
  var faceCrossStrokes: [GuideStroke] {
    let c = body.headCenter
    let r = body.skeleton.headRadius
    let turn = body.rotation[.head]
    let toEye = camera.eye - c
    let arcs: [(Double) -> Vec3] = [
      { c + turn * Vec3(0, sin($0), cos($0)) * r },
      { c + turn * Vec3(sin($0), 0, cos($0)) * r },
    ]
    // 구 위의 점은 중심에서 그 점으로 가는 방향과 카메라 방향의 내적이 r²보다 클 때만 보인다.
    func visibility(_ p: Vec3) -> Double { dot(p - c, toEye) - r * r }
    var strokes: [GuideStroke] = []
    for arc in arcs {
      let steps = 32
      let angles = (0...steps).map { -Double.pi / 2 + Double.pi * Double($0) / Double(steps) }
      var run: [Vec3] = [arc(angles[0])]
      var shown = visibility(run[0]) > 0
      for i in 1...steps {
        let p = arc(angles[i])
        let v = visibility(p)
        if (v > 0) != shown {
          let before = visibility(arc(angles[i - 1]))
          let t = before / (before - v)
          let crossing = arc(angles[i - 1] + (angles[i] - angles[i - 1]) * t)
          run.append(crossing)
          strokes += camera.strokes(run, kind: .faceCross, isBehind: !shown, clip: clip)
          run = [crossing]
          shown.toggle()
        }
        run.append(p)
      }
      strokes += camera.strokes(run, kind: .faceCross, isBehind: !shown, clip: clip)
    }
    return strokes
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

private func horizontal(_ v: Vec3) -> Vec3 { Vec3(v.x, 0, v.z) }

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
