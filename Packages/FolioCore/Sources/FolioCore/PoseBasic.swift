import Foundation
import simd

// 포즈를 적는 도구. 방향은 월드 축이다: +z = 앞(싸움 포즈에서는 상대 쪽), +x = 캐릭터의 왼쪽, +y = 위.
extension Poses {
  static let forward = Vec3(0, 0, 1)
  static let up = Vec3(0, 1, 0)
  static func out(_ side: Side) -> Vec3 { Vec3(side.sign, 0, 0) }

  /// 발목 자리(다리 길이의 몫, `PoseSpace.stance`). `x`는 그 발 쪽 바깥이 +다. 무릎은 앞, 조금 바깥을 본다.
  static func foot(
    _ side: Side, x: Double, z: Double = 0, drop: Double = 1, knee: Vec3? = nil,
    planted: Bool = true, balance: Bool = false
  ) -> Step {
    Step(
      side: side, ankle: { $0.stance(x: x * side.sign, z: z, drop: drop) },
      knee: { _ in knee ?? normalize(forward + out(side) * 0.15) }, planted: planted,
      balance: balance)
  }

  /// 손을 허리(골반 테두리 위 옆구리)에 얹는다. 주먹 쪽 손가락이 몸을 보고 팔꿈치는 옆 뒤로 벌어진다.
  static func onHip(_ side: Side, fist: Bool = true) -> Reach {
    Reach(
      side: side,
      wrist: { s in
        let y = s.size.pelvisRim + 0.04 * s.torso
        return s.at(.hips, Vec3(side.sign * (s.sideWidth(at: y) + 0.5 * s.hand), y, -0.06 * s.w))
      },
      elbow: { s in s.dir(.chest, out(side) * 1 - forward * 0.5) },
      aim: { s in
        .fingers(
          s.dir(.hips, -out(side) - Vec3(0, 0.4, 0) + forward * 0.2), palm: s.dir(.hips, -forward))
      })
  }

  /// 몸 옆에 힘을 빼고 내린 팔(정운동학 각도).
  static func hanging(_ side: Side, out: Double = 10, swing: Double = 0, elbow: Double = 12)
    -> [Bone: Rotation]
  {
    let b = LimbChain(kind: .arm, side: side).bones
    return [
      b[0]: FolioCore.side(side, x: swing, z: -(90 - out)),
      b[1]: FolioCore.side(side, y: -elbow),
    ]
  }

  static func merged(_ parts: [Bone: Rotation]...) -> [Bone: Rotation] {
    parts.reduce(into: [:]) { $0.merge($1) { _, new in new } }
  }
}

// 기본 11 — 서기·걷기·달리기·점프. 근거(행동선·무게·핵심 관절)는 명세 6단계 「포즈 라이브러리」 표를 따른다.
extension Poses {
  /// 설정화 기준의 유일한 대칭 포즈. 팔을 몸통에서 살짝 떼어 실루엣이 갈리게 한다.
  static var attention: PosePreset {
    PosePreset(
      turns: merged(hanging(.left, out: 15, elbow: 8), hanging(.right, out: 15, elbow: 8)),
      support: .both, feet: [.left: FootAim(out: 6), .right: FootAim(out: 6)],
      steps: [foot(.left, x: 0.1), foot(.right, x: 0.1)])
  }

  /// 왼발에 무게: 디딤 쪽 골반이 올라가고 그 위 어깨가 내려간다. 오른 무릎을 풀어 뒤꿈치를 든다. 머리는 디딤발 위.
  static var stand: PosePreset {
    PosePreset(
      turns: merged(
        [
          .hips: l(y: 8, z: 9), .spine: l(z: -6), .chest: l(y: -10, z: -10), .neck: l(z: 3),
          .head: l(x: 3, y: -6, z: 5),
        ],
        hanging(.left, out: 9, swing: 6, elbow: 10), hanging(.right, out: 10, swing: -8, elbow: 22)),
      support: .left, toeBend: [.right: 16],
      feet: [.left: FootAim(out: 8), .right: FootAim(heel: 16, out: 14)],
      steps: [
        foot(.left, x: 0, z: 0, balance: true),
        foot(.right, x: 0.18, z: 0.1, drop: 0.88, knee: normalize(forward + out(.right) * 0.3)),
      ])
  }

  /// 두 발을 넓게 딛고 가슴을 펴고 턱을 든다. 두 주먹을 허리에 대어 팔꿈치가 빈 삼각형을 만든다.
  static var handsOnHips: PosePreset {
    PosePreset(
      turns: [
        .hips: l(y: 4, z: 2), .spine: l(x: -3), .chest: l(x: -6, z: -2), .neck: l(x: -4),
        .head: l(x: -8, y: 8),
      ],
      support: .both, hands: [.left: .fist, .right: .fist],
      feet: [.left: FootAim(out: 12), .right: FootAim(out: 16)],
      reaches: [onHip(.left), onHip(.right)],
      steps: [
        foot(.left, x: 0.2, z: 0.04, drop: 0.96), foot(.right, x: 0.23, z: -0.04, drop: 0.96),
      ])
  }

  /// 앞발 뒤꿈치가 닿는 순간 — 보폭이 가장 넓고, 팔은 다리와 엇갈려 흔든다.
  static var walk: PosePreset {
    PosePreset(
      turns: [
        .hips: l(y: -6), .spine: l(x: 4), .chest: l(y: 10), .neck: l(y: -2), .head: l(y: -2),
        .leftUpperLeg: l(x: -24), .leftLowerLeg: l(x: 6), .leftFoot: l(x: -4),
        .rightUpperLeg: r(x: 16), .rightLowerLeg: r(x: 30), .rightFoot: r(x: -12),
        .leftUpperArm: l(x: 20, z: -80), .leftLowerArm: l(y: -15),
        .rightUpperArm: r(x: -24, z: -80), .rightLowerArm: r(y: -35),
      ], support: .left, toeBend: [.right: 20], contacts: [.plant(.right)])
  }

  /// 앞발(왼발)이 몸 아래에 닿는 순간. 몸은 앞으로 기울고, 디딤발 반대쪽 어깨(오른쪽)가 크게 앞으로 나온다.
  static var run: PosePreset {
    PosePreset(
      turns: [
        .hips: l(x: 14, y: -12), .spine: l(x: 6), .chest: l(x: 4, y: 20), .neck: l(x: -14),
        .head: l(x: -8, y: -6),
        .rightUpperLeg: r(x: 34), .rightLowerLeg: r(x: 95), .rightFoot: r(x: 30),
        .leftUpperArm: l(x: 50, z: -80), .leftLowerArm: l(y: -80),
        .rightUpperArm: r(x: -62, z: -76), .rightLowerArm: r(y: -95),
      ], support: .left, hands: [.left: .fist, .right: .fist], feet: [.left: FootAim()],
      steps: [foot(.left, x: 0.04, z: 0.12, drop: 0.93, balance: true)])
  }

  /// 디딤발(왼발)이 골반 아래에서 굽고, 자유 무릎은 앞으로, 그 뒤꿈치는 엉덩이 쪽으로. 팔은 가운데 가까이.
  static var runPassing: PosePreset {
    PosePreset(
      turns: [
        .hips: l(x: 6, y: -4), .spine: l(x: 4), .chest: l(x: 2, y: 6), .neck: l(x: -6),
        .head: l(x: -6),
        .rightUpperLeg: r(x: -38), .rightLowerLeg: r(x: 118), .rightFoot: r(x: 28),
        .leftUpperArm: l(x: -12, z: -80), .leftLowerArm: l(y: -88),
        .rightUpperArm: r(x: 18, z: -80), .rightLowerArm: r(y: -80),
      ], support: .left, hands: [.left: .fist, .right: .fist], feet: [.left: FootAim()],
      steps: [foot(.left, x: 0.03, z: 0.02, drop: 0.86, balance: true)])
  }

  /// 두 발이 뜬 순간: 앞 무릎을 들고 뒷다리를 뒤로 뻗어 두 다리가 반대로 벌어진다. 팔은 가장 크게 반대로 흔든다.
  static var runFlight: PosePreset {
    PosePreset(
      turns: [
        .hips: l(x: 10, y: -14), .spine: l(x: 4), .chest: l(x: 2, y: 22), .neck: l(x: -10),
        .head: l(x: -8, y: -6),
        .leftUpperLeg: l(x: -58), .leftLowerLeg: l(x: 62), .leftFoot: l(x: 12),
        .rightUpperLeg: r(x: 32), .rightLowerLeg: r(x: 58), .rightFoot: r(x: 40),
        .leftUpperArm: l(x: 60, z: -78), .leftLowerArm: l(y: -75),
        .rightUpperArm: r(x: -72, z: -74), .rightLowerArm: r(y: -95),
      ], support: .left, ground: .air(lift: 0.1), hands: [.left: .fist, .right: .fist],
      toeBend: [.right: 10])
  }

  /// 뛰기 직전: 엉덩이·무릎을 깊이 접어 웅크리고 상체를 발끝 위로 숙이며, 두 팔을 몸 뒤로 크게 젖힌다. 얼굴은 뛸 쪽(앞)을 본다.
  static var jumpReady: PosePreset {
    PosePreset(
      turns: [
        .spine: l(x: 22), .chest: l(x: 18), .neck: l(x: -18), .head: l(x: -20),
        .leftUpperLeg: l(x: -70, z: 4), .rightUpperLeg: r(x: -70, z: 4),
        .leftLowerLeg: l(x: 115), .rightLowerLeg: r(x: 115),
        .leftUpperArm: l(x: 60, z: -78), .rightUpperArm: r(x: 66, z: -76),
        .leftLowerArm: l(y: -14), .rightLowerArm: r(y: -10),
      ], support: .both, feet: [.left: FootAim(out: 6), .right: FootAim(out: 6)],
      contacts: [.plant(.right)])
  }

  /// 땅을 떠나는 순간: 발목·무릎·고관절을 다 펴서 몸이 앞으로 기운 한 줄로 늘어나고, 팔은 위·앞으로 뻗는다. 발끝만 닿는다.
  static var takeoff: PosePreset {
    PosePreset(
      turns: [
        .hips: l(x: 14), .spine: l(x: -4), .chest: l(x: -8), .neck: l(x: -8), .head: l(x: -12),
      ], support: .left, hands: [.left: .open, .right: .open], toeBend: [.left: 45, .right: 40],
      feet: [.left: FootAim(heel: 62), .right: FootAim(heel: 66)],
      reaches: [
        Reach(
          side: .left, wrist: { $0.extend(.left, toward: Vec3(0.25, 1, 0.75)) },
          elbow: { $0.dir(.chest, Vec3(0.3, -0.3, -1)) }),
        Reach(
          side: .right, wrist: { $0.extend(.right, toward: Vec3(-0.25, 0.85, 0.85)) },
          elbow: { $0.dir(.chest, Vec3(-0.3, -0.3, -1)) }),
      ],
      steps: [foot(.left, x: 0.04, z: -0.12), foot(.right, x: 0.06, z: -0.24)])
  }

  /// 정점: 한 무릎을 들고 다른 다리는 접어 내린 채, 두 팔을 비스듬히 벌려 올려 균형을 잡는다.
  static var jump: PosePreset {
    PosePreset(
      turns: [
        .spine: l(x: -6), .chest: l(x: -6), .head: l(x: -12),
        .leftUpperLeg: l(x: -40, z: 4), .leftLowerLeg: l(x: 75), .leftFoot: l(x: 30),
        .rightUpperLeg: r(x: 5, z: 4), .rightLowerLeg: r(x: 70), .rightFoot: r(x: 35),
        .leftUpperArm: l(x: -20, z: 28), .rightUpperArm: r(x: -20, z: 28),
        .leftLowerArm: l(y: -25), .rightLowerArm: r(y: -25),
      ], support: .left, ground: .air(lift: 0.3), hands: [.left: .open, .right: .open])
  }

  /// 앞다리(왼다리)를 깊이 굽혀 받고, 뒷무릎은 바닥 가까이, 오른손을 바닥에 짚고 고개를 든다. 왼팔은 뒤로 뻗어 균형을 잡는다.
  static var heroLanding: PosePreset {
    PosePreset(
      turns: [
        .hips: l(x: 18, y: -8), .spine: l(x: 18), .chest: l(x: 10, y: 6), .neck: l(x: -26),
        .head: l(x: -22, y: 4),
        .leftUpperLeg: l(x: -92, z: 12), .leftLowerLeg: l(x: 126),
        .rightUpperLeg: r(x: 20, z: 6), .rightLowerLeg: r(x: 110), .rightFoot: r(x: -20),
        .leftUpperArm: l(x: 72, z: -52), .leftLowerArm: l(y: -10),
      ], support: .left, hands: [.left: .open, .right: .open], toeBend: [.right: 60],
      feet: [.left: FootAim(out: 10)],
      contacts: [
        .turn(.rightUpperLeg, .x, to: .knee(.right)), .plant(.right),
      ],
      reaches: [
        Reach(
          side: .right,
          wrist: { s in
            let hip = s.joint(.rightUpperLeg)
            return Vec3(hip.x - 0.1 * s.leg, s.floor + 1.6 * s.wristRadius, hip.z + 0.42 * s.leg)
          },
          elbow: { _ in Vec3(-1, 0, -0.6) },
          aim: { _ in .fingers(Vec3(-0.2, 0, 1), palm: Vec3(0, -1, 0)) })
      ])
  }
}
