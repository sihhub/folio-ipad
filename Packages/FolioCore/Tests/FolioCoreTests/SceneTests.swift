import CoreGraphics
import Foundation
import Testing
import simd

@testable import FolioCore

private let headsSamples: [Double] = [3, 5, 7, 9]

private func strokes(_ guide: SceneGuide, _ kinds: [GuideStroke.Kind]) -> [GuideStroke] {
  guide.strokes.filter { kinds.contains($0.kind) }
}

private func points(_ guide: SceneGuide, _ kinds: [GuideStroke.Kind]) -> [CGPoint] {
  strokes(guide, kinds).flatMap(\.points)
}

func canvas(_ aspect: FrameAspect) -> CGSize {
  let (w, h) = aspect.canvasSize
  return CGSize(width: w, height: h)
}

/// sceneGuide와 같은 순서로 몸·카메라를 만든다 — 계산 쪽 값을 직접 재려고.
func scene(_ settings: SceneSettings, heads: Double) -> (PosedBody, SceneCamera) {
  let proportions = ProportionSet.defaults(heads: heads)
  let body = Skeleton(proportions: proportions).pose(settings.motion)
  let state = settings.resolvedCamera(proportions: proportions)
  return (body, SceneCamera(state, size: canvas(settings.aspect)))
}

private func headTopY(_ body: PosedBody, _ camera: SceneCamera) -> Double {
  sphereOutline(
    center: body.headCenter, radius: body.skeleton.headRadius, eye: camera.eye,
    count: headOutlineCount
  ).map { camera.project($0)!.y }.min()!
}

@Suite("장면 마네킹 뼈대 (명세 4단계)")
struct SceneSkeletonTests {
  @Test func 쉬는_자세의_관절이_높이선과_명세_폭에_놓인다() {
    for heads in headsSamples {
      let l = HeightLines.defaults(heads: heads)
      let w = widthScale(heads)
      let rest = Skeleton(proportions: .defaults(heads: heads)).posed([:])
      let (ls, rs) = (rest.joint(.leftUpperArm), rest.joint(.rightUpperArm))
      let (lh, rh) = (rest.joint(.leftUpperLeg), rest.joint(.rightUpperLeg))
      #expect(abs(ls.y - l.shoulder) < 1e-12 && abs(rs.y - l.shoulder) < 1e-12)
      #expect(abs(ls.x - rs.x - 1.5 * w) < 1e-12)
      #expect(abs(lh.y - l.crotch) < 1e-12)
      #expect(abs(lh.x - rh.x - 0.7 * w) < 1e-12)
      #expect(abs(rest.joint(.leftLowerLeg).y - l.knee) < 1e-12)
      #expect(abs(rest.headTop.y - heads) < 1e-12)
      #expect(abs(rest.lowestSole(.left)) < 1e-12)
      // 어깨~손목은 설정화 실루엣의 팔 길이와 같다.
      #expect(abs(distance(ls, rest.joint(.leftHand)) - Limbs(l).reach) < 1e-12)
    }
  }

  @Test func 어깨_폭과_골반_폭은_따로_줄_수_있다() {
    var p = ProportionSet.defaults(heads: 6)
    p.set(.shoulderWidth, to: 2)
    p.set(.hipWidth, to: 0.9)
    let rest = Skeleton(proportions: p).posed([:])
    #expect(abs(distance(rest.joint(.leftUpperArm), rest.joint(.rightUpperArm)) - 2) < 1e-12)
    #expect(abs(distance(rest.joint(.leftUpperLeg), rest.joint(.rightUpperLeg)) - 0.9) < 1e-12)
  }

  @Test(arguments: Motion.allCases)
  func 모든_모션에서_뼈_길이가_쉬는_자세와_같다(motion: Motion) {
    func lengths(_ b: PosedBody) -> [Double] {
      let bones = Bone.allCases.compactMap { bone in
        bone.parent.map { distance(b.joint(bone), b.joint($0)) }
      }
      let tips = Side.allCases.flatMap { side in
        [
          distance(b.handTip(side), b.joint(LimbChain(kind: .arm, side: side).bones[2])),
          distance(b.toe(side), b.joint(LimbChain(kind: .leg, side: side).bones[2])),
        ]
      }
      return bones + tips + [distance(b.headTop, b.joint(.head))]
    }
    for heads in headsSamples {
      let skeleton = Skeleton(proportions: .defaults(heads: heads))
      for yaw in [0.0, 37, 210] {
        let posed = lengths(skeleton.pose(motion).turned(yaw: yaw))
        for (a, b) in zip(lengths(skeleton.posed([:])), posed) {
          #expect(abs(a - b) < 1e-9)
        }
      }
    }
  }

  @Test(arguments: Motion.allCases)
  func 디딤발은_바닥에_닿고_점프만_뜬다(motion: Motion) {
    for heads in headsSamples {
      let l = HeightLines.defaults(heads: heads)
      let body = Skeleton(proportions: .defaults(heads: heads)).pose(motion)
      let (left, right) = (body.lowestSole(.left), body.lowestSole(.right))
      switch motion {
      case .jump:
        #expect(min(left, right) > 0.25 * l.crotch)
      case .run:
        #expect(abs(right) < 1e-9)
        #expect(left > 0.3 * l.knee)
      case .stand, .walk, .jumpReady, .sit, .swing, .lookBack, .point:
        // 무릎 굽힘을 이분 탐색으로 맞추므로 두 발 모두 사실상 정확히 0이다.
        #expect(abs(left) < 1e-6 && abs(right) < 1e-6)
      }
      // 몸 어느 관절도 바닥을 뚫지 않는다.
      for bone in Bone.allCases { #expect(body.joint(bone).y > 0) }
      for side in Side.allCases { #expect(body.handTip(side).y > 0) }
    }
  }

  @Test func 앉기는_엉덩이가_무릎_높이쯤에_있다() {
    for heads in headsSamples {
      let l = HeightLines.defaults(heads: heads)
      let body = Skeleton(proportions: .defaults(heads: heads)).pose(.sit)
      let hip = body.joint(.leftUpperLeg)
      let knee = body.joint(.leftLowerLeg)
      // 허벅지가 수평에 가깝고(보이지 않는 의자), 엉덩이는 서 있을 때보다 확실히 낮다.
      #expect(abs(hip.y - knee.y) < 0.15 * (l.crotch - l.knee))
      #expect(hip.y < l.crotch * 0.75)
    }
  }

  @Test func 방향_90도는_화면_왼쪽을_본다() {
    let skeleton = Skeleton(proportions: .defaults(heads: 7))
    let front = skeleton.pose(.stand).turned(yaw: 0)
    let side = skeleton.pose(.stand).turned(yaw: 90)
    let face = { (b: PosedBody) in b.rotation[.head] * Vec3(0, 0, 1) }
    #expect(face(front).z > 0.99)  // 카메라(+z)를 본다
    #expect(face(side).x < -0.99)  // 화면 왼쪽(−x)을 본다
  }

  @Test func 돌아보기는_몸은_돌아서고_얼굴은_방향을_본다() {
    let body = Skeleton(proportions: .defaults(heads: 7)).pose(.lookBack).turned(yaw: 0)
    #expect((body.rotation[.head] * Vec3(0, 0, 1)).z > 0.95)
    #expect((body.rotation[.hips] * Vec3(0, 0, 1)).z < -0.3)
  }
}

@Suite("장면 카메라 — 빠른 구도 (명세 「빠른 구도 규칙」)")
struct SceneCameraTests {
  @Test func 렌즈는_세로_화각_60_35_15도다() {
    for aspect in FrameAspect.allCases {
      let h = canvas(aspect).height
      // 카메라 값이 없으면 표준 렌즈다.
      let (_, standard) = scene(SceneSettings(aspect: aspect), heads: 7)
      #expect(abs(atan(h / 2 / standard.focal) * 2 * 180 / .pi - 35) < 1e-9)
      for (lens, degrees) in [(Lens.wide, 60.0), (.standard, 35), (.telephoto, 15)] {
        var settings = SceneSettings(aspect: aspect)
        settings.camera = settings.quickCamera(lens: lens, proportions: .defaults(heads: 7))
        let (_, camera) = scene(settings, heads: 7)
        #expect(abs(atan(h / 2 / camera.focal) * 2 * 180 / .pi - degrees) < 1e-9)
      }
    }
  }

  // 계산 값: 크기를 이분 탐색으로 맞추므로 투영한 점이 목표에 1e-6(프레임 높이 비율) 안으로 온다.
  // 획 값: 머리 원 획은 크기를 맞출 때와 같은 점으로 그리므로 똑같다. 발은 세부 모양(뒤꿈치·발볼 상자, 엄지발가락 끝 구)으로
  // 그려 아래 면이 발바닥에 닿지만, 발가락을 젖힌 발과 구 윤곽의 원근 때문에 접점과 조금 다르다 — 허용 오차를 1%로 둔다.
  @Test(arguments: FrameAspect.allCases)
  func 전신_눈높이에서_머리_끝은_위_8퍼센트_발바닥은_아래_8퍼센트(aspect: FrameAspect) {
    let h = canvas(aspect).height
    for motion in Motion.allCases {
      for heads in [3.0, 5.5, 7, 9] {
        let settings = SceneSettings(aspect: aspect, motion: motion, shot: .full, angle: .eye)
        let (body, camera) = scene(settings, heads: heads)
        let soles = (body.soles(.left) + body.soles(.right)).map { camera.project($0)!.y }
        #expect(abs(headTopY(body, camera) / h - 0.08) < 1e-6)
        #expect(abs(soles.max()! / h - 0.92) < 1e-6)

        let guide = sceneGuide(settings, proportions: .defaults(heads: heads))
        let drawnTop = points(guide, [.head]).map(\.y).min()!
        let drawnBottom = points(guide, [.limb, .joint, .torso, .foot]).map(\.y).max()!
        #expect(abs(drawnTop / h - 0.08) < 1e-6)
        #expect(abs(drawnBottom / h - 0.92) < 0.01)
      }
    }
  }

  @Test(arguments: CameraAngle.allCases)
  func 나머지_샷은_범위_아래_끝이_프레임_아래_끝에_걸친다(angle: CameraAngle) {
    for shot in [ShotSize.knee, .waist, .bust, .face] {
      for motion in [Motion.stand, .walk, .sit, .point] {
        for aspect in [FrameAspect.wide, .tall] {
          let settings = SceneSettings(aspect: aspect, motion: motion, shot: shot, angle: angle)
          let (body, camera) = scene(settings, heads: 7)
          let h = canvas(aspect).height
          let bottom = camera.project(ShotRange(shot, body: body).bottom[0])!.y
          #expect(abs(headTopY(body, camera) / h - 0.08) < 1e-6)
          #expect(abs(bottom / h - 1) < 1e-6)
        }
      }
    }
  }

  @Test func 앵글마다_카메라_높이와_숙임이_다르다() {
    let (body, eye) = scene(SceneSettings(angle: .eye), heads: 7)
    let (_, low) = scene(SceneSettings(angle: .low), heads: 7)
    let (_, high) = scene(SceneSettings(angle: .high), heads: 7)
    // 눈높이 = 자세 잡은 머리 끝 − 머리 0.5. 서기는 고개를 조금 숙여 머리 끝이 등신보다 아주 조금 낮다.
    #expect(abs(eye.eye.y - (body.headCenter.y + body.skeleton.headRadius - 0.5)) < 1e-9)
    #expect(abs(eye.eye.y - 6.5) < 0.01)
    #expect(eye.pitch == 0)
    #expect(abs(low.pitch * 180 / .pi - 20) < 1e-9)
    #expect(abs(high.pitch * 180 / .pi + 30) < 1e-9)
    #expect(low.eye.y < body.joint(.leftLowerLeg).y)
    #expect(high.eye.y > body.headTop.y)
  }

  @Test func 리드_룸은_정면과_뒤에서_30도_안이면_가운데다() {
    let w = 3840.0
    #expect(leadRoomX(yaw: 0, width: w) == w / 2)
    #expect(leadRoomX(yaw: 30, width: w) == w / 2)
    #expect(leadRoomX(yaw: 31, width: w) == w * 2 / 3)
    #expect(leadRoomX(yaw: 149, width: w) == w * 2 / 3)
    #expect(leadRoomX(yaw: 150, width: w) == w / 2)
    #expect(leadRoomX(yaw: 211, width: w) == w / 3)
    #expect(leadRoomX(yaw: -90, width: w) == w / 3)
    #expect(leadRoomX(yaw: 330, width: w) == w / 2)
  }

  // 몸 중심은 몸통 상자 꼭짓점의 평균으로 잰다. 카메라가 맞추는 점(머리 끝과 골반의 가운데)과 몸통 가운데는 서 있는 자세에서
  // 거의 같은 세로선에 있지만, 원근과 상자 모양 때문에 몸 크기에 비례해 조금 어긋난다(재 보면 프레임 높이의 0.5% 안).
  // 몸 크기는 프레임 높이를 따르므로 허용 오차도 프레임 높이의 1%로 둔다.
  @Test(arguments: FrameAspect.allCases)
  func 방향_0도는_가운데_옆을_보면_보는_쪽을_비운다(aspect: FrameAspect) {
    let w = canvas(aspect).width
    let tolerance = canvas(aspect).height * 0.01
    func torsoX(_ yaw: Double) -> Double {
      let p = points(
        sceneGuide(
          SceneSettings(aspect: aspect, direction: yaw), proportions: .defaults(heads: 7)),
        [.torso])
      return p.map(\.x).reduce(0, +) / Double(p.count)
    }
    #expect(abs(torsoX(0) - w / 2) < tolerance)
    #expect(abs(torsoX(180) - w / 2) < tolerance)
    // 90° = 화면 왼쪽을 본다 → 왼쪽을 비우고 오른쪽 3분할 선.
    #expect(abs(torsoX(90) - w * 2 / 3) < tolerance)
    #expect(abs(torsoX(270) - w / 3) < tolerance)
  }
}

@Suite("장면 지평선·바닥")
struct SceneHorizonTests {
  @Test func 눈높이에_더치_0이면_지평선이_수평이고_프레임을_가로지른다() {
    for aspect in FrameAspect.allCases {
      for motion in Motion.allCases {
        for shot in ShotSize.allCases {
          let guide = sceneGuide(
            SceneSettings(aspect: aspect, motion: motion, shot: shot, angle: .eye),
            proportions: .defaults(heads: 6))
          let horizon = strokes(guide, [.horizon])
          #expect(horizon.count == 1)
          guard let line = horizon.first else { continue }
          #expect(abs(line.points[0].y - line.points[1].y) < 1e-9)
          #expect(abs(line.points[0].x) < 1e-6)
          #expect(abs(line.points[1].x - canvas(aspect).width) < 1e-6)
        }
      }
    }
  }

  @Test(arguments: [-20.0, -7, 12, 20])
  func 지평선은_더치만큼_기운다(dutch: Double) {
    let guide = sceneGuide(SceneSettings(roll: dutch), proportions: .defaults(heads: 7))
    let line = strokes(guide, [.horizon]).first!
    let (a, b) = (line.points[0], line.points[1])
    // 양수 더치는 시계 방향이라 y가 아래로 +인 화면에서 오른쪽이 내려간다.
    #expect(abs(atan2(b.y - a.y, b.x - a.x) * 180 / .pi - dutch) < 1e-9)
  }

  @Test(arguments: ShotSize.allCases)
  func 로우_앵글은_지평선이_낮고_하이_앵글은_높다(shot: ShotSize) {
    let proportions = ProportionSet.defaults(heads: 7)
    func horizonY(_ angle: CameraAngle) -> Double? {
      let guide = sceneGuide(SceneSettings(shot: shot, angle: angle), proportions: proportions)
      let horizon: [GuideStroke] = strokes(guide, [.horizon])
      return horizon.first.map { Double($0.points[0].y) }
    }
    let eye = horizonY(.eye)!
    #expect(horizonY(.low)! > eye)
    // 하이 앵글은 지평선이 프레임 위로 나가 아예 없을 수 있다.
    if let high = horizonY(.high) { #expect(high < eye) }
  }

  @Test func 지평선이_프레임_밖이면_긋지_않는다() {
    let guide = sceneGuide(SceneSettings(angle: .high), proportions: .defaults(heads: 7))
    #expect(strokes(guide, [.horizon]).isEmpty)
  }

  @Test func 바닥_원근선은_켜고_끈다() {
    let on = sceneGuide(SceneSettings(showsFloor: true), proportions: .defaults(heads: 7))
    let off = sceneGuide(SceneSettings(showsFloor: false), proportions: .defaults(heads: 7))
    #expect(!strokes(on, [.floor]).isEmpty)
    #expect(strokes(off, [.floor]).isEmpty)
  }

  @Test(arguments: CameraAngle.allCases)
  func 바닥의_앞뒤_선은_한_소실점으로_모인다(angle: CameraAngle) {
    let settings = SceneSettings(angle: angle)
    let (_, camera) = scene(settings, heads: 7)
    // 빠른 구도로 옮긴 직후라 격자가 카메라 축에 맞아 있다.
    let vanishing = CGPoint(
      x: camera.principal.x, y: camera.principal.y + camera.focal * tan(camera.pitch))
    let guide = sceneGuide(settings, proportions: .defaults(heads: 7))
    let receding = strokes(guide, [.floor]).filter {
      abs($0.points[0].y - $0.points[1].y) > 1e-6
    }
    #expect(receding.count > 5)
    for line in receding {
      let (a, b) = (line.points[0], line.points[1])
      // 선을 소실점 높이까지 늘였을 때 x가 소실점과 같다.
      let t = (vanishing.y - a.y) / (b.y - a.y)
      #expect(abs(a.x + (b.x - a.x) * t - vanishing.x) < 1e-6 * camera.focal)
    }
  }

  @Test func 카메라_뒤로_넘어가는_바닥선은_잘린다() {
    // 로우 앵글 얼굴 샷은 카메라가 바닥 격자 위에 바짝 붙어 격자 앞쪽이 카메라 뒤로 넘어간다.
    let settings = SceneSettings(shot: .face, angle: .low)
    let (_, camera) = scene(settings, heads: 7)
    let behind = camera.eye - camera.forward
    #expect(camera.view(Vec3(behind.x, 0, behind.z)).z < 0)
    let guide = sceneGuide(settings, proportions: .defaults(heads: 7))
    for p in points(guide, [.floor]) { #expect(p.x.isFinite && p.y.isFinite) }
  }
}

@Suite("장면 마네킹 획")
struct SceneMannequinStrokeTests {
  private func drawing(_ settings: SceneSettings, heads: Double = 7) -> MannequinDrawing {
    let (body, camera) = scene(settings, heads: heads)
    let pose = preset(settings.motion)
    return MannequinDrawing(
      body: body, support: pose.support, camera: camera,
      clip: CGRect(origin: .zero, size: canvas(settings.aspect)), hands: pose.hands,
      toeBend: pose.toeBend)
  }

  @Test func 정면과_뒤에서는_팔다리가_뒤쪽으로_가지_않는다() {
    for yaw in [0.0, 180] {
      for motion in [Motion.stand, .walk, .run] {
        let guide = sceneGuide(
          SceneSettings(motion: motion, direction: yaw), proportions: .defaults(heads: 7))
        #expect(strokes(guide, [.limb, .joint]).allSatisfy { !$0.isBehind })
      }
    }
  }

  @Test func 옆모습에서는_먼_쪽_팔다리가_뒤쪽이다() {
    let left = drawing(SceneSettings(direction: 90))
    #expect(!left.isFarSide(LimbChain(kind: .arm, side: .left)))
    #expect(left.isFarSide(LimbChain(kind: .arm, side: .right)))
    #expect(!left.isFarSide(LimbChain(kind: .leg, side: .left)))
    #expect(left.isFarSide(LimbChain(kind: .leg, side: .right)))
    let right = drawing(SceneSettings(direction: 270))
    #expect(right.isFarSide(LimbChain(kind: .arm, side: .left)))
    #expect(!right.isFarSide(LimbChain(kind: .arm, side: .right)))

    let guide = sceneGuide(SceneSettings(direction: 90), proportions: .defaults(heads: 7))
    let limbs = strokes(guide, [.limb, .joint])
    #expect(limbs.contains { $0.isBehind } && limbs.contains { !$0.isBehind })
  }

  @Test func 먼_쪽_팔이라도_앞으로_뻗은_마디는_뒤쪽이_아니다() {
    // 가리키기는 오른팔을 앞으로 뻗는다. 방향 60°에서 오른쪽은 먼 쪽이지만 손끝은 몸통보다 카메라에 가깝다.
    let d = drawing(SceneSettings(motion: .point, direction: 60))
    let arm = LimbChain(kind: .arm, side: .right)
    #expect(d.isFarSide(arm))
    #expect(d.isBehind(d.body.joint(.rightUpperArm), in: arm))
    #expect(!d.isBehind(d.body.handTip(.right), in: arm))
  }

  // 얼굴 십자는 얼굴 쪽 반구의 두 반원이라 양 끝이 머리 윤곽에 닿는다. 윤곽 바로 위 끝은 보이는 쪽과 가려진 쪽의 경계라
  // 고개를 조금만 숙여도 짧게 뒤집힐 수 있어서, 가려진 길이의 비율로 잰다.
  @Test func 얼굴이_카메라_반대쪽이면_얼굴_십자가_뒤쪽이다() {
    func hiddenShare(_ settings: SceneSettings) -> Double {
      let cross = strokes(sceneGuide(settings, proportions: .defaults(heads: 7)), [.faceCross])
      func length(_ s: GuideStroke) -> Double {
        zip(s.points, s.points.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }.reduce(0, +)
      }
      let total = cross.map(length).reduce(0, +)
      return cross.filter(\.isBehind).map(length).reduce(0, +) / total
    }
    #expect(hiddenShare(SceneSettings(direction: 180)) > 0.95)
    #expect(hiddenShare(SceneSettings(direction: 0)) < 0.05)
    // 돌아보기는 등을 보여도 얼굴은 카메라를 본다.
    #expect(hiddenShare(SceneSettings(motion: .lookBack, direction: 0)) < 0.05)
  }

  @Test func 몸통은_달걀_그릇_허리_윤곽과_옅은_안쪽_보조선으로_긋는다() {
    let guide = sceneGuide(SceneSettings(direction: 30), proportions: .defaults(heads: 7))
    // 가슴 달걀·골반 그릇은 닫힌 윤곽, 허리는 양옆 두 줄, 어깨선 둘 — 몸통 윤곽은 가려지지 않는다.
    let torso = strokes(guide, [.torso])
    #expect(torso.filter(\.closed).count >= 1)
    #expect(torso.count >= 6)
    #expect(torso.allSatisfy { !$0.isBehind })
    // 척추·가운데선·골반 테두리·빗장뼈. 골반 테두리는 뒤쪽 반이 가려진다.
    let construction = strokes(guide, [.construction])
    #expect(construction.contains { !$0.isBehind } && construction.contains { $0.isBehind })
    #expect(GuideInk.of(.construction).alpha < GuideInk.of(.torso).alpha)
  }

  @Test func 행동선은_머리에서_디딤발까지_한_줄로_잇는다() {
    for motion in Motion.allCases {
      let d = drawing(SceneSettings(motion: motion))
      let lines = d.actionLineStrokes
      #expect(lines.count == 1)
      guard let line = lines.first else { continue }
      let foot: Vec3
      switch preset(motion).support {
      case .left: foot = d.body.joint(.leftFoot)
      case .right: foot = d.body.joint(.rightFoot)
      case .both: foot = (d.body.joint(.leftFoot) + d.body.joint(.rightFoot)) / 2
      }
      let head = d.camera.project(d.body.headCenter)!
      let end = d.camera.project(foot)!
      #expect(hypot(line.points.first!.x - head.x, line.points.first!.y - head.y) < 1e-6)
      #expect(hypot(line.points.last!.x - end.x, line.points.last!.y - end.y) < 1e-6)
      #expect(line.points.count > 20)
    }
  }

  @Test func 마네킹_획이_모두_있다() {
    let guide = sceneGuide(SceneSettings(), proportions: .defaults(heads: 7))
    for kind in [
      GuideStroke.Kind.actionLine, .head, .faceCross, .torso, .limb, .joint, .headDetail, .hand,
      .foot, .hair, .construction,
    ] {
      #expect(!strokes(guide, [kind]).isEmpty)
    }
    // 머리 원은 닫힌 선 하나, 그 아래 턱선(얼굴 쐐기 윤곽)은 열린 선이다.
    #expect(strokes(guide, [.head]).filter(\.closed).count == 1)
    #expect(strokes(guide, [.head]).contains { !$0.closed })
    // 위팔·아래팔·허벅지·정강이 8마디와 목이 각각 윤곽을 낸다. 관절 12개.
    #expect(strokes(guide, [.limb]).count >= 9)
    #expect(strokes(guide, [.joint]).count == 12)
  }

  @Test func 모션마다_손_모양과_발가락_젖힘이_프리셋을_따른다() {
    #expect(preset(.point).hands[.right] == .point)
    #expect(preset(.run).hands[.left] == .fist && preset(.run).hands[.right] == .fist)
    #expect(preset(.jump).hands[.left] == .open)
    #expect(preset(.stand).hands.isEmpty && preset(.stand).toeBend.isEmpty)
    #expect((preset(.run).toeBend[.right] ?? 0) > 0)
    // 가리키기의 오른손은 검지만 편다 — 손가락 관절 표시가 엄지·검지 다섯 개뿐이고(왼손은 느슨히 굽혀 열넷),
    // 말아 쥔 손가락 묶음이 있다.
    let d = drawing(SceneSettings(motion: .point, direction: 30))
    func knuckles(_ side: Side) -> Int {
      d.chainStrokes(LimbChain(kind: .arm, side: side)).filter {
        $0.kind == .hand && $0.closed && $0.points.count == 20
      }.count
    }
    #expect(knuckles(.right) == 5)
    #expect(knuckles(.left) == 14)
  }

  @Test func 머리_세부는_반대쪽_귀와_뒤통수_쪽_선이_가려진_선이다() {
    for direction in [0.0, 90, 180, 270] {
      let guide = sceneGuide(SceneSettings(direction: direction), proportions: .defaults(heads: 7))
      let detail = strokes(guide, [.headDetail])
      #expect(detail.contains { !$0.isBehind })
      // 정면이 아니면 얼굴 반대쪽(먼 귀·먼 옆면)이 가려진다.
      if direction != 0 { #expect(detail.contains { $0.isBehind }) }
    }
  }

  @Test func 주먹은_마디를_하나씩_긋지_않고_한_덩어리로_긋는다() {
    // 달리기의 두 주먹: 손바닥 면 + 엄지 면 + 덩어리 곡선. 네 손가락 면은 없다.
    let d = drawing(SceneSettings(motion: .run, direction: 30))
    for side in Side.allCases {
      let hand = d.chainStrokes(LimbChain(kind: .arm, side: side)).filter { $0.kind == .hand }
      let shapes = handDetail(
        wrist: d.body.joint(LimbChain(kind: .arm, side: side).bones[2]),
        rotation: d.body.rotation[LimbChain(kind: .arm, side: side).bones[2]], side: side,
        size: d.body.skeleton.handSize, pose: HandShape.fist.pose)
      #expect(shapes.surfaces.count == 2)
      #expect(shapes.joints.count == 2)
      #expect(!hand.isEmpty)
    }
  }

  // 3·5·9등신 × 샷 × 앵글 × 비율 × 방향 다섯 개, 더치는 −20·0·20을 번갈아 넣는다.
  @Test(arguments: Motion.allCases)
  func 모든_조합에서_점이_유한하고_획마다_두_점_이상이다(motion: Motion) {
    var index = 0
    for heads in [3.0, 5, 9] {
      for shot in ShotSize.allCases {
        for angle in CameraAngle.allCases {
          for aspect in FrameAspect.allCases {
            for yaw in [0.0, 30, 90, 180, 250] {
              let dutch = [-20.0, 0, 20][index % 3]
              index += 1
              let guide = sceneGuide(
                SceneSettings(
                  aspect: aspect, motion: motion, shot: shot, angle: angle, direction: yaw,
                  roll: dutch),
                proportions: .defaults(heads: heads))
              #expect(!strokes(guide, [.head]).isEmpty)
              for stroke in guide.strokes {
                #expect(stroke.points.count >= 2)
                #expect(stroke.points.allSatisfy { $0.x.isFinite && $0.y.isFinite })
              }
            }
          }
        }
      }
    }
  }
}

@Suite("장면 마네킹 — 고친 비율 (명세 3단계)")
struct SceneProportionTests {
  /// 어깨 폭·팔 길이를 늘리고 가랑이를 내린 비율(시연과 같은 방향의 고침).
  private func edited(_ heads: Double) -> ProportionSet {
    var p = ProportionSet.defaults(heads: heads)
    p.set(.shoulderWidth, to: p.shoulderWidth * 1.3)
    p.set(.hipWidth, to: p.hipWidth * 1.2)
    p.set(.armReach, to: p.armReach * 1.25)
    p.set(.hand, to: p.hand * 1.2)
    p.set(.foot, to: p.foot * 1.3)
    p.set(.crotch, to: p.crotch - 0.2)
    p.set(.knee, to: p.knee - 0.1)
    return p
  }

  @Test func 쉬는_자세의_뼈대가_고친_비율을_따른다() {
    for heads in headsSamples {
      let p = edited(heads)
      let rest = Skeleton(proportions: p).posed([:])
      let (ls, rs) = (rest.joint(.leftUpperArm), rest.joint(.rightUpperArm))
      let (lh, rh) = (rest.joint(.leftUpperLeg), rest.joint(.rightUpperLeg))
      #expect(abs(ls.x - rs.x - p.shoulderWidth) < 1e-12)
      #expect(abs(lh.x - rh.x - p.hipWidth) < 1e-12)
      #expect(abs(ls.y - p.shoulder) < 1e-12 && abs(lh.y - p.crotch) < 1e-12)
      #expect(abs(rest.joint(.leftLowerLeg).y - p.knee) < 1e-12)
      #expect(abs(distance(ls, rest.joint(.leftHand)) - p.armReach) < 1e-12)
      #expect(abs(distance(rest.joint(.leftHand), rest.handTip(.left)) - p.hand) < 1e-12)
      let sole = rest.soles(.left)
      #expect(abs(sole[1].z - sole[0].z - p.foot) < 1e-12)
      #expect(abs(rest.headTop.y - heads) < 1e-12)
    }
  }

  @Test func 몸통_덩어리는_어깨_폭과_골반_폭을_따라_넓어진다() {
    let base = Skeleton(proportions: .defaults(heads: 7))
    let p = edited(7)
    let wide = Skeleton(proportions: p)
    let move = (p.shoulderWidth - ProportionSet.defaults(heads: 7).shoulderWidth) / 2
    // 가슴 달걀은 어깨가 옮겨 간 만큼의 일부(0.3)만 넓어진다 — 다 따라가면 어깨 관절보다 넓어진다.
    #expect(abs(wide.torsoSize.ribHalfWidth - base.torsoSize.ribHalfWidth - 0.3 * move) < 1e-12)
    #expect(wide.torsoSize.pelvisHalfWidth > base.torsoSize.pelvisHalfWidth)
    // 카메라가 들어가면 안 되는 상자도 함께 넓어진다.
    #expect(wide.blocks[0].topHalf.x > base.blocks[0].topHalf.x)
    #expect(wide.blocks[1].bottomHalf.x > base.blocks[1].bottomHalf.x)
  }

  @Test(arguments: Motion.allCases)
  func 고친_비율에서도_디딤발이_바닥에_닿고_선이_유한하다(motion: Motion) {
    for heads in headsSamples {
      let p = edited(heads)
      let body = Skeleton(proportions: p).pose(motion)
      let (left, right) = (body.lowestSole(.left), body.lowestSole(.right))
      switch motion {
      case .jump: #expect(min(left, right) > 0)
      case .run: #expect(abs(right) < 1e-9)
      case .stand, .walk, .jumpReady, .sit, .swing, .lookBack, .point:
        #expect(abs(left) < 1e-6 && abs(right) < 1e-6)
      }
      for yaw in [0.0, 90, 210] {
        let guide = sceneGuide(SceneSettings(motion: motion, direction: yaw), proportions: p)
        #expect(!strokes(guide, [.head]).isEmpty)
        #expect(
          guide.strokes.allSatisfy { $0.points.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
      }
    }
  }

  @Test func 비율을_고치면_마네킹_선이_바뀌고_기본값이면_그대로다() {
    let settings = SceneSettings(direction: 0)
    let base = sceneGuide(settings, proportions: .defaults(heads: 7))
    #expect(sceneGuide(settings, proportions: .defaults(heads: 7)) == base)
    let changed = sceneGuide(settings, proportions: edited(7))
    #expect(points(changed, [.limb, .joint]) != points(base, [.limb, .joint]))
    // 구도선은 비율과 상관없다.
    #expect(strokes(changed, [.composition]) == strokes(base, [.composition]))
  }
}
