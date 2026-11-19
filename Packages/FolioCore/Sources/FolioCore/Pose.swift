import Foundation
import simd

/// 모션 하나의 자세: 뼈마다 부모 축 기준 회전과, 어느 발로 디디는지.
struct PosePreset {
  enum Support { case left, right, both }

  let turns: [Bone: Rotation]
  let support: Support
  /// 두 발이 모두 바닥에서 뜨는 자세(점프).
  let airborne: Bool
  /// 디딤발이 아닌 발도 바닥에 닿는 자세(걷기·휘두르기·돌아보기·가리키기).
  let plantsBoth: Bool
  /// 손 모양(명세 「손」). 적지 않은 손은 힘을 뺀 손(느슨히 굽힘)이다.
  let hands: [Side: HandShape]
  /// 발가락을 위로 젖힌 각(도). 발볼로 딛거나 땅을 박차는 발만 적는다.
  let toeBend: [Side: Double]

  init(
    turns: [Bone: Rotation], support: Support, airborne: Bool = false, plantsBoth: Bool = false,
    hands: [Side: HandShape] = [:], toeBend: [Side: Double] = [:]
  ) {
    self.turns = turns
    self.support = support
    self.airborne = airborne
    self.plantsBoth = plantsBoth
    self.hands = hands
    self.toeBend = toeBend
  }
}

// 오른쪽 뼈는 왼쪽과 거울상이라 y·z 회전 부호만 뒤집는다 — 프리셋을 「왼쪽 팔이라면」으로 같은 숫자로 적으려고.
private func l(x: Double = 0, y: Double = 0, z: Double = 0) -> Rotation {
  rotation(x: x, y: y, z: z)
}

private func r(x: Double = 0, y: Double = 0, z: Double = 0) -> Rotation {
  rotation(x: x, y: -y, z: -z)
}

// 손 모양: 달리기는 가볍게 쥔 주먹, 휘두르기는 무기를 쥔 주먹, 점프는 벌려 올린 편 손, 가리키기는 오른손 검지만 편 손.
// 발가락 젖힘: 걷기·달리기·휘두르기의 뒷발은 땅을 박차며, 돌아보기의 왼발은 발볼로 딛어 발가락이 젖혀진다.
// 각도 읽는 법(왼쪽 기준): 팔은 z −80이면 옆에 내린 것, x −면 앞으로·+면 뒤로 흔든 것, 아래팔 y −면 팔꿈치를 굽힌 것,
// 손 x −면 손목을 긴 축으로 돌려 엄지를 위로 세운 것.
// 다리는 x −면 허벅지를 앞으로 든 것, 아래다리 x +면 무릎을 굽힌 것, 발 x +면 발끝을 내린 것.
// 몸통·머리는 x +면 앞으로 숙임, y +면 왼쪽으로 돎. 값은 그리기 보조용이라 약속에 들지 않는다.
func preset(_ motion: Motion) -> PosePreset {
  switch motion {
  case .stand:
    return PosePreset(
      turns: [
        .head: l(x: 2),
        .leftUpperArm: l(x: -3, z: -78), .rightUpperArm: r(x: -3, z: -78),
        .leftLowerArm: l(y: -12), .rightLowerArm: r(y: -12),
        .leftUpperLeg: l(z: 2), .rightUpperLeg: r(z: 2),
        .leftFoot: l(y: 8), .rightFoot: r(y: 8),
      ], support: .both)
  case .walk:
    // 앞발 뒤꿈치가 닿는 순간 — 팔은 다리와 엇갈려 흔든다.
    return PosePreset(
      turns: [
        .hips: l(y: -6), .spine: l(x: 4), .chest: l(y: 10), .neck: l(y: -2), .head: l(y: -2),
        .leftUpperLeg: l(x: -24), .leftLowerLeg: l(x: 6), .leftFoot: l(x: -4),
        .rightUpperLeg: r(x: 16), .rightLowerLeg: r(x: 30), .rightFoot: r(x: -12),
        .leftUpperArm: l(x: 20, z: -80), .leftLowerArm: l(y: -15),
        .rightUpperArm: r(x: -24, z: -80), .rightLowerArm: r(y: -35),
      ], support: .left, plantsBoth: true, toeBend: [.right: 20])
  case .run:
    // 뒷발로 바닥을 밀고 앞 무릎을 높이 끌어 올린 순간.
    return PosePreset(
      turns: [
        .hips: l(x: 6, y: -10), .spine: l(x: 6), .chest: l(x: 4, y: 16), .neck: l(x: -6),
        .head: l(x: -6, y: -6),
        .leftUpperLeg: l(x: -75), .leftLowerLeg: l(x: 100), .leftFoot: l(x: 25),
        .rightUpperLeg: r(x: 22), .rightLowerLeg: r(x: 18), .rightFoot: r(x: 12),
        .leftUpperArm: l(x: 50, z: -78), .leftLowerArm: l(y: -85),
        .rightUpperArm: r(x: -55, z: -78), .rightLowerArm: r(y: -95),
      ], support: .right, hands: [.left: .fist, .right: .fist], toeBend: [.right: 30])
  case .jumpReady:
    // 뛰기 직전: 엉덩이·무릎을 깊이 접어 웅크리고 상체를 앞으로 숙이며, 두 팔을 몸 뒤로 크게 젖힌다. 얼굴은 뛸 쪽(앞)을 본다.
    // 두 발은 바닥에 평평하게 딛는다 — 발목을 정강이가 기운 만큼 되돌린다(−70 + 115 − 45 = 0).
    return PosePreset(
      turns: [
        .spine: l(x: 22), .chest: l(x: 18), .neck: l(x: -18), .head: l(x: -20),
        .leftUpperLeg: l(x: -70, z: 4), .rightUpperLeg: r(x: -70, z: 4),
        .leftLowerLeg: l(x: 115), .rightLowerLeg: r(x: 115),
        .leftFoot: l(x: -45, y: 6), .rightFoot: r(x: -45, y: 6),
        .leftUpperArm: l(x: 60, z: -78), .rightUpperArm: r(x: 60, z: -78),
        .leftLowerArm: l(y: -14), .rightLowerArm: r(y: -14),
      ], support: .both)
  case .jump:
    // 두 팔을 비스듬히 벌려 올리고 무릎을 접은 채 떠 있다. 손이 머리 끝 높이쯤이라 전신 샷에서 잘리지 않는다.
    return PosePreset(
      turns: [
        .spine: l(x: -6), .chest: l(x: -6), .head: l(x: -12),
        .leftUpperLeg: l(x: -40, z: 4), .leftLowerLeg: l(x: 75), .leftFoot: l(x: 30),
        .rightUpperLeg: r(x: 5, z: 4), .rightLowerLeg: r(x: 70), .rightFoot: r(x: 35),
        .leftUpperArm: l(x: -20, z: 28), .rightUpperArm: r(x: -20, z: 28),
        .leftLowerArm: l(y: -25), .rightLowerArm: r(y: -25),
      ], support: .left, airborne: true, hands: [.left: .open, .right: .open])
  case .sit:
    // 보이지 않는 의자: 허벅지는 수평, 정강이는 수직, 손은 허벅지 위.
    return PosePreset(
      turns: [
        .spine: l(x: -4), .chest: l(x: 6), .neck: l(x: 4), .head: l(x: -2),
        .leftUpperLeg: l(x: -88, z: 5), .rightUpperLeg: r(x: -88, z: 5),
        .leftLowerLeg: l(x: 82), .rightLowerLeg: r(x: 82),
        .leftFoot: l(x: 6), .rightFoot: r(x: 6),
        .leftUpperArm: l(x: -28, z: -80), .rightUpperArm: r(x: -28, z: -80),
        .leftLowerArm: l(y: -58), .rightLowerArm: r(y: -58),
      ], support: .both)
  case .swing:
    // 두 손으로 왼쪽으로 크게 휘두르고 난 순간 — 골반·허리·가슴이 같은 쪽으로 비틀리고 두 팔이 옆으로 길게 뻗는다.
    // 다리는 골반이 돈 만큼 되돌려(y) 발이 처음 디딘 방향에 남게 하고, 뒷발은 뒤꿈치를 들어 돈다.
    return PosePreset(
      turns: [
        .hips: l(y: 30), .spine: l(x: 6, y: 15), .chest: l(y: 20, z: -8), .neck: l(y: -15),
        .head: l(x: 4, y: -25),
        .leftUpperLeg: l(x: -28, y: -30, z: 12), .leftLowerLeg: l(x: 32), .leftFoot: l(x: -4),
        .rightUpperLeg: r(x: 20, y: 30, z: 12), .rightLowerLeg: r(x: 34), .rightFoot: r(x: 0),
        .leftUpperArm: l(y: -70, z: -8), .leftLowerArm: l(y: -10),
        .rightUpperArm: r(y: -130, z: -8), .rightLowerArm: r(y: -15),
      ], support: .left, plantsBoth: true, hands: [.left: .fist, .right: .fist],
      toeBend: [.right: 30])
  case .lookBack:
    // 얼굴이 「방향」을 보게 두고 몸을 반대로 돌린다 — 방향 0°에서 등을 보이며 왼쪽 어깨 너머로 카메라를 돌아본다.
    // 멈춰 서서 돌아보는 순간이라 곧게 편 오른다리에 체중을 싣고, 왼다리는 무릎을 풀어 발볼로 딛는다.
    // 몸통·목·머리가 나눠 돌아 합이 골반의 돈 각도와 같다(−115 + 20 + 30 + 30 + 35 = 0).
    return PosePreset(
      turns: [
        .hips: l(y: -115), .spine: l(y: 20), .chest: l(y: 30), .neck: l(y: 30),
        .head: l(x: -4, y: 35),
        .leftUpperLeg: l(x: -10, z: 4), .leftLowerLeg: l(x: 18), .leftFoot: l(x: 8),
        .rightUpperLeg: r(z: 3), .rightLowerLeg: r(x: 2), .rightFoot: r(x: -2),
        .leftUpperArm: l(x: 12, z: -80), .leftLowerArm: l(y: -14),
        .rightUpperArm: r(x: -8, z: -78), .rightLowerArm: r(y: -22),
      ], support: .right, plantsBoth: true, toeBend: [.left: 25])
  case .point:
    // 오른팔을 앞 위로 곧게 뻗어 가리키고, 고개도 그쪽을 본다. 팔만 돌리면 손바닥이 바닥을 보고 엄지가 몸 쪽으로 눕는다 —
    // 손목을 긴 축으로 35° 돌려 엄지를 위로 세운다(손바닥은 아래 안쪽). 사람이 가리킬 때의 손목이 이쯤이다.
    return PosePreset(
      turns: [
        .spine: l(y: 4), .chest: l(y: 10), .neck: l(y: -4), .head: l(x: -4, y: -14),
        .rightUpperArm: r(y: -62, z: 18), .rightLowerArm: r(y: -4), .rightHand: r(x: -35),
        .leftUpperArm: l(x: 6, z: -76), .leftLowerArm: l(y: -18),
        .rightUpperLeg: r(x: -14, z: 3), .rightLowerLeg: r(x: 8), .rightFoot: r(x: -2, y: 6),
        .leftUpperLeg: l(x: 2, z: 2), .leftLowerLeg: l(x: 10), .leftFoot: l(x: -6, y: 10),
      ], support: .left, plantsBoth: true, hands: [.right: .point])
  }
}

extension Skeleton {
  /// 모션 자세를 잡고 발을 바닥에 맞춘다. 점프는 바닥에서 띄운다.
  func pose(_ motion: Motion) -> PosedBody {
    let p = preset(motion)
    var turns = p.turns
    if p.plantsBoth, p.support != .both {
      let support: Side = p.support == .left ? .left : .right
      plant(support == .left ? .right : .left, level: support, turns: &turns)
    }
    let body = posed(turns)
    let lowest = min(body.lowestSole(.left), body.lowestSole(.right))
    // 다리 길이에 묶어야 3등신이든 9등신이든 같은 정도로 떠 보인다.
    let lift = p.airborne ? lines.crotch * 0.3 : 0
    return body.transformed(
      rotation: Rotation(diagonal: Vec3(1, 1, 1)), offset: Vec3(0, lift - lowest, 0))
  }
}

extension Skeleton {
  /// 디딤발이 아닌 발의 무릎 굽힘을 고쳐 두 발바닥 높이를 맞춘다. 등신마다 다리에 견준 발 길이가 달라서
  /// 프리셋 각도만으로는 어느 등신에서는 뜨고 어느 등신에서는 바닥을 뚫는다. 무릎만 돌리므로 뼈 길이는 그대로다.
  private func plant(_ side: Side, level support: Side, turns: inout [Bone: Rotation]) {
    let knee = LimbChain(kind: .leg, side: side).bones[1]
    let base = turns[knee] ?? Rotation(diagonal: Vec3(1, 1, 1))
    let bent = atan2(base.columns.1.z, base.columns.1.y) * 180 / .pi
    func gap(_ extra: Double) -> Double {
      var t = turns
      t[knee] = base * rotationX(extra * .pi / 180)
      let body = posed(t)
      return body.lowestSole(side) - body.lowestSole(support)
    }
    // 처음 각도에서 2°씩 양쪽으로 넓혀 가며 부호가 바뀌는 첫 구간을 찾는다(처음 각도에 가장 가까운 근).
    // 무릎은 펴진 데(0°)부터 90°까지만 본다.
    let start = (0.0, gap(0))
    var bracket: ((Double, Double), (Double, Double))?
    var (below, above) = (start, start)
    for step in 1...45 where bracket == nil {
      let d = Double(step) * 2
      if d <= 90 - bent {
        let next = (d, gap(d))
        if (next.1 <= 0) != (above.1 <= 0) { bracket = (above, next) }
        above = next
      }
      if bracket == nil, d <= bent {
        let next = (-d, gap(-d))
        if (next.1 <= 0) != (below.1 <= 0) { bracket = (next, below) }
        below = next
      }
    }
    guard let (lo, hi) = bracket else { return }
    // 근을 찾는 함수는 f > 0 쪽에서 f ≤ 0 쪽으로 좁히므로, 발이 더 높은 쪽을 앞에 둔다.
    let (high, low) = lo.1 > 0 ? (lo.0, hi.0) : (hi.0, lo.0)
    let extra = findRoot(gap, between: high, and: low, tolerance: 1e-12)
    turns[knee] = base * rotationX(extra * .pi / 180)
  }
}

extension PosedBody {
  /// 몸 전체를 세로축으로 돌린다. 0 = 카메라(+z)를 봄, 90 = 화면 왼쪽(−x)을 봄.
  func turned(yaw degrees: Double) -> PosedBody {
    transformed(rotation: rotationY(-degrees * .pi / 180), offset: Vec3(0, 0, 0))
  }
}
