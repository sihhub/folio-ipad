import Foundation
import Testing
import simd

@testable import FolioCore

@Suite("장면 마네킹 세부 3D 모양 (명세 4단계 5·6·7)")
struct DetailShapeTests {
  private static let rotations: [Rotation] = [
    Rotation(diagonal: Vec3(1, 1, 1)), rotation(x: 30, y: -50, z: 70), rotation(x: -120, y: 15),
    rotation(y: 180, z: -80),
  ]

  private func skeleton(_ heads: Double) -> Skeleton {
    Skeleton(proportions: .defaults(heads: heads))
  }

  // MARK: 손

  @Test(arguments: HandShape.allCases)
  func 마디_길이가_굽혀도_그대로다(shape: HandShape) {
    for heads in [3.0, 7, 9] {
      let anatomy = HandAnatomy(skeleton(heads).handSize)
      for finger in Finger.allCases {
        let j = anatomy.joints(finger, pose: shape.pose)
        let open = anatomy.joints(finger, pose: HandShape.open.pose)
        let spec = anatomy.spec(finger)
        for k in 0..<3 {
          #expect(abs(length(j[k + 1] - j[k]) - spec.segments[k]) < 1e-12)
          #expect(abs(length(open[k + 1] - open[k]) - spec.segments[k]) < 1e-12)
        }
      }
      // 월드로 옮겨도(뼈 회전을 씌워도) 손가락 면의 막힌 끝은 그 손가락 끝 마디점이다.
      for r in Self.rotations {
        let wrist = Vec3(0.3, 4, -0.2)
        let shapes = handDetail(
          wrist: wrist, rotation: r, side: .right, size: skeleton(heads).handSize,
          pose: shape.pose)
        let frame = DetailFrame(origin: wrist, rotation: r, axes: HandSize.restAxes(.right))
        let open = Finger.allCases.filter { !shape.pose.isCurled($0) }
        #expect(shapes.surfaces.count == 1 + open.count)
        for (grid, finger) in zip(shapes.surfaces.dropFirst(), open) {
          let tip = frame.point(anatomy.joints(finger, pose: shape.pose)[3])
          #expect(length(grid.points[grid.points.count - 1][0] - tip) < 1e-9)
        }
      }
    }
  }

  @Test(arguments: [3.0, 5, 7, 9])
  func 주먹이면_손가락_끝이_손바닥_가까이_온다(heads: Double) {
    let anatomy = HandAnatomy(skeleton(heads).handSize)
    let h = anatomy.length
    let palmSurface = anatomy.thickness.knuckle / 2
    for finger in [Finger.index, .middle, .ring, .little] {
      let fist = anatomy.joints(finger, pose: HandShape.fist.pose)[3]
      let open = anatomy.joints(finger, pose: HandShape.open.pose)[3]
      // 손끝이 손바닥 면(손바닥 쪽, n = 두께 ÷ 2) 바로 위, 손바닥 길이 안에 온다.
      #expect(abs(fist.z - palmSurface) < h * 0.06)
      #expect(fist.x > h * 0.25 && fist.x < anatomy.palmLength)
      // 편 손보다 손목에 훨씬 가깝다.
      #expect(length(fist) < length(open) * 0.6)
    }
    // 엄지는 굽힌 손가락들의 앞(손바닥 쪽)을 가로질러 덮는다.
    let thumb = anatomy.joints(.thumb, pose: HandShape.fist.pose)[3]
    let middle = anatomy.joints(.middle, pose: HandShape.fist.pose)
    #expect(thumb.z > middle[1].z)
    #expect(thumb.y < anatomy.spec(.index).base.y)
  }

  @Test(arguments: [3.0, 5, 7, 9])
  func 느슨한_손은_편_손과_주먹_사이이고_새끼_쪽이_더_굽는다(heads: Double) {
    let anatomy = HandAnatomy(skeleton(heads).handSize)
    var curl: [Double] = []
    for finger in [Finger.index, .middle, .ring, .little] {
      let reach = { (shape: HandShape) in length(anatomy.joints(finger, pose: shape.pose)[3]) }
      #expect(reach(.relaxed) < reach(.open) && reach(.relaxed) > reach(.fist))
      curl.append(HandShape.relaxed.pose.bend(finger).reduce(0, +))
    }
    for i in 1..<curl.count { #expect(curl[i] > curl[i - 1]) }
  }

  @Test(arguments: [3.0, 5, 7, 9])
  func 검지만_편_손이면_검지_끝이_가장_멀다(heads: Double) {
    let anatomy = HandAnatomy(skeleton(heads).handSize)
    let tips = Finger.allCases.map { length(anatomy.joints($0, pose: HandShape.point.pose)[3]) }
    #expect(tips.max() == tips[Finger.index.rawValue])
    #expect(tips.filter { $0 > anatomy.length * 0.7 }.count == 1)
    // 월드에서도: 손목에서 가장 먼 손가락 면 끝이 검지다(나머지는 말아 쥔 덩어리).
    for r in Self.rotations {
      let wrist = Vec3(-1, 3, 0.5)
      let shapes = handDetail(
        wrist: wrist, rotation: r, side: .left, size: skeleton(heads).handSize,
        pose: HandShape.point.pose)
      let far = shapes.surfaces.dropFirst().map {
        length($0.points[$0.points.count - 1][0] - wrist)
      }
      #expect(far.count == 2)
      #expect(far[1] == far.max())
    }
  }

  @Test(arguments: [3.0, 5, 7, 9])
  func 편_손의_가운뎃손가락_끝은_마네킹의_손끝이다(heads: Double) {
    // 로컬 축 관례(왼손 a = +x, 오른손 a = −x, t = +z, n = −y)가 `Skeleton`·`PosedBody`와 같다는 확인.
    let s = skeleton(heads)
    for motion in Motion.allCases {
      let body = s.pose(motion)
      for side in Side.allCases {
        let hand = LimbChain(kind: .arm, side: side).bones[2]
        let shapes = handDetail(
          wrist: body.joint(hand), rotation: body.rotation[hand], side: side, size: s.handSize,
          pose: HandShape.open.pose)
        let middle = shapes.surfaces[1 + Finger.middle.rawValue]
        #expect(length(middle.points[middle.points.count - 1][0] - body.handTip(side)) < 1e-9)
      }
    }
  }

  @Test func 왼손과_오른손은_거울상이다() {
    let s = skeleton(7)
    let body = s.posed([:])
    let left = handDetail(
      wrist: body.joint(.leftHand), rotation: body.rotation[.leftHand], side: .left,
      size: s.handSize, pose: HandShape.relaxed.pose)
    let right = handDetail(
      wrist: body.joint(.rightHand), rotation: body.rotation[.rightHand], side: .right,
      size: s.handSize, pose: HandShape.relaxed.pose)
    let mirrored = left.allPoints.map { Vec3(-$0.x, $0.y, $0.z) }
    #expect(zip(mirrored, right.allPoints).allSatisfy { length($0 - $1) < 1e-12 })
    // 쉬는 자세에서 손바닥은 아래(−y), 엄지는 앞(+z)이다.
    let thumb = left.surfaces[1].points[left.surfaces[1].points.count - 1][0]
    #expect(thumb.z > body.joint(.leftHand).z)
    let fist = handDetail(
      wrist: body.joint(.leftHand), rotation: body.rotation[.leftHand], side: .left,
      size: s.handSize, pose: HandShape.fist.pose)
    // 손바닥이 아래라 말아 쥔 손가락 덩어리는 손목 아래로 내려온다.
    let bundle = fist.curves.flatMap(\.points)
    #expect(bundle.reduce(0) { $0 + $1.y } / Double(bundle.count) < body.joint(.leftHand).y)
  }

  @Test(arguments: [3.0, 7, 9])
  func 주먹은_네_손가락을_한_덩어리로_묶는다(heads: Double) {
    let s = skeleton(heads)
    let id = Rotation(diagonal: Vec3(1, 1, 1))
    let fist = handDetail(
      wrist: Vec3(0, 0, 0), rotation: id, side: .left, size: s.handSize, pose: HandShape.fist.pose)
    // 손바닥 면과 엄지 면만 있고, 관절 표시는 엄지 2마디뿐이다.
    #expect(fist.surfaces.count == 2)
    #expect(fist.joints.count == 2)
    // 덩어리: 바깥 두 옆면(닫힌 곡선) + 모서리 가로선 넷 + 손가락 사이 선 셋. 모든 점에 겉면 방향이 있다.
    // 펴진 손가락이 엄지뿐이라 손등의 손가락 밑동 줄은 없다.
    #expect(fist.curves.count == 2 + 4 + 3)
    #expect(fist.curves.filter(\.closed).count == 2)
    #expect(fist.curves.allSatisfy { $0.normals?.count == $0.points.count })
    // 손가락 뿌리 관절 선(A)은 손등 쪽, 앞면 모서리(B)는 손바닥 앞쪽이다.
    let knuckles = fist.curves[2].points
    let front = fist.curves[3].points
    #expect(knuckles.allSatisfy { $0.y > -0.05 * s.handSize.length })
    #expect(front.allSatisfy { $0.y < -0.1 * s.handSize.length })
    // 검지만 편 손: 엄지·검지는 면, 나머지 셋은 덩어리(손가락 사이 선 둘).
    let point = handDetail(
      wrist: Vec3(0, 0, 0), rotation: id, side: .left, size: s.handSize,
      pose: HandShape.point.pose)
    #expect(point.surfaces.count == 3)
    #expect(point.curves.count == 2 + 4 + 2)
  }

  // MARK: 발

  @Test(arguments: [3.0, 5, 7, 9])
  func 쉬는_자세의_발은_바닥에_닿고_뒤꿈치와_발끝이_마네킹과_같다(heads: Double) {
    let s = skeleton(heads)
    let body = s.posed([:])
    for side in Side.allCases {
      let foot = LimbChain(kind: .leg, side: side).bones[2]
      let shapes = footDetail(
        ankle: body.joint(foot), rotation: body.rotation[foot], side: side, size: s.footSize)
      let points = shapes.surfaces[0].allPoints
      // 바닥 면은 발바닥(0)에 놓이고 그 아래로 내려가지 않는다(단면 키 사이를 잇는 곡선 때문에 아주 조금 뜰 수는 있다).
      #expect(points.map(\.y).min()! > -1e-9)
      #expect(points.map(\.y).min()! < floorSnap)
      // 뒤꿈치·엄지발가락 끝이 마네킹의 발바닥 접점(뒤꿈치·발끝)과 같은 앞뒤 자리다.
      #expect(abs(points.map(\.z).min()! - s.heel[side]!.z) < 1e-9)
      #expect(abs(points.map(\.z).max()! - s.toeSole[side]!.z) < 1e-9)
      // 엄지발가락 끝은 안쪽(가운데 선 쪽)이다.
      let tip = points.max { $0.z < $1.z }!
      #expect(abs(tip.x) < abs(body.joint(foot).x))
    }
  }

  @Test(arguments: [0.0, 20, 45])
  func 발가락을_젖히면_발끝이_올라가고_뒤꿈치는_그대로다(bend: Double) {
    let s = skeleton(7)
    let ankle = Vec3(0, s.footSize.ankleHeight, 0)
    let id = Rotation(diagonal: Vec3(1, 1, 1))
    let flat = footDetail(ankle: ankle, rotation: id, side: .left, size: s.footSize)
    let bent = footDetail(
      ankle: ankle, rotation: id, side: .left, size: s.footSize, toeBend: bend)
    let rows = { (d: DetailShapes) in d.surfaces[0].points }
    let tip = { (d: DetailShapes) in rows(d)[rows(d).count - 1][0] }
    if bend > 0 { #expect(tip(bent).y > tip(flat).y) } else { #expect(tip(bent) == tip(flat)) }
    // 뒤꿈치 쪽 절반은 그대로다.
    let half = rows(flat).count / 3
    #expect(Array(rows(flat).prefix(half)) == Array(rows(bent).prefix(half)))
  }

  // MARK: 머리

  @Test(arguments: [3.0, 5, 7, 9])
  func 귀는_눈높이와_코_높이_사이_머리_옆_뒤쪽에_있다(heads: Double) {
    let s = skeleton(heads)
    let size = s.headSize
    let face = HeadAnatomy(heads: heads)
    let bone = s.rest[.head]
    let shapes = headDetail(bone: bone, rotation: Rotation(diagonal: Vec3(1, 1, 1)), size: size)
    let ears = shapes.curves.filter { $0.closed && $0.points.count == HeadAnatomy.earOutline.count }
    #expect(ears.count == 2)
    let (eye, nose) = (heads - face.eye, heads - face.nose)
    for ear in ears {
      #expect(ear.points.allSatisfy { $0.y <= eye + 1e-12 && $0.y >= nose - 1e-12 })
      #expect(ear.points.allSatisfy { $0.z < 0 })
      #expect(ear.points.allSatisfy { abs($0.x) > size.radius * 0.7 })
    }
    // 턱 끝(얼굴 쐐기의 맨 아래)은 명세의 턱(머리 끝 − 1) 높이, 얼굴 앞이다.
    let chin = shapes.surfaces[0].allPoints.min { $0.y < $1.y }!
    #expect(abs(chin.y - (heads - 1)) < 1e-9)
    #expect(chin.z > 0)
    // 머리 구(윤곽을 긋는 덩어리)는 머리 끝에 닿는다.
    let mass = shapes.spheres.first { $0.role == .mass }!
    #expect(abs(mass.center.y + mass.radius - heads) < 1e-9)
  }

  @Test func 얼굴이_향한_방향은_머리_뼈_회전에서_나온다() {
    let s = skeleton(7)
    let bone = s.rest[.head]
    let lowest = { (d: DetailShapes) in d.surfaces[0].allPoints.min { $0.y < $1.y }! }
    let turned = headDetail(bone: bone, rotation: rotation(y: 90), size: s.headSize)
    // y로 90° 돌면 얼굴(+z)이 캐릭터의 왼쪽(+x)을 본다.
    #expect(lowest(turned).x > 0.2 && abs(lowest(turned).z) < 1e-9)
    // 고개를 숙이면(x +) 턱이 아래·뒤로 당겨진다.
    let nod = headDetail(bone: bone, rotation: rotation(x: 30), size: s.headSize)
    let still = headDetail(
      bone: bone, rotation: Rotation(diagonal: Vec3(1, 1, 1)), size: s.headSize)
    #expect(lowest(nod).z < lowest(still).z)
  }

  @Test func 눈_코_입_높이선은_위에서_차례로_놓인다() {
    for heads in Format.headsOptions {
      let face = HeadAnatomy(heads: heads)
      #expect(face.eye < face.nose && face.nose < face.mouth && face.mouth < 1)
      #expect(abs(face.earHeight - (face.nose - face.eye)) < 1e-12)
    }
  }

  // MARK: 모두

  @Test(arguments: Format.headsOptions)
  func 모든_값이_유한하다(heads: Double) {
    let s = skeleton(heads)
    for motion in Motion.allCases {
      let body = s.pose(motion)
      for side in Side.allCases {
        let hand = LimbChain(kind: .arm, side: side).bones[2]
        let foot = LimbChain(kind: .leg, side: side).bones[2]
        for shape in HandShape.allCases {
          let detail = handDetail(
            wrist: body.joint(hand), rotation: body.rotation[hand], side: side, size: s.handSize,
            pose: shape.pose)
          let open = Finger.allCases.filter { !shape.pose.isCurled($0) }.count
          #expect(detail.isFinite && detail.surfaces.count == 1 + open)
        }
        for bend in [0.0, 30, -10] {
          let detail = footDetail(
            ankle: body.joint(foot), rotation: body.rotation[foot], side: side, size: s.footSize,
            toeBend: bend)
          #expect(detail.isFinite && detail.surfaces.count == 1)
        }
      }
      let head = headDetail(
        bone: body.joint(.head), rotation: body.rotation[.head], size: s.headSize)
      #expect(head.isFinite && !head.curves.isEmpty)
    }
  }
}
