import CoreGraphics
import Foundation
import Testing
import simd

@testable import FolioCore

// 명세 6단계 「포즈 라이브러리」: 포즈 40개의 분류·저장 호환·바닥 닿음·무게, 카드의 6가지 앵글, 시작 카메라.

/// 포즈마다 바닥에 닿아야 하는 곳. 바닥에 딛는 포즈는 디딤발이, 앉기는 엉덩이·발이, 무릎 꿇기는 무릎·발끝이 닿는다.
/// 점프 정점·달리기 체공은 비어 있다(뜬다). 다리 꼬고 앉기는 보이지 않는 의자라 꼰 다리는 뜨고, 벽에 기대기는 한 발바닥을
/// 벽에 대어 그 발이 뜬다.
let touching: [Motion: [ContactPoint]] = {
  let both: [ContactPoint] = [.sole(.left), .sole(.right)]
  var table: [Motion: [ContactPoint]] = [:]
  for motion in Motion.allCases { table[motion] = both }
  table[.run] = [.sole(.left)]
  table[.runPassing] = [.sole(.left)]
  table[.runFlight] = []
  table[.jump] = []
  table[.heroLanding] = [.sole(.left), .knee(.right), .sole(.right)]
  table[.frontKick] = [.sole(.left)]
  table[.sideKick] = [.sole(.left)]
  table[.roundhouseKick] = [.sole(.left)]
  table[.sit] = [.sole(.left)]
  table[.hugKnees] = [.seat, .sole(.left), .sole(.right)]
  table[.leanOnWall] = [.sole(.right)]
  table[.despair] = [.knee(.left), .knee(.right), .sole(.left), .sole(.right)]
  return table
}()

/// 닿아야 할 곳은 바닥(0)에 닿고, 뜨는 포즈는 확실히 뜨며, 몸 어느 곳도 바닥을 뚫지 않는다.
func expectGrounded(_ motion: Motion, _ body: PosedBody, _ note: String = "") {
  let points = touching[motion]!
  for point in points {
    #expect(abs(body.height(point)) < 1e-6, "\(motion) \(point) \(note): \(body.height(point))")
  }
  let lowest = min(body.lowestSole(.left), body.lowestSole(.right))
  if points.isEmpty {
    #expect(lowest > 0.05 * body.skeleton.lines.crotch, "\(motion) \(note): 떠 있어야 한다")
  }
  let floor = -1e-6
  for bone in Bone.allCases { #expect(body.joint(bone).y > floor, "\(motion) \(bone) \(note)") }
  for side in Side.allCases {
    #expect(body.handTip(side).y > floor, "\(motion) \(side) 손끝 \(note)")
    #expect(body.lowestSole(side) > floor, "\(motion) \(side) 발바닥 \(note)")
    #expect(body.height(.knee(side)) > floor, "\(motion) \(side) 무릎 \(note)")
  }
  #expect(body.height(.seat) > floor, "\(motion) 엉덩이 \(note)")
}

@Suite("포즈 라이브러리 — 목록과 저장 호환")
struct PoseCatalogTests {
  @Test func 네_분류에_40개가_명세_표_순서로_있다() {
    #expect(Motion.allCases.count == 40)
    let names = MotionCategory.allCases.map { $0.motions.map(\.label) }
    #expect(
      names[0] == [
        "정면 차렷", "콘트라포스토 서기", "허리에 손", "걷기 접지", "달리기 접지", "달리기 패싱", "달리기 체공",
        "점프 준비", "도약", "점프 정점", "히어로 착지",
      ])
    #expect(
      names[1] == [
        "파이팅 준비", "펀치 예비동작", "스트레이트", "두 손 기 모으기", "앞차기", "옆차기", "돌려차기", "칼 중단 겨눔",
        "칼 상단", "칼 팔상", "머리치기", "사선베기", "찌르기", "하이 가드", "칼 머리 위 막기",
      ])
    #expect(
      names[2] == ["다리 꼬고 앉기", "무릎 안고 앉기", "쪼그려 앉기", "벽에 기대기", "팔짱", "손 흔들기", "뒤돌아보기", "가리키기"])
    #expect(names[3] == ["기쁨", "좌절", "놀람", "생각", "분노", "수줍음"])
    #expect(MotionCategory.allCases.map(\.label) == ["기본", "싸움", "일상", "감정"])
    // 분류 순서대로 이어 붙이면 모션 전체 순서와 같다 — 메뉴와 카드 갤러리가 같은 순서로 보인다.
    #expect(MotionCategory.allCases.flatMap(\.motions) == Motion.allCases)
    #expect(Set(Motion.allCases.map(\.rawValue)).count == 40)
  }

  /// 포즈 라이브러리 전의 모션 아홉과 그 이름(rawValue)을 이어받은 포즈.
  static let legacy: [(raw: String, motion: Motion, label: String)] = [
    ("stand", .stand, "콘트라포스토 서기"), ("walk", .walk, "걷기 접지"), ("run", .run, "달리기 접지"),
    ("jumpReady", .jumpReady, "점프 준비"), ("jump", .jump, "점프 정점"), ("sit", .sit, "다리 꼬고 앉기"),
    ("swing", .swing, "사선베기"), ("lookBack", .lookBack, "뒤돌아보기"), ("point", .point, "가리키기"),
  ]

  @Test func 옛_모션_이름은_그대로_해당_포즈로_읽힌다() throws {
    for (raw, motion, label) in Self.legacy {
      #expect(Motion(rawValue: raw) == motion)
      #expect(motion.rawValue == raw && motion.label == label)
      // 옛 장면 설정(카메라 값이 들어오기 전 키 이름 그대로)을 읽고, 다시 쓰면 같은 이름이 남는다.
      let json = """
        {"aspect":"wide","motion":"\(raw)","shot":"full","angle":"eye","yaw":30,"dutch":0,
         "composition":"thirds","showsFloor":true}
        """
      let settings = try JSONDecoder().decode(SceneSettings.self, from: Data(json.utf8))
      #expect(settings.motion == motion)
      let written = try JSONEncoder().encode(settings)
      let keys = try JSONSerialization.jsonObject(with: written) as? [String: Any]
      #expect(keys?["motion"] as? String == raw)
    }
  }

  @Test func 저장된_옛_장면을_통째로_읽어도_모션이_그대로다() throws {
    for (raw, motion, _) in Self.legacy {
      var scene = SceneDocument.new(name: "장면 1", characterID: "a")
      scene.settings.motion = motion
      var object =
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(scene)) as! [String: Any]
      var settings = object["settings"] as! [String: Any]
      settings["motion"] = raw
      settings["camera"] = nil
      object["settings"] = settings
      let data = try JSONSerialization.data(withJSONObject: object)
      #expect(try JSONDecoder().decode(SceneDocument.self, from: data).settings.motion == motion)
    }
  }
}

@Suite("포즈 라이브러리 — 자세")
struct PoseShapeTests {
  private static let heads: [Double] = [3, 5, 7, 9]

  @Test(arguments: Motion.allCases)
  func 뼈_길이가_그대로이고_바닥에_닿거나_뜬다(motion: Motion) {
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
    for heads in Self.heads {
      for build in ProportionSet.Build.allCases {
        for e in [0.0, 1] {
          let skeleton = Skeleton(
            proportions: .defaults(heads: heads, build: build, exaggeration: e))
          let body = skeleton.pose(motion)
          for (a, b) in zip(lengths(skeleton.posed([:])), lengths(body)) {
            #expect(abs(a - b) < 1e-9, "\(motion) \(heads) \(build) \(e)")
          }
          // 뼈의 회전은 회전이다(늘이거나 비틀어 찌그러뜨리지 않는다).
          for bone in Bone.allCases {
            let r = body.rotation[bone]
            #expect(simd_almost_equal_elements(r.transpose * r, Rotation(1), 1e-9))
            #expect(abs(r.determinant - 1) < 1e-9)
          }
          expectGrounded(motion, body, "\(heads) \(build) \(e)")
        }
      }
    }
  }

  /// 한 발로 무게를 받는 포즈는 무게중심이 그 발바닥 위에 온다(명세 검수 「무게중심 수직선이 디딤발 위」).
  /// 달리기 접지·놀람처럼 일부러 벗어나는 포즈와, 벽·의자가 받치는 포즈는 뺀다.
  @Test(arguments: [
    Motion.stand, .runPassing, .frontKick, .sideKick, .roundhouseKick, .crossArms, .wave, .think,
    .shy,
  ])
  func 한_발_포즈는_무게중심이_디딤발_위다(motion: Motion) {
    for heads in Self.heads {
      let body = Skeleton(proportions: .defaults(heads: heads)).pose(motion)
      let support: Side = preset(motion).support == .right ? .right : .left
      let soles = body.soles(support)
      let middle = (soles[0] + soles[1]) / 2
      let com = body.centerOfMass
      let foot = distance(soles[0], soles[2])
      #expect(
        hypot(com.x - middle.x, com.z - middle.z) < 0.25 * foot,
        "\(motion) \(heads): \(hypot(com.x - middle.x, com.z - middle.z)) / \(foot)")
    }
  }

  @Test func 두_발_포즈는_무게중심이_두_발_사이에_있다() {
    for motion in Motion.allCases where touching[motion] == [.sole(.left), .sole(.right)] {
      // 일부러 무게를 한쪽 밖으로 둔 포즈(물러남·도약·내디딤)는 뺀다.
      guard
        ![.surprise, .takeoff, .walk, .punchWindup, .straightPunch, .lookBack, .point].contains(
          motion)
      else { continue }
      let body = Skeleton(proportions: .defaults(heads: 7)).pose(motion)
      let all = body.soles(.left) + body.soles(.right)
      let (xs, zs) = (all.map(\.x), all.map(\.z))
      let com = body.centerOfMass
      let margin = 0.15
      #expect(com.x > xs.min()! - margin && com.x < xs.max()! + margin, "\(motion) 옆")
      #expect(com.z > zs.min()! - margin && com.z < zs.max()! + margin, "\(motion) 앞뒤")
    }
  }

  @Test func 앉기_계열은_의자나_바닥에_앉는다() {
    for heads in Self.heads {
      let l = HeightLines.defaults(heads: heads)
      let skeleton = Skeleton(proportions: .defaults(heads: heads))
      // 다리 꼬고 앉기: 디딘 다리의 허벅지가 거의 수평이다(보이지 않는 의자 끝). 꼰 무릎이 디딘 무릎보다 높다.
      let sit = skeleton.pose(.sit)
      let hip = sit.joint(.leftUpperLeg)
      let knee = sit.joint(.leftLowerLeg)
      #expect(abs(hip.y - knee.y) < 0.2 * (l.crotch - l.knee))
      #expect(sit.joint(.rightLowerLeg).y > knee.y)
      #expect(sit.lowestSole(.right) > 0.05 * l.crotch)
      // 무릎 안고 앉기: 엉덩이가 바닥이고 무릎이 엉덩이보다 높다.
      let hug = skeleton.pose(.hugKnees)
      #expect(hug.joint(.leftLowerLeg).y > hug.joint(.leftUpperLeg).y)
      // 쪼그려 앉기: 엉덩이가 무릎 높이 아래로 내려가고 발바닥은 평평하다.
      let squat = skeleton.pose(.squat)
      #expect(squat.joint(.leftUpperLeg).y < squat.joint(.leftLowerLeg).y + 0.1 * l.crotch)
      for side in Side.allCases {
        for sole in squat.soles(side).prefix(2) { #expect(abs(sole.y) < 1e-6) }
      }
    }
  }

  @Test func 손_모양과_발가락을_포즈마다_정한다() {
    #expect(preset(.straightPunch).hands[.right] == .fist)
    #expect(preset(.wave).hands[.right] == .open)
    #expect(preset(.point).hands[.right] == .point)
    #expect(preset(.despair).hands == [.left: .open, .right: .open])
    // 칼 포즈는 칼을 그리지 않고 두 손을 쥔 주먹(칼자루)으로 보인다.
    for motion in [Motion.swordMiddle, .swordHigh, .swordShoulder, .headStrike, .swing, .thrust] {
      #expect(preset(motion).hands == [.left: .fist, .right: .fist], "\(motion)")
    }
    // 발볼로 딛거나 박차는 발은 발가락이 젖혀진다.
    for motion in [Motion.takeoff, .straightPunch, .fightingStance, .heroLanding, .despair] {
      #expect(!preset(motion).toeBend.isEmpty, "\(motion)")
    }
  }

  @Test func 칼을_쥔_두_손은_한_자루_위에_주먹_하나_사이로_있다() {
    for motion in [Motion.swordMiddle, .swordHigh, .swordShoulder, .headStrike, .swing, .thrust] {
      for heads in Self.heads {
        let s = Skeleton(proportions: .defaults(heads: heads))
        let body = s.pose(motion)
        let gap = distance(body.joint(.leftHand), body.joint(.rightHand))
        #expect(
          gap > 0.6 * s.handSize.length && gap < 1.6 * s.handSize.length, "\(motion) \(heads)")
        // 두 손의 엄지 쪽(칼자루가 나가는 쪽)이 같은 방향이다.
        let thumbs = [Side.left, .right].map { side in
          body.rotation[LimbChain(kind: .arm, side: side).bones[2]] * Vec3(0, 0, 1)
        }
        #expect(dot(thumbs[0], thumbs[1]) > 0.95, "\(motion) \(heads)")
      }
    }
  }

  @Test func 체공과_정점은_뜨고_디딘_자세는_발이_평평하다() {
    for heads in Self.heads {
      let l = HeightLines.defaults(heads: heads)
      let s = Skeleton(proportions: .defaults(heads: heads))
      #expect(
        min(s.pose(.jump).lowestSole(.left), s.pose(.jump).lowestSole(.right)) > 0.25 * l.crotch)
      #expect(
        min(s.pose(.runFlight).lowestSole(.left), s.pose(.runFlight).lowestSole(.right)) > 0.05
          * l.crotch)
      // 차렷은 두 발바닥 전체(뒤꿈치·발볼·발끝)가 바닥에 닿는다.
      for side in Side.allCases {
        for sole in s.pose(.attention).soles(side) { #expect(abs(sole.y) < 1e-6) }
      }
    }
  }
}

@Suite("포즈 라이브러리 — 카드 앵글")
struct PoseAngleTests {
  @Test(arguments: Motion.allCases)
  func 모든_포즈와_6앵글_등신_체형에서_점이_유한하다(motion: Motion) {
    for heads in [3.0, 5, 9] {
      for build in ProportionSet.Build.allCases {
        let p = ProportionSet.defaults(heads: heads, build: build)
        for angle in PoseAngle.allCases {
          let settings = SceneSettings.library(
            motion, angle: angle, aspect: .square, proportions: p)
          let guide = sceneGuide(settings, proportions: p)
          #expect(
            guide.strokes.allSatisfy { s in
              s.points.allSatisfy { $0.x.isFinite && $0.y.isFinite }
            }, "\(motion) \(heads) \(build) \(angle)")
          #expect(
            guide.strokes.contains { $0.kind == .head }, "\(motion) \(heads) \(build) \(angle)")
        }
      }
    }
  }

  /// 싸움 포즈는 상대(+z) 쪽이 정면이라(옆차기는 골반이 상대를 옆으로 본다) 빼고 본다.
  @Test func 정면_앵글은_몸이_카메라를_본다() {
    for motion in Motion.allCases where motion.category != .fight {
      let settings = SceneSettings.library(motion, angle: .front, aspect: .square)
      let body = Skeleton(proportions: .library).pose(motion)
      let camera = SceneCamera(settings.camera!, size: canvas(.square))
      // 골반 앞이 카메라 쪽을 본다(싸움 자세처럼 골반을 튼 포즈가 있어 60° 안이면 된다).
      let front = body.rotation[.hips] * Vec3(0, 0, 1)
      #expect(dot(front, -camera.forward) > 0.5, "\(motion)")
    }
  }

  @Test func 뒤돌아보기의_대표_앵글은_등과_얼굴을_함께_보인다() {
    let motion = Motion.lookBack
    #expect(motion.representativeAngle == .backThreeQuarter)
    let settings = SceneSettings.library(motion, angle: .backThreeQuarter, aspect: .square)
    let body = Skeleton(proportions: .library).pose(motion)
    let toward = -SceneCamera(settings.camera!, size: canvas(.square)).forward
    #expect(dot(body.rotation[.hips] * Vec3(0, 0, 1), toward) < -0.4)
    #expect(dot(body.rotation[.head] * Vec3(0, 0, 1), toward) > 0.7)
  }

  @Test func 대표_앵글은_명세_표를_따른다() {
    let front: [Motion] = [.attention, .straightPunch, .highGuard, .crossArms, .wave, .surprise]
    let side: [Motion] = [
      .walk, .runPassing, .runFlight, .frontKick, .sideKick, .headStrike, .thrust,
    ]
    let low: [Motion] = [
      .handsOnHips, .takeoff, .jump, .heroLanding, .swordHigh, .overheadBlock, .joy, .anger,
    ]
    for motion in Motion.allCases {
      let expected: PoseAngle =
        front.contains(motion)
        ? .front
        : side.contains(motion)
          ? .side
          : low.contains(motion)
            ? .low
            : motion == .lookBack
              ? .backThreeQuarter : [.despair, .shy].contains(motion) ? .high : .threeQuarter
      #expect(motion.representativeAngle == expected, "\(motion)")
    }
  }
}

@Suite("포즈 라이브러리 — 시작 카메라")
struct StartCameraTests {
  /// 명세 「장면 용도별 조합」 표: 샷 범위, 높이각 범위, 렌즈, 더치 범위, 방향 범위(nil = 정하지 않음).
  static func allowed(_ use: SceneUse) -> (
    shots: [ShotSize], pitch: ClosedRange<Double>, lenses: [Lens], roll: ClosedRange<Double>,
    direction: ClosedRange<Double>?, far: Bool?
  ) {
    switch use {
    case .heroEntrance: ([.full, .knee], 20...20, [.standard, .wide], 0...0, 30...30, false)
    case .villainEntrance: ([.full], 35...45, [.wide], 15...20, 0...30, false)
    case .punchImpact: ([.knee, .waist, .bust], 1...45, [.wide], 0...15, 0...0, false)
    case .takingHit: ([.knee, .full], -30...0, [.standard], 0...0, 330...330, false)
    case .jump: ([.full], 1...45, [.wide], 0...0, 30...30, false)
    case .fall: ([.full], -60 ... -30, [.wide], 0...0, nil, true)
    case .run: ([.full, .knee], 0...10, [.wide], 0...0, 60...90, false)
    case .dialogue: ([.bust, .waist], 0...0, [.standard], 0...0, 30...30, false)
    case .emotionCloseUp: ([.face], 0...0, [.telephoto], 0...0, 0...30, false)
    case .defeat: ([.full], -60 ... -30, [.standard, .telephoto], 0...0, nil, true)
    case .turmoil: ([.bust, .face], -60...60, [.standard], 20...30, nil, false)
    }
  }

  @Test func 시작_카메라는_명세_조합_안의_값이다() {
    for motion in Motion.allCases {
      let start = motion.startCamera
      let rule = Self.allowed(start.use)
      #expect(rule.shots.contains(start.shot), "\(motion) 샷")
      #expect(rule.pitch.contains(start.pitch), "\(motion) 높이각")
      #expect(rule.lenses.contains(start.lens), "\(motion) 렌즈")
      #expect(rule.roll.contains(start.roll), "\(motion) 더치")
      if let range = rule.direction { #expect(range.contains(start.direction), "\(motion) 방향") }
      if let far = rule.far { #expect((start.distanceScale > 1) == far, "\(motion) 멀리") }
      // 더치는 0이거나 10° 넘게 — 10° 미만은 실수로 읽힌다.
      #expect(start.roll == 0 || start.roll >= 10, "\(motion) 더치")
    }
    // 명세 표의 포즈 예는 그 조합을 쓴다.
    let examples: [(SceneUse, [Motion])] = [
      (.heroEntrance, [.handsOnHips, .heroLanding, .joy]), (.villainEntrance, [.anger]),
      (.punchImpact, [.straightPunch]), (.takingHit, [.highGuard, .overheadBlock]),
      (.jump, [.takeoff, .jump]), (.fall, [.runFlight]), (.run, [.run, .runPassing]),
      (.dialogue, [.sit, .crossArms, .point]), (.emotionCloseUp, [.think]),
      (.defeat, [.despair, .shy]), (.turmoil, [.surprise]),
    ]
    for (use, motions) in examples {
      for motion in motions { #expect(motion.startCamera.use == use, "\(motion)") }
    }
  }

  @Test(arguments: Motion.allCases)
  func 이_자세로_시작하면_그_포즈와_카메라로_연다(motion: Motion) {
    let start = motion.startCamera
    for heads in [3.0, 7, 9] {
      for aspect in [FrameAspect.wide, .tall] {
        let p = ProportionSet.defaults(heads: heads)
        let settings = SceneSettings.starting(motion, aspect: aspect, proportions: p)
        let camera = settings.camera!
        #expect(settings.motion == motion && settings.aspect == aspect)
        #expect(camera.lens == start.lens && camera.roll == start.roll)
        #expect(camera.pitch == start.pitch && camera.direction == start.direction)
        #expect(settings.shot == start.shot && settings.angle == start.angle)
        let guide = sceneGuide(settings, proportions: p)
        #expect(
          guide.strokes.allSatisfy { $0.points.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
        // 머리가 프레임 안에 그려진다.
        let size = canvas(aspect)
        let head = guide.strokes.filter { $0.kind == .head }.flatMap(\.points)
        #expect(
          head.contains { $0.x > 0 && $0.x < size.width && $0.y > 0 && $0.y < size.height },
          "\(motion) \(heads) \(aspect)")
      }
    }
  }

  /// 모션 메뉴는 새 포즈의 시작 카메라로 옮기지 않는다 — 사용자가 잡은 구도(샷·높이각·렌즈·더치·방향)가 그대로 남는다.
  /// 빠른 구도 메뉴에 없는 시작 카메라(로우 40°·하이 −45°·멀리)는 손으로 잡은 카메라처럼 값 그대로 둔다.
  @Test func 모션_메뉴로_포즈를_바꿔도_구도를_그대로_둔다() {
    let p = ProportionSet.library
    for motion in Motion.allCases {
      var settings = SceneSettings.starting(motion, proportions: p)
      let camera = settings.camera!
      let quick = settings.cameraIsQuick(proportions: p)
      for other in [Motion.attention, .joy, .despair] where other != motion {
        settings.setMotion(other, proportions: p)
        let now = settings.camera!
        #expect(settings.motion == other)
        #expect(
          now.lens == camera.lens && now.roll == camera.roll && now.pitch == camera.pitch
            && now.direction == camera.direction, "\(motion) → \(other)")
        #expect(settings.shot == motion.startCamera.shot, "\(motion) → \(other)")
        if !quick { #expect(now == camera, "\(motion) → \(other)") }
      }
    }
    // 메뉴에 없는 높이각이나 멀리 잡은 시작 카메라는 손댄 카메라로 본다.
    for motion in [Motion.anger, .despair, .runFlight, .shy] {
      #expect(!SceneSettings.starting(motion, proportions: p).cameraIsQuick(proportions: p))
    }
  }
}

/// 투영한 점들이 프레임 가장자리에서 `margin`(짧은 변의 몫) 안쪽에 드는지. 카메라 뒤로 간 점은 들지 않은 것으로 본다.
private func inside(
  _ points: [Vec3], _ camera: SceneCamera, _ size: CGSize, margin: Double
) -> [CGPoint?] {
  let inset = margin * min(size.width, size.height)
  return points.map { p in
    guard let q = camera.project(p) else { return nil }
    let ok =
      q.x >= inset && q.x <= size.width - inset && q.y >= inset && q.y <= size.height - inset
    return ok ? nil : q
  }
}

/// 몸 전체: 관절, 머리 윤곽, 손끝, 발끝·뒤꿈치·발바닥.
private func wholeBody(_ body: PosedBody, _ camera: SceneCamera) -> [Vec3] {
  var points = Bone.allCases.map(body.joint)
  points += sphereOutline(
    center: body.headCenter, radius: body.skeleton.headRadius, eye: camera.eye,
    count: headOutlineCount)
  for side in Side.allCases {
    points += [body.handTip(side), body.toe(side), body.heelCenter(side)] + body.soles(side)
  }
  return points
}

@Suite("포즈 라이브러리 — 프레임 안")
struct PoseFramingTests {
  /// 카드 6앵글과 시작 카메라 모두: 전신 샷이면 몸 전체가 여백을 두고 프레임 안에, 그보다 좁은 샷이면 머리가 프레임 안에 든다.
  @Test(arguments: Motion.allCases)
  func 전신이면_몸_전체가_좁은_샷이면_머리가_프레임_안이다(motion: Motion) {
    func check(_ settings: SceneSettings, _ p: ProportionSet, _ note: String) {
      let body = Skeleton(proportions: p).pose(motion)
      let size = canvas(settings.aspect)
      let camera = SceneCamera(settings.resolvedCamera(proportions: p), size: size)
      let points: [Vec3]
      if settings.shot == .full {
        points = wholeBody(body, camera)
      } else {
        points = sphereOutline(
          center: body.headCenter, radius: body.skeleton.headRadius, eye: camera.eye,
          count: headOutlineCount)
        #expect(!points.isEmpty, "\(motion) \(note): 카메라가 머리 안")
      }
      let outside = inside(points, camera, size, margin: settings.shot == .full ? 0.02 : 0)
      let missed = outside.enumerated().filter {
        $0.element != nil || camera.project(points[$0.offset]) == nil
      }
      #expect(
        missed.isEmpty,
        "\(motion) \(note): \(missed.count)점 밖 \(missed.first.map { "\($0.element.map { "\($0)" } ?? "카메라 뒤")" } ?? "")"
      )
    }
    for angle in PoseAngle.allCases {
      let p = ProportionSet.library
      check(
        SceneSettings.library(motion, angle: angle, aspect: .square, proportions: p), p, "\(angle)")
    }
    for heads in [3.0, 7, 9] {
      for aspect in [FrameAspect.wide, .tall] {
        let p = ProportionSet.defaults(heads: heads)
        check(.starting(motion, aspect: aspect, proportions: p), p, "시작 \(heads) \(aspect)")
      }
    }
  }
}
