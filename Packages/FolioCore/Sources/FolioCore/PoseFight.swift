import Foundation
import simd

// 싸움 15 — 맨손·발차기·칼. 상대는 앞(+z)에 있다. 오소독스(왼발 앞) 자세가 기본이고, 칼은 그리지 않고 쥔 손과 팔 자리로만 보인다.
extension Poses {
  /// 두 손으로 쥔 칼자루. `center`는 두 손 가운데, `blade`는 손잡이 끝 → 칼끝 방향. 오른손이 칼날 쪽, 왼손이 손잡이 끝 쪽이고,
  /// 두 손 사이는 주먹 하나쯤이다. 칼자루가 주먹을 엄지 쪽으로 꿰뚫으므로 엄지 쪽을 칼끝으로 둔다.
  static func grip(
    center: @escaping (PoseSpace) -> Vec3, blade: @escaping (PoseSpace) -> Vec3,
    palm: @escaping (PoseSpace, Side) -> Vec3, elbow: @escaping (PoseSpace, Side) -> Vec3
  ) -> [Reach] {
    func reach(_ side: Side) -> Reach {
      func aim(_ s: PoseSpace) -> (t: Vec3, n: Vec3, a: Vec3) {
        let t = normalize(blade(s))
        let p = palm(s, side)
        let n = normalize(p - t * dot(p, t))
        return (t, n, side == .left ? cross(t, n) : cross(n, t))
      }
      return Reach(
        side: side,
        wrist: { s in
          let (t, n, a) = aim(s)
          let along = (side == .right ? 0.5 : -0.5) * 1.05 * s.hand
          // 칼자루는 손목에서 손 길이의 1/3쯤 손끝 쪽, 손바닥 쪽으로 조금 들어간 자리를 지난다.
          return center(s) + t * along - a * (0.33 * s.hand) - n * (0.08 * s.hand)
        },
        elbow: { elbow($0, side) },
        aim: { s in
          let (t, n, _) = aim(s)
          return .thumb(t, palm: n)
        })
    }
    return [reach(.right), reach(.left)]
  }

  static func guardFist(_ side: Side, x: Double, below: Double, z: Double) -> Reach {
    Reach(
      side: side, wrist: { $0.face(x: x * side.sign, below: below, z: z) },
      elbow: { s in s.dir(.chest, normalize(out(side) * 0.35 - up)) },
      aim: { s in .fingers(s.dir(.head, normalize(up + forward * 0.6)), palm: -out(side)) })
  }

  /// 오소독스: 왼발 앞, 발은 어깨보다 조금 넓게, 뒷발 45°, 무게 50/50(발볼), 앞주먹은 턱~광대 높이 앞, 뒷주먹은 턱, 팔꿈치를 붙임.
  static var fightingStance: PosePreset {
    PosePreset(
      turns: [
        .hips: l(y: -30), .spine: l(x: 4, y: -6), .chest: l(x: 2, y: -6), .neck: l(y: 22),
        .head: l(x: 8, y: 16),
      ],
      support: .both, hands: [.left: .fist, .right: .fist], toeBend: [.left: 6, .right: 14],
      feet: [.left: FootAim(heel: 6), .right: FootAim(heel: 14)],
      reaches: [
        guardFist(.left, x: 0.15, below: 0.72, z: 1.15),
        guardFist(.right, x: 0.22, below: 0.92, z: 0.55),
      ],
      steps: [
        foot(.left, x: 0.03, z: 0.28, drop: 0.95, knee: normalize(forward - out(.left) * 0.1)),
        foot(.right, x: 0.2, z: -0.22, drop: 0.95, knee: normalize(forward + out(.right))),
      ])
  }

  /// 만화식 예비동작: 가슴을 상대 반대로 비틀고 뒷주먹을 어깨 뒤로 당긴다. 무게는 뒷다리, 앞팔은 상대 쪽으로 뻗어 균형을 잡는다.
  static var punchWindup: PosePreset {
    PosePreset(
      turns: [
        .hips: l(y: -45), .spine: l(x: -4, y: -15), .chest: l(x: -6, y: -25, z: 4),
        .neck: l(y: 35), .head: l(x: 6, y: 35),
      ],
      support: .right, hands: [.left: .open, .right: .fist], toeBend: [.right: 10],
      feet: [.left: FootAim(), .right: FootAim(heel: 6, out: 20)],
      reaches: [
        Reach(
          side: .right,
          wrist: { s in
            s.at(.chest, Vec3(s.shoulderX(.right) * 1.15, s.lines.shoulder + 0.25, -0.4 * s.w))
          },
          elbow: { s in s.dir(.chest, normalize(Vec3(-0.6, -0.7, -0.5))) },
          aim: { s in .fingers(normalize(forward + up * 0.2), palm: Vec3(1, 0, 0)) }),
        Reach(
          side: .left, wrist: { $0.extend(.left, toward: Vec3(0.05, 0.15, 1), straight: 0.9) },
          elbow: { _ in normalize(Vec3(0.5, -1, 0)) },
          aim: { _ in .fingers(normalize(forward + up * 0.25), palm: normalize(Vec3(-0.3, -0.6, 1)))
          }),
      ],
      steps: [
        foot(.left, x: 0.06, z: 0.44, drop: 0.98, knee: forward),
        foot(.right, x: 0.18, z: -0.06, drop: 0.88, knee: normalize(forward + out(.right) * 0.8)),
      ])
  }

  /// 스트레이트(크로스): 뒷발 → 골반 → 어깨 → 주먹 순서로 돌아 오른팔이 상대 쪽으로 곧게 뻗는다. 뒷발 뒤꿈치가 들려 바깥으로
  /// 돌고, 손등이 위, 턱은 뒷어깨 뒤. 왼주먹은 턱을 지킨다.
  static var straightPunch: PosePreset {
    PosePreset(
      turns: [
        .hips: l(y: 25), .spine: l(x: 4, y: 10), .chest: l(x: 6, y: 18), .neck: l(y: -24),
        .head: l(x: 8, y: -20),
      ],
      support: .left, hands: [.left: .fist, .right: .fist], toeBend: [.right: 40],
      feet: [.left: FootAim(), .right: FootAim(heel: 40)],
      reaches: [
        Reach(
          side: .right,
          wrist: { s in
            let shoulder = s.joint(.rightUpperArm)
            let target = Vec3(s.hipCenter.x, s.lines.chin + 0.1, shoulder.z + 3 * s.arm)
            return s.extend(.right, toward: target - shoulder, straight: 0.99)
          },
          elbow: { _ in normalize(Vec3(-1, -0.4, 0)) },
          aim: { s in
            let shoulder = s.joint(.rightUpperArm)
            let target = Vec3(s.hipCenter.x, s.lines.chin + 0.1, shoulder.z + 3 * s.arm)
            return .fingers(target - shoulder, palm: -up)
          }),
        guardFist(.left, x: 0.22, below: 0.75, z: 0.42),
      ],
      steps: [
        foot(.left, x: 0.04, z: 0.38, drop: 0.9, knee: forward),
        foot(.right, x: 0.2, z: -0.36, drop: 0.99, knee: normalize(forward + out(.right) * 0.3)),
      ])
  }

  /// 넓고 낮은 스탠스에서 가슴을 뒤로 비틀고, 두 손을 뒤쪽 골반 옆에 모아 공을 쥐듯 감싼다. 고개는 상대를 본다.
  static var energyCharge: PosePreset {
    PosePreset(
      turns: [
        .hips: l(y: -25), .spine: l(x: 10, y: -12), .chest: l(y: -18), .neck: l(x: -6, y: 28),
        .head: l(x: -4, y: 25),
      ],
      support: .both, hands: [.left: .relaxed, .right: .relaxed],
      feet: [.left: FootAim(out: 10), .right: FootAim(out: 25)],
      reaches: [
        Reach(
          side: .right,
          wrist: { s in
            let y = s.size.pelvisRim + 0.1 * s.torso
            return s.at(.hips, Vec3(-(s.sideWidth(at: y) + 0.35 * s.hand), y, -0.25 * s.w))
          },
          elbow: { s in s.dir(.hips, normalize(Vec3(-0.6, -0.2, -1))) },
          aim: { s in .fingers(s.dir(.hips, normalize(Vec3(-0.4, 0, 1))), palm: up) }),
        Reach(
          side: .left,
          wrist: { s in
            s.joint(.rightHand) + Vec3(0, 0.7 * s.hand, 0) + s.dir(.hips, Vec3(0, 0, 0.1 * s.hand))
          },
          elbow: { s in s.dir(.chest, normalize(Vec3(0.2, -1, 0.8))) },
          aim: { s in .fingers(s.dir(.hips, normalize(Vec3(-0.4, 0, 1))), palm: -up) }),
      ],
      steps: [
        foot(.left, x: 0.32, z: 0.28, drop: 0.8, knee: normalize(forward + out(.left) * 0.4)),
        foot(.right, x: 0.36, z: -0.22, drop: 0.8, knee: normalize(forward * 0.6 + out(.right))),
      ])
  }

  /// 앞차기: 무릎을 허리보다 높이 올렸다가 발볼로 곧게 뻗는다(발가락을 젖힌다). 디딤 무릎은 살짝 굽히고 상체는 살짝 뒤로.
  static var frontKick: PosePreset {
    PosePreset(
      turns: [
        .hips: l(x: -10), .spine: l(x: -4), .chest: l(x: -2), .neck: l(x: 6), .head: l(x: 6),
        .rightUpperLeg: r(x: -82), .rightLowerLeg: r(x: 8), .rightFoot: r(x: -18),
      ],
      support: .left, hands: [.left: .fist, .right: .fist], toeBend: [.right: 50],
      feet: [.left: FootAim(out: 20)],
      reaches: [
        guardFist(.left, x: 0.25, below: 0.75, z: 0.6),
        guardFist(.right, x: 0.3, below: 1.05, z: 0.5),
      ],
      steps: [foot(.left, x: 0, z: 0, drop: 0.94, balance: true)])
  }

  /// 옆차기: 골반을 옆으로 돌려 오른 골반이 상대를 보고, 발·무릎·골반·어깨가 한 줄로 뻗는다. 상체는 반대로 기울어 Y자.
  /// 디딤발은 180° 돌아 뒤꿈치가 상대 쪽이다.
  static var sideKick: PosePreset {
    PosePreset(
      turns: [
        .hips: l(y: 90, z: -10), .spine: l(z: -20), .chest: l(z: -12), .neck: l(y: -40, z: 10),
        .head: l(y: -45, z: 14),
        .rightUpperLeg: r(x: -8, z: 82), .rightLowerLeg: r(x: 4), .rightFoot: r(x: -14),
        .rightUpperArm: r(x: -40, z: -50), .rightLowerArm: r(y: -95),
        .leftUpperArm: l(x: 20, z: -55), .leftLowerArm: l(y: -100),
      ],
      support: .left, hands: [.left: .fist, .right: .fist], feet: [.left: FootAim()],
      steps: [foot(.left, x: 0, z: 0, drop: 0.95, knee: -forward, balance: true)])
  }

  /// 돌려차기: 차는 쪽 골반이 상대를 보도록 몸을 넘기고, 정강이·발등이 수평으로 돈다. 디딤발은 볼로 서서 135° 넘게 돌았고,
  /// 팔은 반대로 흔든다.
  static var roundhouseKick: PosePreset {
    PosePreset(
      turns: [
        .hips: l(x: 5, y: 75, z: -25), .spine: l(z: -10), .chest: l(y: -10, z: -8),
        .neck: l(y: -38, z: 8), .head: l(y: -30, z: 14),
        .rightUpperLeg: r(x: -15, z: 75), .rightLowerLeg: r(x: 18), .rightFoot: r(x: 45),
        .leftUpperArm: l(x: 30, z: -30), .leftLowerArm: l(y: -40),
        .rightUpperArm: r(x: -40, z: -60), .rightLowerArm: r(y: -110),
      ],
      support: .left, hands: [.left: .fist, .right: .fist], toeBend: [.left: 22],
      feet: [.left: FootAim(heel: 22)],
      steps: [
        foot(.left, x: 0, z: 0, drop: 0.95, knee: normalize(Vec3(0.7, 0, -0.7)), balance: true)
      ])
  }

  /// 칼을 쥔 두 팔꿈치: 아래로, 조금 바깥.
  static func swordElbow(_ s: PoseSpace, _ side: Side) -> Vec3 {
    normalize(out(side) * 0.5 - up)
  }

  /// 중단: 오른발 앞, 왼 뒤꿈치 듦, 두 발 모두 앞, 골반 정면. 손은 배꼽 높이 앞, 칼끝은 상대 눈높이(위로 비스듬히).
  static var swordMiddle: PosePreset {
    PosePreset(
      turns: [.spine: l(x: 2), .head: l(x: 2)],
      support: .both, hands: [.left: .fist, .right: .fist], toeBend: [.left: 18],
      feet: [.left: FootAim(heel: 18), .right: FootAim()],
      reaches: grip(
        center: { s in s.front(.hips, y: s.lines.guide.waist + 0.05 * s.torso, ahead: 1.25 * s.hand)
        },
        blade: { _ in normalize(forward + up * 0.42) },
        palm: { _, side in normalize(-up - out(side) * 0.4) }, elbow: swordElbow),
      steps: [
        foot(.right, x: 0.05, z: 0.25, drop: 0.97, knee: forward),
        foot(.left, x: 0.06, z: -0.22, drop: 0.99, knee: forward),
      ])
  }

  /// 상단: 왼발 앞. 칼을 머리 위에 뒤로 비스듬히 들고, 가슴을 열고 팔꿈치를 높게 벌린다.
  static var swordHigh: PosePreset {
    PosePreset(
      turns: [.chest: l(x: -6), .neck: l(x: -2), .head: l(x: -4)],
      support: .both, hands: [.left: .fist, .right: .fist], toeBend: [.right: 15],
      feet: [.left: FootAim(), .right: FootAim(heel: 15, out: 6)],
      reaches: grip(
        center: { s in s.face(below: -0.35, z: 0.35) },
        blade: { _ in normalize(Vec3(-0.15, 0.7, -0.7)) },
        palm: { _, _ in forward },
        elbow: { _, side in normalize(out(side) + up * 0.3 - forward * 0.2) }),
      steps: [
        foot(.left, x: 0.05, z: 0.25, drop: 0.97, knee: forward),
        foot(.right, x: 0.08, z: -0.22, drop: 0.99, knee: normalize(forward + out(.right) * 0.3)),
      ])
  }

  /// 팔상: 왼발 앞. 칼을 오른 어깨 옆에 거의 세로로 세우고, 손은 어깨 높이.
  static var swordShoulder: PosePreset {
    PosePreset(
      turns: [
        .hips: l(y: -12), .spine: l(y: -4), .chest: l(y: -8), .neck: l(y: 10),
        .head: l(x: 2, y: 12),
      ],
      support: .both, hands: [.left: .fist, .right: .fist], toeBend: [.right: 12],
      feet: [.left: FootAim(), .right: FootAim(heel: 12, out: 10)],
      reaches: grip(
        center: { s in
          s.front(
            .chest, x: s.shoulderX(.right) * 0.7, y: s.lines.shoulder - 0.05, ahead: 1.1 * s.hand)
        },
        blade: { s in s.dir(.chest, normalize(Vec3(-0.12, 1, -0.28))) },
        palm: { s, _ in s.dir(.chest, normalize(Vec3(1, 0, 0.3))) },
        elbow: { s, side in
          s.dir(
            .chest, side == .left ? normalize(Vec3(-0.2, -1, 0.3)) : normalize(Vec3(-0.6, -1, 0)))
        }),
      steps: [
        foot(.left, x: 0.05, z: 0.25, drop: 0.97, knee: forward),
        foot(.right, x: 0.1, z: -0.22, drop: 0.99, knee: normalize(forward + out(.right) * 0.4)),
      ])
  }

  /// 머리치기: 오른발로 크게 내디디며 두 팔을 앞으로 뻗어 칼날이 머리 높이에서 수평이 된다. 상체는 곧게, 뒷발이 따라붙는다.
  static var headStrike: PosePreset {
    PosePreset(
      turns: [.hips: l(x: 4), .spine: l(x: 2), .head: l(x: 2)],
      support: .right, hands: [.left: .fist, .right: .fist], toeBend: [.left: 35],
      feet: [.left: FootAim(heel: 35), .right: FootAim()],
      reaches: grip(
        center: { s in s.front(.chest, y: s.lines.shoulder + 0.1, ahead: 0.78 * s.arm) },
        blade: { _ in normalize(forward + up * 0.06) },
        palm: { _, side in normalize(-up - out(side) * 0.3) }, elbow: swordElbow),
      steps: [
        foot(.right, x: 0.04, z: 0.52, drop: 0.9, knee: forward),
        foot(.left, x: 0.06, z: -0.45, drop: 0.99, knee: forward),
      ])
  }

  /// 사선베기: 오른 어깨 위에서 내려온 칼날이 몸 앞을 지나 왼쪽 아래에서 끝난다. 골반이 돌고, 앞무릎이 힘을 받고, 머리 높이는
  /// 그대로다. 무게는 두 발 사이.
  static var swing: PosePreset {
    PosePreset(
      turns: [
        .hips: l(y: 30), .spine: l(x: 10, y: 12), .chest: l(x: 6, y: 12), .neck: l(y: -26),
        .head: l(x: 10, y: -22),
      ],
      support: .both, hands: [.left: .fist, .right: .fist], toeBend: [.left: 20],
      feet: [.left: FootAim(heel: 20, out: 10), .right: FootAim()],
      reaches: grip(
        center: { s in s.shoulders + normalize(Vec3(0.5, -0.78, 0.6)) * s.arm * 0.9 },
        blade: { _ in normalize(Vec3(0.55, -0.45, 0.7)) },
        palm: { _, _ in normalize(Vec3(-0.3, -1, 0.3)) },
        elbow: { _, side in normalize(out(side) - up) }),
      steps: [
        foot(.right, x: 0.1, z: 0.3, drop: 0.88, knee: forward),
        foot(.left, x: 0.15, z: -0.32, drop: 0.97, knee: normalize(forward + out(.left) * 0.3)),
      ])
  }

  /// 찌르기: 앞다리 런지, 뒷다리는 곧게 뻗고, 두 팔은 몸 가운데선을 따라 앞으로 뻗어 칼날이 행동선을 잇는다.
  static var thrust: PosePreset {
    PosePreset(
      turns: [
        .hips: l(x: 8), .spine: l(x: 10), .chest: l(x: 2), .neck: l(x: -12), .head: l(x: -8),
      ],
      support: .right, hands: [.left: .fist, .right: .fist], toeBend: [.left: 25],
      feet: [.left: FootAim(heel: 25, out: 10), .right: FootAim()],
      reaches: grip(
        center: { s in s.shoulders + s.dir(.chest, normalize(Vec3(0, -0.3, 1))) * 0.74 * s.arm },
        blade: { _ in normalize(forward - up * 0.05) },
        palm: { _, side in normalize(-up - out(side) * 0.5) }, elbow: swordElbow),
      steps: [
        foot(.right, x: 0.05, z: 0.62, drop: 0.8, knee: forward),
        foot(.left, x: 0.1, z: -0.65, drop: 1.0, knee: normalize(forward + out(.left) * 0.3)),
      ])
  }

  /// 하이 가드: 오소독스 자세에서 두 팔뚝을 얼굴 앞에 세우고 팔꿈치는 갈비뼈에, 턱을 내리고 무릎을 더 굽힌다.
  static var highGuard: PosePreset {
    PosePreset(
      turns: [
        .hips: l(y: -20), .spine: l(x: 8, y: -4), .chest: l(x: 4, y: -4), .neck: l(x: 4, y: 14),
        .head: l(x: 14, y: 12),
      ],
      support: .both, hands: [.left: .fist, .right: .fist], toeBend: [.left: 6, .right: 14],
      feet: [.left: FootAim(heel: 6), .right: FootAim(heel: 14)],
      reaches: [
        Reach(
          side: .left, wrist: { $0.face(x: 0.13, below: 0.3, z: 0.72) },
          elbow: { s in s.dir(.chest, normalize(Vec3(0.15, -1, 0.15))) },
          aim: { s in .fingers(s.dir(.head, up), palm: s.dir(.head, -forward)) }),
        Reach(
          side: .right, wrist: { $0.face(x: -0.13, below: 0.36, z: 0.66) },
          elbow: { s in s.dir(.chest, normalize(Vec3(-0.15, -1, 0.15))) },
          aim: { s in .fingers(s.dir(.head, up), palm: s.dir(.head, -forward)) }),
      ],
      steps: [
        foot(.left, x: 0.03, z: 0.26, drop: 0.9, knee: normalize(forward - out(.left) * 0.1)),
        foot(.right, x: 0.2, z: -0.22, drop: 0.9, knee: normalize(forward + out(.right))),
      ])
  }

  /// 칼 머리 위 막기: 넓고 낮게 버티고, 오른손으로 쥔 칼을 머리 위에 수평으로 들어 왼손바닥으로 칼등을 받친다. 두 팔은 굽고
  /// 어깨를 버티며 고개를 살짝 숙인다.
  static var overheadBlock: PosePreset {
    PosePreset(
      turns: [.spine: l(x: 4), .chest: l(x: -4), .neck: l(x: 6), .head: l(x: 10, y: 4)],
      support: .both, hands: [.left: .open, .right: .fist],
      feet: [.left: FootAim(out: 20), .right: FootAim(out: 20)],
      reaches: [
        Reach(
          side: .right,
          wrist: { s in s.face(x: -0.55 * s.arm, below: -0.42, z: 0.2) },
          elbow: { _ in normalize(Vec3(-1, -0.6, 0)) },
          aim: { _ in .thumb(Vec3(1, 0, 0.1), palm: forward) }),
        Reach(
          side: .left,
          wrist: { s in s.face(x: 0.5 * s.arm, below: -0.3, z: 0.25) },
          elbow: { _ in normalize(Vec3(1, -0.6, 0)) },
          aim: { _ in .fingers(normalize(Vec3(-0.3, 0.2, 1)), palm: up) }),
      ],
      steps: [
        foot(.left, x: 0.3, z: 0.08, drop: 0.84, knee: normalize(forward + out(.left) * 0.6)),
        foot(.right, x: 0.3, z: -0.08, drop: 0.84, knee: normalize(forward + out(.right) * 0.6)),
      ])
  }
}
