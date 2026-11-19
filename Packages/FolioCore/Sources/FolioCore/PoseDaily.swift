import Foundation
import simd

// 일상 8 — 앉기·기대기·팔·돌아보기.
extension Poses {
  /// 보이지 않는 의자 끝에 앉아 오른다리를 왼무릎 위로 꼰다. 골반은 아래 다리(왼쪽) 쪽으로 기울고 어깨는 반대로 기운다.
  /// 무게는 한쪽 엉덩이. 왼손은 꼰 무릎 위, 오른손은 허벅지 위.
  static var sit: PosePreset {
    PosePreset(
      turns: [
        .hips: l(y: 10, z: -6), .spine: l(x: -6), .chest: l(x: 4, z: 9), .neck: l(z: -3),
        .head: l(x: 2, y: -12),
        .leftUpperLeg: l(x: -86, z: 6), .leftLowerLeg: l(x: 84),
        .rightUpperLeg: r(x: -108, y: 4, z: -20), .rightLowerLeg: r(x: 82), .rightFoot: r(x: 22),
      ],
      support: .left, feet: [.left: FootAim(out: 8)],
      reaches: [
        Reach(
          side: .left,
          wrist: { s in s.joint(.rightLowerLeg) + Vec3(0.08 * s.leg, 0.06 * s.leg, -0.02 * s.leg) },
          elbow: { _ in normalize(Vec3(1, -0.6, -0.4)) },
          aim: { _ in .fingers(normalize(Vec3(-1, -0.3, 0.3)), palm: -up) }),
        Reach(
          side: .right,
          wrist: { s in
            let hip = s.joint(.rightUpperLeg)
            let knee = s.joint(.rightLowerLeg)
            return hip + (knee - hip) * 0.45 + Vec3(-0.05 * s.leg, 0.12 * s.leg, 0)
          },
          elbow: { _ in normalize(Vec3(-1, -0.4, -0.5)) },
          aim: { _ in .fingers(normalize(Vec3(0, -0.4, 1)), palm: -up) }),
      ])
  }

  /// 바닥에 앉아 두 무릎을 가슴에 붙이고 두 팔로 정강이를 감싼다. 고개를 숙여 닫힌 C.
  static var hugKnees: PosePreset {
    PosePreset(
      turns: [
        .hips: l(x: -38), .spine: l(x: 24), .chest: l(x: 18), .neck: l(x: 24),
        .head: l(x: 26, y: -8),
        .leftUpperLeg: l(x: -116, z: 8), .rightUpperLeg: r(x: -112, z: 6),
        .leftLowerLeg: l(x: 146), .rightLowerLeg: r(x: 146),
      ],
      support: .both, ground: .point(.seat),
      feet: [.left: FootAim(out: 4), .right: FootAim(out: 6)],
      // 무릎은 거의 다 접혀 있으므로 허벅지를 들고 내려 발바닥을 바닥에 맞춘다.
      contacts: [
        .turn(.leftUpperLeg, .x, to: .sole(.left), within: 40),
        .turn(.rightUpperLeg, .x, to: .sole(.right), within: 40),
      ],
      reaches: [
        Reach(
          side: .left,
          wrist: { s in
            let knee = s.joint(.rightLowerLeg)
            let ankle = s.joint(.rightFoot)
            return knee + (ankle - knee) * 0.4 + Vec3(0.02, 0, 0.32 * s.w)
          },
          elbow: { _ in normalize(Vec3(1, 0, 0.2)) },
          aim: { _ in .fingers(normalize(Vec3(-1, -0.2, -0.3)), palm: Vec3(0, 0, -1)) }),
        Reach(
          side: .right,
          wrist: { s in
            let knee = s.joint(.leftLowerLeg)
            let ankle = s.joint(.leftFoot)
            return knee + (ankle - knee) * 0.5 + Vec3(-0.02, 0, 0.3 * s.w)
          },
          elbow: { _ in normalize(Vec3(-1, 0, 0.2)) },
          aim: { _ in .fingers(normalize(Vec3(1, -0.2, -0.3)), palm: Vec3(0, 0, -1)) }),
      ])
  }

  /// 쪼그려 앉기: 무릎·고관절을 깊게 굽혀 무게중심을 발 위에 두고, 팔뚝을 무릎에 얹는다.
  static var squat: PosePreset {
    PosePreset(
      turns: [
        .spine: l(x: 30), .chest: l(x: 12), .neck: l(x: -22), .head: l(x: -16, y: 8),
      ],
      support: .both, feet: [.left: FootAim(out: 18), .right: FootAim(out: 22)],
      reaches: [
        Reach(
          side: .left,
          wrist: { s in s.joint(.leftLowerLeg) + Vec3(-0.04 * s.leg, 0.03 * s.leg, 0.15 * s.leg) },
          elbow: { _ in normalize(Vec3(0.3, -1, -0.2)) }),
        Reach(
          side: .right,
          wrist: { s in s.joint(.rightLowerLeg) + Vec3(0.04 * s.leg, 0.03 * s.leg, 0.16 * s.leg) },
          elbow: { _ in normalize(Vec3(-0.3, -1, -0.2)) }),
      ],
      steps: [
        foot(.left, x: 0.2, z: 0.28, drop: 0.28, knee: normalize(forward + out(.left) * 0.4)),
        foot(.right, x: 0.22, z: 0.22, drop: 0.28, knee: normalize(forward + out(.right) * 0.45)),
      ])
  }

  /// 보이지 않는 벽(뒤)에 등·어깨를 대고, 골반이 어깨보다 앞으로 나와 사선 C가 된다. 오른발로 디디고 왼발바닥은 벽에 댄다.
  static var leanOnWall: PosePreset {
    PosePreset(
      turns: merged(
        [
          .hips: l(x: -16, y: 4), .spine: l(x: -6), .chest: l(x: 8, z: -3), .neck: l(x: 12),
          .head: l(x: 8, y: 12, z: -5),
          .leftUpperLeg: l(x: 8, z: 8), .leftLowerLeg: l(x: 112), .leftFoot: l(x: 30),
        ],
        hanging(.left, out: 12, swing: 14, elbow: 10),
        hanging(.right, out: 14, swing: 10, elbow: 14)),
      support: .right, feet: [.right: FootAim(out: 16)],
      steps: [foot(.right, x: 0.1, z: 0.5, drop: 0.98)])
  }

  /// 팔짱: 왼발에 무게를 싣고, 팔뚝을 가슴 앞에 접어 닫는다(오른팔이 위). 고개를 살짝 기울인다.
  static var crossArms: PosePreset {
    PosePreset(
      turns: [
        .hips: l(y: 6, z: 5), .spine: l(z: -4), .chest: l(x: -2, y: -6, z: -5), .neck: l(z: 3),
        .head: l(x: -2, y: 8, z: 6),
      ],
      support: .left, toeBend: [.right: 12],
      feet: [.left: FootAim(out: 8), .right: FootAim(heel: 12, out: 18)],
      reaches: [
        Reach(
          side: .right,
          wrist: { s in
            s.front(
              .chest, x: s.shoulderX(.left) * 0.5, y: s.lines.guide.chest - 0.08, ahead: 0.24 * s.w)
          },
          elbow: { s in s.dir(.chest, normalize(Vec3(-0.6, -1, 0.4))) }),
        Reach(
          side: .left,
          wrist: { s in
            s.front(
              .chest, x: s.shoulderX(.right) * 0.55, y: s.lines.guide.chest - 0.2, ahead: 0.1 * s.w)
          },
          elbow: { s in s.dir(.chest, normalize(Vec3(0.6, -1, 0.4))) }),
      ],
      steps: [
        foot(.left, x: 0, z: 0, balance: true),
        foot(.right, x: 0.18, z: 0.1, drop: 0.92, knee: normalize(forward + out(.right) * 0.4)),
      ])
  }

  /// 손 흔들기: 왼발에 무게(콘트라포스토), 오른팔을 굽혀 손을 어깨 위로 들고 손바닥을 앞으로. 고개는 그쪽으로.
  static var wave: PosePreset {
    PosePreset(
      turns: merged(
        [
          .hips: l(y: 4, z: 6), .spine: l(z: -4), .chest: l(y: -4, z: -6), .neck: l(y: -6),
          .head: l(x: -4, y: -10, z: -4),
        ],
        hanging(.left, out: 10, swing: 4, elbow: 14)),
      support: .left, hands: [.right: .open], toeBend: [.right: 14],
      feet: [.left: FootAim(out: 8), .right: FootAim(heel: 14, out: 12)],
      reaches: [
        Reach(
          side: .right,
          wrist: { s in
            s.at(
              .chest,
              Vec3(
                s.shoulderX(.right) - 0.32 * s.arm, s.lines.shoulder + 0.55 * s.arm, 0.15 * s.arm))
          },
          elbow: { s in s.dir(.chest, normalize(Vec3(-0.6, -1, 0))) },
          aim: { _ in .fingers(normalize(up - Vec3(0.2, 0, 0)), palm: forward) })
      ],
      steps: [
        foot(.left, x: 0, z: 0, balance: true),
        foot(.right, x: 0.16, z: 0.06, drop: 0.92),
      ])
  }

  /// 뒤돌아보기: 얼굴이 「방향」을 보게 두고 몸을 반대로 돌린다 — 방향 0°에서 등을 보이며 왼쪽 어깨 너머로 카메라를 돌아본다.
  /// 멈춰 서서 돌아보는 순간이라 곧게 편 오른다리에 체중을 싣고, 왼다리는 무릎을 풀어 발볼로 딛는다.
  /// 몸통·목·머리가 나눠 돌아 합이 골반의 돈 각도와 같다(−115 + 20 + 30 + 30 + 35 = 0).
  static var lookBack: PosePreset {
    PosePreset(
      turns: [
        .hips: l(y: -115), .spine: l(y: 20), .chest: l(y: 30), .neck: l(y: 30),
        .head: l(x: -4, y: 35),
        .leftUpperLeg: l(x: -10, z: 4), .leftLowerLeg: l(x: 18), .leftFoot: l(x: 8),
        .rightUpperLeg: r(z: 3), .rightLowerLeg: r(x: 2), .rightFoot: r(x: -2),
        .leftUpperArm: l(x: 12, z: -80), .leftLowerArm: l(y: -14),
        .rightUpperArm: r(x: -8, z: -78), .rightLowerArm: r(y: -22),
      ], support: .right, toeBend: [.left: 25], contacts: [.plant(.left)])
  }

  /// 가리키기: 오른팔을 앞 위로 곧게 뻗어 가리키고, 상체와 고개도 그쪽으로 기운다. 팔만 돌리면 손바닥이 바닥을 보고 엄지가 몸
  /// 쪽으로 눕는다 — 손목을 긴 축으로 35° 돌려 엄지를 위로 세운다. 무게는 내디딘 앞발(오른발), 왼손은 허리에 얹는다.
  static var point: PosePreset {
    PosePreset(
      turns: [
        .hips: l(y: 6), .spine: l(x: 3, y: 4), .chest: l(x: 3, y: 10), .neck: l(y: -4),
        .head: l(x: -4, y: -14),
        .rightUpperArm: r(y: -62, z: 18), .rightLowerArm: r(y: -4), .rightHand: r(x: -35),
      ],
      support: .right, hands: [.right: .point], toeBend: [.left: 14],
      feet: [.right: FootAim(out: 6), .left: FootAim(heel: 14, out: 14)],
      reaches: [onHip(.left, fist: false)],
      steps: [
        foot(.right, x: 0.08, z: 0.18), foot(.left, x: 0.12, z: -0.14, drop: 0.93),
      ])
  }
}
