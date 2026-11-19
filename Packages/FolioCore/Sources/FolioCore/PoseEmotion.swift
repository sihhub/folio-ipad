import Foundation
import simd

// 감정 6 — 열림↔닫힘, 위↔아래, 다가감↔물러남, 긴장↔느슨함으로 읽힌다.
extension Poses {
  /// 기쁨(가츠포즈): 가슴을 들고 고개를 젖히고, 팔꿈치를 굽혀 두 주먹을 끌어내린다(위로 치켜들면 공격으로 읽힌다).
  static var joy: PosePreset {
    PosePreset(
      turns: [
        .hips: l(y: 4), .spine: l(x: -6), .chest: l(x: -12, z: 3), .neck: l(x: -10),
        .head: l(x: -16, y: 6),
      ],
      support: .both, hands: [.left: .fist, .right: .fist],
      feet: [.left: FootAim(out: 10), .right: FootAim(out: 12)],
      reaches: [
        Reach(
          side: .left,
          wrist: { s in
            s.front(
              .chest, x: s.shoulderX(.left) * 0.95, y: s.lines.shoulder - 0.3, ahead: 0.36 * s.arm)
          },
          elbow: { s in s.dir(.chest, normalize(Vec3(0.4, -1, -0.8))) },
          aim: { s in .fingers(s.dir(.chest, up), palm: s.dir(.chest, normalize(Vec3(-1, 0, -0.5))))
          }),
        Reach(
          side: .right,
          wrist: { s in
            s.front(
              .chest, x: s.shoulderX(.right) * 0.9, y: s.lines.shoulder - 0.55, ahead: 0.34 * s.arm)
          },
          elbow: { s in s.dir(.chest, normalize(Vec3(-0.4, -1, -0.8))) },
          aim: { s in .fingers(s.dir(.chest, up), palm: s.dir(.chest, normalize(Vec3(1, 0, -0.5))))
          }),
      ],
      steps: [
        foot(.left, x: 0.12, z: 0.05, drop: 0.96), foot(.right, x: 0.14, z: -0.04, drop: 0.95),
      ])
  }

  /// 좌절: 두 무릎을 꿇고 두 손으로 바닥을 짚는다. 척추가 짓눌린 듯 굽고 어깨는 앞·안으로, 흉골을 내리고 고개를 떨군다.
  static var despair: PosePreset {
    PosePreset(
      turns: [
        .hips: l(x: 50), .spine: l(x: 18), .chest: l(x: 16), .neck: l(x: 22), .head: l(x: 18, y: 6),
        .leftUpperLeg: l(x: -48, z: 4), .rightUpperLeg: r(x: -40, z: 4),
        .leftLowerLeg: l(x: 100), .rightLowerLeg: r(x: 100),
        .leftFoot: l(x: -20), .rightFoot: r(x: -16),
      ],
      support: .both, ground: .point(.knee(.left)), hands: [.left: .open, .right: .open],
      toeBend: [.left: 60, .right: 60],
      contacts: [
        .turn(.rightUpperLeg, .x, to: .knee(.right), within: 20), .plant(.left), .plant(.right),
      ],
      reaches: [
        Reach(
          side: .left,
          wrist: { s in
            let shoulder = s.joint(.leftUpperArm)
            return Vec3(shoulder.x + 0.05, s.floor + 1.6 * s.wristRadius, shoulder.z + 0.12 * s.arm)
          },
          elbow: { _ in normalize(Vec3(1, 0, -0.5)) },
          aim: { _ in .fingers(normalize(Vec3(-0.2, 0, 1)), palm: -up) }),
        Reach(
          side: .right,
          wrist: { s in
            let shoulder = s.joint(.rightUpperArm)
            return Vec3(shoulder.x - 0.02, s.floor + 1.6 * s.wristRadius, shoulder.z + 0.2 * s.arm)
          },
          elbow: { _ in normalize(Vec3(-1, 0, -0.5)) },
          aim: { _ in .fingers(normalize(Vec3(0.2, 0, 1)), palm: -up) }),
      ])
  }

  /// 놀람: 앞(자극) 반대로 물러나 뒷발에 무게를 싣고 상체를 젖힌다. 두 손을 들어 손바닥을 밖으로 — 넓고 갑작스러운 모양.
  static var surprise: PosePreset {
    PosePreset(
      turns: [
        .hips: l(x: -6, y: -6), .spine: l(x: -8), .chest: l(x: -10, y: 4), .neck: l(x: 6),
        .head: l(x: 4, y: 4, z: -4),
      ],
      support: .right, hands: [.left: .open, .right: .open],
      feet: [.left: FootAim(heel: -16, out: 6), .right: FootAim(out: 18)],
      reaches: [
        Reach(
          side: .right,
          wrist: { s in
            s.front(.chest, x: -0.14 * s.arm, y: s.lines.shoulder + 0.1 * s.arm, ahead: 0.5 * s.arm)
          },
          elbow: { s in s.dir(.chest, normalize(Vec3(-1, -1, 0))) },
          aim: { _ in .fingers(normalize(up - Vec3(0.3, 0, 0)), palm: forward) }),
        Reach(
          side: .left,
          wrist: { s in
            s.front(.chest, x: 0.3 * s.arm, y: s.lines.shoulder - 0.14 * s.arm, ahead: 0.55 * s.arm)
          },
          elbow: { s in s.dir(.chest, normalize(Vec3(1, -1, 0))) },
          aim: { _ in .fingers(normalize(up + Vec3(0.4, 0, 0)), palm: forward) }),
      ],
      steps: [
        foot(.left, x: 0.08, z: 0.3, drop: 0.99, knee: forward),
        foot(.right, x: 0.18, z: -0.22, drop: 0.9, knee: normalize(forward + out(.right) * 0.4)),
      ])
  }

  /// 생각(턱 괴기): 오른손을 턱에, 그 팔꿈치를 가슴 아래로 가로지른 왼팔뚝에 얹는다. 고개는 손 쪽으로, 시선은 옆.
  static var think: PosePreset {
    PosePreset(
      turns: [
        .hips: l(y: 4, z: 5), .spine: l(x: 2, z: -3), .chest: l(x: 4, y: -6, z: -4),
        .neck: l(x: 4, y: -6), .head: l(x: 6, y: -14, z: 10),
      ],
      support: .left, toeBend: [.right: 10],
      feet: [.left: FootAim(out: 8), .right: FootAim(heel: 10, out: 14)],
      reaches: [
        Reach(
          side: .right, wrist: { s in s.face(x: -0.06, below: 1.28, z: 0.22) },
          elbow: { s in s.dir(.chest, normalize(Vec3(-0.15, -1, 0.35))) },
          aim: { s in
            .fingers(s.dir(.head, normalize(Vec3(0.1, 1, 0.2))), palm: s.dir(.head, -forward))
          }),
        Reach(
          side: .left,
          wrist: { s in
            s.joint(.rightLowerArm) + s.dir(.chest, Vec3(-0.25 * s.hand, -0.3 * s.hand, 0))
          },
          elbow: { s in s.dir(.chest, normalize(Vec3(1, -0.4, 0.2))) },
          aim: { s in .fingers(s.dir(.chest, Vec3(-1, 0, 0)), palm: up) }),
      ],
      steps: [
        foot(.left, x: 0, z: 0, balance: true),
        foot(.right, x: 0.14, z: 0.12, drop: 0.93, knee: normalize(forward + out(.right) * 0.3)),
      ])
  }

  /// 분노: 넓은 스탠스로 몸을 앞으로 기울이고, 어깨에 힘을 주고 두 주먹을 쥔다. 고개를 앞으로 내민다.
  static var anger: PosePreset {
    PosePreset(
      turns: [
        .hips: l(x: 8, y: -4), .spine: l(x: 12), .chest: l(x: 8, z: -2), .neck: l(x: -18),
        .head: l(x: -12, y: 4),
        .leftUpperArm: l(x: 18, z: -70), .leftLowerArm: l(y: -45),
        .rightUpperArm: r(x: 22, z: -68), .rightLowerArm: r(y: -50),
      ],
      support: .both, hands: [.left: .fist, .right: .fist],
      feet: [.left: FootAim(out: 14), .right: FootAim(out: 18)],
      steps: [
        foot(.left, x: 0.24, z: 0.12, drop: 0.93), foot(.right, x: 0.26, z: -0.1, drop: 0.92),
      ])
  }

  /// 수줍음: 어깨가 앞으로 처지고 팔은 몸에 붙여 두 손을 앞에 모으고, 고개를 숙여 돌린다. 무릎이 안으로 모인다.
  static var shy: PosePreset {
    PosePreset(
      turns: [
        .hips: l(y: 6, z: 5), .spine: l(x: 6), .chest: l(x: 10, z: -4), .neck: l(x: 10, y: 10),
        .head: l(x: 18, y: 14, z: -8),
      ],
      support: .left, toeBend: [.right: 16],
      feet: [.left: FootAim(out: -8), .right: FootAim(heel: 18, out: -14)],
      reaches: [
        Reach(
          side: .left,
          wrist: { s in
            s.front(.hips, x: 0.07, y: s.lines.crotch + 0.02 * s.torso, ahead: 0.18 * s.w)
          },
          elbow: { s in s.dir(.chest, normalize(Vec3(0.4, -0.3, -1))) },
          aim: { s in
            .fingers(s.dir(.hips, normalize(Vec3(-0.6, -1, 0.2))), palm: s.dir(.hips, -forward))
          }),
        Reach(
          side: .right,
          wrist: { s in s.joint(.leftHand) + s.dir(.hips, Vec3(-0.1, 0.06, 0.04)) },
          elbow: { s in s.dir(.chest, normalize(Vec3(-0.4, -0.3, -1))) },
          aim: { s in
            .fingers(s.dir(.hips, normalize(Vec3(0.6, -1, 0.3))), palm: s.dir(.hips, -forward))
          }),
      ],
      steps: [
        foot(.left, x: 0, z: 0, knee: normalize(forward - out(.left) * 0.3), balance: true),
        foot(.right, x: 0.06, z: 0.08, drop: 0.92, knee: normalize(forward - out(.right) * 0.45)),
      ])
  }
}
