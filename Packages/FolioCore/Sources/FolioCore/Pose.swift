import Foundation
import simd

/// 모션 하나의 자세(명세 6단계 「포즈 라이브러리」). 뼈마다 부모 축 기준 회전(정운동학)에 더해, 손목을 몸의 어느 자리에 둘지
/// (팔 역운동학), 발바닥을 바닥과 나란히 둘지, 바닥에 함께 닿아야 하는 점을 적는다 — 등신·체형마다 팔다리와 몸통의 길이 비가
/// 달라서, 각도만 적으면 어느 등신에서는 손이 허리를 뚫고 어느 등신에서는 발이 뜨기 때문이다.
struct PosePreset {
  enum Support { case left, right, both }

  /// 무엇이 바닥을 정하는지.
  enum Ground {
    /// 디딤발(`support`)의 가장 낮은 발바닥이 바닥이다.
    case feet
    /// 두 발이 모두 뜬다. 가장 낮은 발바닥이 가랑이 높이 × `lift` 위에 있다.
    case air(lift: Double)
    /// 이 점이 바닥이다(바닥에 앉기, 무릎 꿇기).
    case point(ContactPoint)
  }

  var turns: [Bone: Rotation]
  /// 행동선이 끝나는 발 — 무게를 실은 발.
  var support: Support
  var ground: Ground = .feet
  /// 손 모양(명세 「손」). 적지 않은 손은 힘을 뺀 손(느슨히 굽힘)이다.
  var hands: [Side: HandShape] = [:]
  /// 발가락을 위로 젖힌 각(도). 발볼로 딛거나 땅을 박차는 발만 적는다.
  var toeBend: [Side: Double] = [:]
  /// 발바닥을 바닥과 나란히(또는 뒤꿈치를 든 채) 둘 발. 적지 않은 발은 `turns`의 발목 각도 그대로다.
  var feet: [Side: FootAim] = [:]
  /// 바닥에 함께 닿아야 하는 점과, 그렇게 맞추려고 돌릴 관절. 적은 순서대로 맞춘다.
  var contacts: [Contact] = []
  /// 손목을 둘 자리(팔 역운동학). 적은 팔은 `turns`의 위팔·아래팔 각도를 덮어쓴다. 적은 순서대로 푼다 —
  /// 두 손으로 쥐는 자세는 나중 손이 먼저 손의 자리를 읽는다.
  var reaches: [Reach] = []
  /// 발목을 둘 자리(다리 역운동학). 적은 다리는 `turns`의 허벅지·정강이 각도를 덮어쓴다 — 자세(스탠스)는 두 발의 자리로
  /// 적어야 골반을 돌리거나 기울여도 발이 바닥의 같은 자리에 남는다.
  var steps: [Step] = []

  var airborne: Bool {
    if case .air = ground { return true }
    return false
  }
}

/// 바닥에 닿는 점.
enum ContactPoint: Sendable, Equatable {
  /// 그 발의 가장 낮은 발바닥 점(뒤꿈치·발볼·발끝).
  case sole(Side)
  /// 무릎 겉면의 가장 낮은 점(무릎 꿇기).
  case knee(Side)
  /// 엉덩이(골반 그릇 아래 뒤쪽) — 바닥에 앉기.
  case seat
}

/// 바닥에 닿게 맞출 점 하나: `joint`를 그 로컬 `axis` 둘레로 더 돌려 `point`의 높이를 바닥에 맞춘다.
struct Contact {
  enum Axis { case x, y, z }

  let point: ContactPoint
  let joint: Bone
  let axis: Axis
  /// 처음 각도에서 더 돌릴 수 있는 범위(도). nil이면 무릎으로 보고 굽힘 0°~`kneeLimit` 안에서만 돌린다.
  let range: ClosedRange<Double>?

  /// 무릎을 굽히는 정도까지 넣은 무릎 굽힘 상한.
  static let kneeLimit = 150.0

  /// 디딤발이 아닌 발을 무릎 굽힘으로 바닥에 맞춘다.
  static func plant(_ side: Side) -> Contact {
    Contact(
      point: .sole(side), joint: LimbChain(kind: .leg, side: side).bones[1], axis: .x, range: nil)
  }

  static func turn(_ joint: Bone, _ axis: Axis, to point: ContactPoint, within degrees: Double = 60)
    -> Contact
  {
    Contact(point: point, joint: joint, axis: axis, range: -degrees...degrees)
  }
}

/// 바닥과 나란히 둘 발. 발끝 방향은 무릎이 향한 쪽(무릎 경첩에 수직)을 따른다 — 발목이 비틀려 보이지 않게.
struct FootAim {
  /// 뒤꿈치를 든 각(도, 발끝을 내린 쪽 +). 0이면 발바닥이 바닥과 나란하다.
  var heel = 0.0
  /// 발끝을 무릎이 향한 쪽에서 바깥으로 더 돌린 각(도).
  var out = 0.0
}

/// 손의 방향(월드). 손등·손바닥을 어디로 둘지 손끝 또는 엄지 쪽 방향과 함께 정한다.
enum HandAim {
  /// 손목 → 손끝 방향과 손바닥이 보는 쪽.
  case fingers(Vec3, palm: Vec3)
  /// 엄지 쪽 방향(쥔 손의 손잡이가 나가는 쪽)과 손바닥이 보는 쪽.
  case thumb(Vec3, palm: Vec3)
}

/// 손목을 둘 자리. 자리와 팔꿈치 방향은 몸통·다리 자세를 잡은 뒤의 몸(`PoseSpace`)에서 읽는다.
struct Reach {
  let side: Side
  let wrist: (PoseSpace) -> Vec3
  /// 팔꿈치가 나갈 쪽(월드 방향). 팔이 굽는 면을 정한다.
  let elbow: (PoseSpace) -> Vec3
  /// 손의 방향. nil이면 아래팔을 따라가고 `turns`의 손 각도만큼 더 돈다.
  var aim: ((PoseSpace) -> HandAim)? = nil
}

/// 발목을 둘 자리. 자리와 무릎 방향은 몸통 자세를 잡은 뒤의 몸(`PoseSpace`, 바닥은 아직 모름)에서 읽는다.
struct Step {
  let side: Side
  let ankle: (PoseSpace) -> Vec3
  /// 무릎이 나갈 쪽(월드 방향). 발끝도 이쪽을 따른다.
  let knee: (PoseSpace) -> Vec3
  /// 바닥에 디딘 발 — 가장 낮은 발바닥이 바닥 높이에 오게 발목 자리를 위아래로 맞춘다.
  var planted = true
  /// 무게를 혼자 받는 발 — 발바닥 가운데(뒤꿈치와 발볼 사이)가 무게중심 바로 아래에 오게 발목 자리를 옆·앞뒤로 맞춘다.
  var balance = false
}

/// 팔을 뻗기 전의 몸과 바닥. 자리는 쉬는 자세 좌표(머리 배수)로 적고 뼈에 붙여 옮긴다 — 등신이 달라도 같은 자리를 가리키게.
struct PoseSpace {
  let body: PosedBody
  /// 바닥 높이(아직 바닥에 맞춰 옮기기 전 좌표).
  let floor: Double

  var skeleton: Skeleton { body.skeleton }
  var w: Double { skeleton.width }
  var lines: HeightLines { skeleton.lines }
  var torso: Double { lines.shoulder - lines.crotch }
  var size: TorsoSize { skeleton.torsoSize }

  /// 쉬는 자세의 한 점(절대 좌표)을 그 뼈와 함께 움직인 위치.
  func at(_ bone: Bone, _ rest: Vec3) -> Vec3 { body.attached(rest, to: bone) }

  /// 그 뼈 축에서 본 방향.
  func dir(_ bone: Bone, _ v: Vec3) -> Vec3 { body.rotation[bone] * v }

  func joint(_ bone: Bone) -> Vec3 { body.joint(bone) }

  /// 어깨 관절 중심의 x(한쪽).
  func shoulderX(_ side: Side) -> Double {
    skeleton.rest[LimbChain(kind: .arm, side: side).bones[0]].x
  }

  /// 몸통 가운데 앞면 — 높이 `y`(쉬는 자세)에서 가슴·허리·골반 겉면이 앞으로 나온 거리.
  func frontDepth(at y: Double) -> Double {
    let t = size
    let ribBottom = t.ribCenter - t.ribHalfHeight
    if y >= ribBottom { return t.rib((y - ribBottom) / (2 * t.ribHalfHeight)).b }
    if y <= t.pelvisRim {
      return t.pelvis((y - t.pelvisBottom) / (t.pelvisRim - t.pelvisBottom)).b
    }
    return 0.33 * w * (0.7 + 0.3 * skeleton.volume.ribDepth)
  }

  /// 몸통 옆면 — 높이 `y`(쉬는 자세)에서 가슴·허리·골반의 반폭.
  func sideWidth(at y: Double) -> Double {
    let t = size
    let ribBottom = t.ribCenter - t.ribHalfHeight
    let waist = (0.42 * w + skeleton.shift.torso(at: 0.35)) * skeleton.volume.waist
    if y >= ribBottom + 0.4 * t.ribHalfHeight {
      return t.rib((y - ribBottom) / (2 * t.ribHalfHeight)).a
    }
    if y <= t.pelvisRim - 0.1 * torso {
      return t.pelvis((y - t.pelvisBottom) / (t.pelvisRim - t.pelvisBottom)).a
    }
    return waist
  }

  /// 두 고관절의 가운데.
  var hipCenter: Vec3 { (joint(.leftUpperLeg) + joint(.rightUpperLeg)) / 2 }

  /// 서 있을 때 고관절에서 발목까지의 높이 — 스탠스를 다리 길이의 몫으로 적는 단위.
  var leg: Double { skeleton.rest[.leftUpperLeg].y - skeleton.rest[.leftFoot].y }

  /// 고관절 가운데에서 다리 길이의 몫으로 잰 발목 자리(월드 축). `drop`은 내려간 높이의 몫이라 1보다 작으면 무릎이 굽는다.
  func stance(x: Double, z: Double, drop: Double) -> Vec3 {
    hipCenter + Vec3(x, -drop, z) * leg
  }

  /// 팔 길이(어깨 관절 → 손목).
  var arm: Double {
    let b = LimbChain(kind: .arm, side: .left).bones
    return length(skeleton.rest[b[2]] - skeleton.rest[b[0]])
  }

  /// 어깨에서 `direction` 쪽으로 팔을 거의 곧게(`straight` 몫만큼) 뻗은 손목 자리.
  func extend(_ side: Side, toward direction: Vec3, straight: Double = 0.97) -> Vec3 {
    joint(LimbChain(kind: .arm, side: side).bones[0]) + normalize(direction) * arm * straight
  }

  /// 몸통 앞면에서 `ahead`만큼 앞의 점(쉬는 자세 높이 `y`, 옆 `x`).
  func front(_ bone: Bone, x: Double = 0, y: Double, ahead: Double) -> Vec3 {
    at(bone, Vec3(x, y, frontDepth(at: y) + ahead))
  }

  /// 머리에 붙은 점: 머리 끝에서 `below`만큼 아래, 머리 축에서 앞으로 `z`, 옆으로 `x`.
  func face(x: Double = 0, below: Double, z: Double) -> Vec3 {
    at(.head, Vec3(x, lines.heads - below, z))
  }

  /// 어깨 관절 가운데.
  var shoulders: Vec3 { (joint(.leftUpperArm) + joint(.rightUpperArm)) / 2 }

  /// 손 길이(손목 → 가운뎃손가락 끝).
  var hand: Double { skeleton.handSize.length }
  /// 손목 굵기의 반 — 손바닥이 몸이나 바닥에 닿을 때 손목 중심이 겉면에서 떨어진 거리.
  var wristRadius: Double { skeleton.radii(.leftHand).0 }
}

// 오른쪽 뼈는 왼쪽과 거울상이라 y·z 회전 부호만 뒤집는다 — 프리셋을 「왼쪽 팔이라면」으로 같은 숫자로 적으려고.
func l(x: Double = 0, y: Double = 0, z: Double = 0) -> Rotation {
  rotation(x: x, y: y, z: z)
}

func r(x: Double = 0, y: Double = 0, z: Double = 0) -> Rotation {
  rotation(x: x, y: -y, z: -z)
}

/// 왼쪽 기준으로 적은 회전을 `side`쪽으로.
func side(_ side: Side, x: Double = 0, y: Double = 0, z: Double = 0) -> Rotation {
  side == .left ? l(x: x, y: y, z: z) : r(x: x, y: y, z: z)
}

extension Side {
  var opposite: Side { self == .left ? .right : .left }
}

// MARK: - 자세 잡기

extension Skeleton {
  /// 모션 자세를 잡고 바닥에 맞춘다. 점프·체공은 바닥에서 띄운다.
  func pose(_ motion: Motion) -> PosedBody { pose(preset(motion)) }

  func pose(_ p: PosePreset) -> PosedBody {
    var turns = p.turns
    func body(_ t: [Bone: Rotation]) -> PosedBody {
      var b = posed(t)
      b.toeBend = p.toeBend
      guard !p.steps.isEmpty else {
        for (side, aim) in p.feet { b.level(side, aim) }
        return b
      }
      let space = PoseSpace(body: b, floor: 0)
      let goals = p.steps.map { (step: $0, ankle: $0.ankle(space), knee: $0.knee(space)) }
      var ankles = goals.map(\.ankle)
      var straight = Array(repeating: false, count: goals.count)
      // 다리가 닿지 않는 자리는 같은 앞뒤·옆 자리에서 다리를 곧게 편 높이로 올린다 — 무릎을 편 스탠스를 다리 길이의 몫으로
      // 적으면 등신마다 조금씩 닿지 않기 때문이다. 곧게 편 발은 더 내려갈 수 없으므로 바닥을 정할 때 따로 본다.
      func place(_ i: Int) {
        let side = goals[i].step.side
        let leg = LimbChain(kind: .leg, side: side).bones
        let hip = b.joint(leg[0])
        let reach =
          (length(rest[leg[1]] - rest[leg[0]]) + length(rest[leg[2]] - rest[leg[1]])) * (1 - 1e-6)
        var d = ankles[i] - hip
        straight[i] = length(d) >= reach
        if straight[i] {
          let across = d.x * d.x + d.z * d.z
          if across < reach * reach { d.y = -(reach * reach - across).squareRoot() }
          ankles[i] = hip + d
        }
        b.step(side, ankle: ankles[i], knee: goals[i].knee, foot: t[leg[2]] ?? Rotation(1))
        if let aim = p.feet[side] { b.level(side, aim) }
      }
      for (side, aim) in p.feet where !p.steps.contains(where: { $0.side == side }) {
        b.level(side, aim)
      }
      for i in goals.indices { place(i) }
      // 디딘 발의 높이와 무게를 받는 발의 자리는 발 모양(뒤꿈치 듦)과 몸 전체의 무게중심에 따라 정해지므로 몇 번 되풀어 맞춘다.
      // 마지막 두 번은 높이만 맞춘다 — 무게중심을 따라 디딤발이 옮겨 가면 바닥 높이가 아주 조금 바뀌기 때문이다.
      for round in 0..<7 {
        var level = floor(b)
        for (i, goal) in goals.enumerated() where goal.step.planted && straight[i] {
          level = max(level, b.lowestSole(goal.step.side))
        }
        for (i, goal) in goals.enumerated() {
          let side = goal.step.side
          if goal.step.balance, round < 5 {
            let soles = b.soles(side)
            let middle = (soles[0] + soles[1]) / 2
            let com = b.centerOfMass
            ankles[i] += Vec3(com.x - middle.x, 0, com.z - middle.z)
          }
          if goal.step.planted { ankles[i].y -= b.lowestSole(side) - level }
          place(i)
        }
      }
      return b
    }
    func floor(_ b: PosedBody) -> Double {
      switch p.ground {
      case .feet:
        switch p.support {
        case .left: return b.lowestSole(.left)
        case .right: return b.lowestSole(.right)
        case .both: return min(b.lowestSole(.left), b.lowestSole(.right))
        }
      case .air: return min(b.lowestSole(.left), b.lowestSole(.right))
      case .point(let point): return b.height(point)
      }
    }
    for contact in p.contacts {
      solve(contact, turns: &turns) { t in
        let b = body(t)
        return b.height(contact.point) - floor(b)
      }
    }
    var b = body(turns)
    let level = floor(b)
    for reach in p.reaches {
      let space = PoseSpace(body: b, floor: level)
      let hand = LimbChain(kind: .arm, side: reach.side).bones[2]
      b.reach(
        reach.side, wrist: reach.wrist(space), elbow: reach.elbow(space),
        aim: reach.aim?(space), twist: turns[hand] ?? Rotation(1))
    }
    // 다리 길이에 묶어야 3등신이든 9등신이든 같은 정도로 떠 보인다.
    var lift = 0.0
    if case .air(let height) = p.ground { lift = lines.crotch * height }
    return b.transformed(rotation: Rotation(1), offset: Vec3(0, lift - level, 0))
  }

  /// `contact.joint`를 더 돌려 `gap`(그 점 높이 − 바닥)을 0으로 만든다. 처음 각도에서 2°씩 양쪽으로 넓혀 가며 부호가 바뀌는
  /// 첫 구간을 찾는다(처음 각도에 가장 가까운 근). 회전만 바꾸므로 뼈 길이는 그대로다.
  private func solve(
    _ contact: Contact, turns: inout [Bone: Rotation], gap measure: ([Bone: Rotation]) -> Double
  ) {
    let base = turns[contact.joint] ?? Rotation(1)
    func turn(_ degrees: Double) -> Rotation {
      let a = degrees * .pi / 180
      switch contact.axis {
      case .x: return rotationX(a)
      case .y: return rotationY(a)
      case .z: return rotationZ(a)
      }
    }
    let range: ClosedRange<Double>
    if let given = contact.range {
      range = given
    } else {
      // 무릎은 펴진 데(0°)부터 상한까지만 본다.
      let bent = atan2(base.columns.1.z, base.columns.1.y) * 180 / .pi
      range = -bent...(Contact.kneeLimit - bent)
    }
    func gap(_ extra: Double) -> Double {
      var t = turns
      t[contact.joint] = base * turn(extra)
      return measure(t)
    }
    let start = (0.0, gap(0))
    var bracket: ((Double, Double), (Double, Double))?
    var (below, above) = (start, start)
    var best = start
    let steps = Int((max(range.upperBound, -range.lowerBound) / 2).rounded(.up))
    for step in 1...max(steps, 1) where bracket == nil {
      let d = Double(step) * 2
      if d <= range.upperBound {
        let next = (d, gap(d))
        if abs(next.1) < abs(best.1) { best = next }
        if (next.1 <= 0) != (above.1 <= 0) { bracket = (above, next) }
        above = next
      }
      if bracket == nil, -d >= range.lowerBound {
        let next = (-d, gap(-d))
        if abs(next.1) < abs(best.1) { best = next }
        if (next.1 <= 0) != (below.1 <= 0) { bracket = (next, below) }
        below = next
      }
    }
    guard let (lo, hi) = bracket else {
      // 닿지 않으면 가장 가까이 간 각도에 둔다.
      turns[contact.joint] = base * turn(best.0)
      return
    }
    // 근을 찾는 함수는 f > 0 쪽에서 f ≤ 0 쪽으로 좁히므로, 점이 더 높은 쪽을 앞에 둔다.
    let (high, low) = lo.1 > 0 ? (lo.0, hi.0) : (hi.0, lo.0)
    let extra = findRoot(gap, between: high, and: low, tolerance: 1e-12)
    turns[contact.joint] = base * turn(extra)
  }
}

extension PosedBody {
  /// 몸 전체를 세로축으로 돌린다. 0 = 카메라(+z)를 봄, 90 = 화면 왼쪽(−x)을 봄.
  func turned(yaw degrees: Double) -> PosedBody {
    transformed(rotation: rotationY(-degrees * .pi / 180), offset: Vec3(0, 0, 0))
  }

  /// 바닥에 닿는 점의 높이.
  func height(_ point: ContactPoint) -> Double {
    switch point {
    case .sole(let side): return lowestSole(side)
    case .knee(let side):
      let knee = LimbChain(kind: .leg, side: side).bones[1]
      return joint(knee).y - skeleton.kneeRadius
    case .seat: return seat.map(\.y).min()!
    }
  }

  /// 엉덩이가 바닥에 닿는 점들: 골반 그릇 아래쪽 뒤 절반.
  var seat: [Vec3] {
    let t = skeleton.torsoSize
    var points: [Vec3] = []
    for k in [0.0, 0.15, 0.3, 0.45] {
      let y = t.pelvisBottom + (t.pelvisRim - t.pelvisBottom) * k
      let section = t.pelvis(k)
      for angle in stride(from: -Double.pi, through: 0, by: .pi / 6) {
        let x = section.a * cos(angle)
        let z = section.b * sin(angle) * (1 + skeleton.volume.glute)
        points.append(attached(Vec3(x, y, z), to: .hips))
      }
    }
    return points
  }

  /// 발바닥을 바닥과 나란히 둔다(발목만 돌리므로 발 원점과 다른 뼈는 그대로다).
  mutating func level(_ side: Side, _ aim: FootAim) {
    let chain = LimbChain(kind: .leg, side: side).bones
    let hinge = rotation[chain[1]] * Vec3(1, 0, 0)
    var forward = cross(hinge, Vec3(0, 1, 0))
    if length(forward) < 1e-6 { forward = rotation[.hips] * Vec3(0, 0, 1) }
    forward.y = 0
    forward = normalize(forward)
    let out = aim.out * .pi / 180 * side.sign
    forward = rotationY(out) * forward
    let lateral = cross(Vec3(0, 1, 0), forward)
    let flat = Rotation(columns: (lateral, Vec3(0, 1, 0), forward))
    rotation[chain[2]] = flat * rotationX(aim.heel * .pi / 180)
  }

  /// 팔 역운동학: 손목을 `target`에, 팔꿈치를 `pole` 쪽으로. 위팔·아래팔 길이는 그대로이고, 닿지 않으면 그쪽으로 곧게 뻗는다.
  /// 아래팔은 쉬는 자세와 같은 경첩(위팔의 로컬 y축)으로만 굽힌다 — 팔꿈치가 옆으로 꺾여 보이지 않게.
  mutating func reach(
    _ side: Side, wrist target: Vec3, elbow pole: Vec3, aim: HandAim?, twist: Rotation
  ) {
    let b = LimbChain(kind: .arm, side: side).bones
    let s = skeleton
    let shoulder = origin[b[0]]
    let l1 = length(s.rest[b[1]] - s.rest[b[0]])
    let l2 = length(s.rest[b[2]] - s.rest[b[1]])
    let d = target - shoulder
    let distance = length(d)
    let dir = distance > 1e-9 ? d / distance : rotation[.chest] * Vec3(side.sign, 0, 0)
    let span = min(max(distance, abs(l1 - l2) + 1e-6), (l1 + l2) * (1 - 1e-9))
    let a = (l1 * l1 - l2 * l2 + span * span) / (2 * span)
    let h = max(l1 * l1 - a * a, 0).squareRoot()
    var p = pole - dir * dot(pole, dir)
    if length(p) < 1e-9 { p = perpendiculars(dir).0 }
    p = normalize(p)
    let elbow = shoulder + dir * a + p * h
    let wrist = shoulder + dir * span
    let u = normalize(elbow - shoulder)
    let v = normalize(wrist - elbow)
    var z = v - u * dot(u, v)
    z = length(z) < 1e-9 ? -p : normalize(z)
    let bend = acos(min(max(dot(u, v), -1), 1))
    let x = side == .left ? u : -u
    let upper = Rotation(columns: (x, cross(z, x), z))
    let lower = upper * rotationY(side == .left ? -bend : bend)
    rotation[b[0]] = upper
    rotation[b[1]] = lower
    origin[b[1]] = elbow
    origin[b[2]] = elbow + v * l2
    if let aim {
      rotation[b[2]] = handRotation(side, aim)
    } else {
      rotation[b[2]] = lower * twist
    }
  }

  /// 다리 역운동학: 발목을 `target`에, 무릎을 `pole` 쪽으로. 허벅지·정강이 길이는 그대로이고, 닿지 않으면 그쪽으로 곧게 뻗는다.
  /// 쉬는 자세의 다리는 무릎·발목 쪽으로 조금 모여 있어(곧은 세로가 아니어서) 그 기울기만큼 되돌려 맞춘다 — 그래야 그린 허벅지·
  /// 정강이 끝이 관절 자리에 꼭 닿는다. 발은 정강이를 따라가고 `foot`(발목의 로컬 회전)만큼 더 돈다.
  mutating func step(_ side: Side, ankle target: Vec3, knee pole: Vec3, foot: Rotation) {
    let b = LimbChain(kind: .leg, side: side).bones
    let s = skeleton
    let hip = origin[b[0]]
    let r1 = s.rest[b[1]] - s.rest[b[0]]
    let r2 = s.rest[b[2]] - s.rest[b[1]]
    let (l1, l2) = (length(r1), length(r2))
    let d = target - hip
    let distance = length(d)
    let dir = distance > 1e-9 ? d / distance : Vec3(0, -1, 0)
    let span = min(max(distance, abs(l1 - l2) + 1e-6), (l1 + l2) * (1 - 1e-9))
    let a = (l1 * l1 - l2 * l2 + span * span) / (2 * span)
    let h = max(l1 * l1 - a * a, 0).squareRoot()
    var p = pole - dir * dot(pole, dir)
    if length(p) < 1e-9 { p = perpendiculars(dir).0 }
    p = normalize(p)
    let knee = hip + dir * a + p * h
    let u = normalize(knee - hip)
    let v = normalize(hip + dir * span - knee)
    var k = u * dot(u, v) - v
    k = length(k) < 1e-9 ? p : normalize(k)
    let bend = acos(min(max(dot(u, v), -1), 1))
    // 다리 축(−y)과 무릎 앞(z)을 맞춘 틀. 정강이 앞은 무릎이 굽은 만큼 허벅지 앞에서 돈다.
    func frame(_ axis: Vec3, _ front: Vec3) -> Rotation {
      Rotation(columns: (cross(-axis, front), -axis, front))
    }
    func rest(_ v: Vec3) -> Rotation { frame(normalize(v), Vec3(0, 0, 1)) }
    let shinFront = u * sin(bend) + k * cos(bend)
    rotation[b[0]] = frame(u, k) * rest(r1).transpose
    rotation[b[1]] = frame(v, shinFront) * rest(r2).transpose
    origin[b[1]] = knee
    origin[b[2]] = knee + v * l2
    rotation[b[2]] = rotation[b[1]] * foot
  }

  /// 손의 월드 회전. 손 로컬 축(왼손 a = +x, 오른손 a = −x, t = +z, n = −y — `HandDetail`)을 원하는 방향에 맞춘다.
  func handRotation(_ side: Side, _ aim: HandAim) -> Rotation {
    var a: Vec3
    var n: Vec3
    var t: Vec3
    switch aim {
    case .fingers(let fingers, let palm):
      a = normalize(fingers)
      n = normalize(palm - a * dot(palm, a))
      t = side == .left ? cross(n, a) : cross(a, n)
    case .thumb(let thumb, let palm):
      t = normalize(thumb)
      n = normalize(palm - t * dot(palm, t))
      a = side == .left ? cross(t, n) : cross(n, t)
    }
    return Rotation(columns: (side == .left ? a : -a, -n, t))
  }

  /// 몸의 무게중심(몸 덩어리별 질량 몫의 가중 평균). 그리기 보조로 무게가 어느 발 위에 있는지 볼 때 쓴다.
  var centerOfMass: Vec3 {
    let s = skeleton
    let t = s.torsoSize
    var sum = Vec3(0, 0, 0)
    var total = 0.0
    func add(_ p: Vec3, _ m: Double) {
      sum += p * m
      total += m
    }
    add(headCenter, 0.081)
    add(attached(Vec3(0, t.ribCenter, 0), to: .chest), 0.216)
    add(attached(Vec3(0, (t.ribCenter - t.ribHalfHeight + t.pelvisRim) / 2, 0), to: .spine), 0.139)
    add(attached(Vec3(0, (t.pelvisBottom + t.pelvisRim) / 2, 0), to: .hips), 0.142)
    for side in Side.allCases {
      let arm = LimbChain(kind: .arm, side: side).bones
      let leg = LimbChain(kind: .leg, side: side).bones
      add(joint(arm[0]) + (joint(arm[1]) - joint(arm[0])) * 0.44, 0.028)
      add(joint(arm[1]) + (joint(arm[2]) - joint(arm[1])) * 0.43, 0.016)
      add((joint(arm[2]) + handTip(side)) / 2, 0.006)
      add(joint(leg[0]) + (joint(leg[1]) - joint(leg[0])) * 0.43, 0.1)
      add(joint(leg[1]) + (joint(leg[2]) - joint(leg[1])) * 0.43, 0.0465)
      add((heelCenter(side) + toe(side)) / 2, 0.0145)
    }
    return sum / total
  }
}

extension Skeleton {
  /// 무릎 겉면의 반지름 — 허벅지 끝과 정강이 시작 면의 굵기.
  var kneeRadius: Double { 0.14 * width * volume.girth }
}

// MARK: - 모션별 자세

// 각도 읽는 법(왼쪽 기준, 오른쪽은 `r`이 거울로 뒤집는다):
// 팔은 z −80이면 옆에 내린 것, x −면 앞으로·+면 뒤로 흔든 것, 아래팔 y −면 팔꿈치를 굽힌 것, 손 x −면 손목을 긴 축으로 돌려
// 엄지를 위로 세운 것. 다리는 x −면 허벅지를 앞으로 든 것, z +면 바깥으로 벌린 것, 아래다리 x +면 무릎을 굽힌 것,
// 발 x +면 발끝을 내린 것. 몸통·머리는 x +면 앞으로 숙임, y +면 왼쪽으로 돎, z +면 오른쪽으로 기욺(왼 골반이 올라감).
// 값은 그리기 보조용이라 약속에 들지 않는다. 포즈는 분류별 파일(`PoseBasic`·`PoseFight`·`PoseDaily`·`PoseEmotion`)에 있다.
func preset(_ motion: Motion) -> PosePreset {
  switch motion {
  case .attention: Poses.attention
  case .stand: Poses.stand
  case .handsOnHips: Poses.handsOnHips
  case .walk: Poses.walk
  case .run: Poses.run
  case .runPassing: Poses.runPassing
  case .runFlight: Poses.runFlight
  case .jumpReady: Poses.jumpReady
  case .takeoff: Poses.takeoff
  case .jump: Poses.jump
  case .heroLanding: Poses.heroLanding
  case .fightingStance: Poses.fightingStance
  case .punchWindup: Poses.punchWindup
  case .straightPunch: Poses.straightPunch
  case .energyCharge: Poses.energyCharge
  case .frontKick: Poses.frontKick
  case .sideKick: Poses.sideKick
  case .roundhouseKick: Poses.roundhouseKick
  case .swordMiddle: Poses.swordMiddle
  case .swordHigh: Poses.swordHigh
  case .swordShoulder: Poses.swordShoulder
  case .headStrike: Poses.headStrike
  case .swing: Poses.swing
  case .thrust: Poses.thrust
  case .highGuard: Poses.highGuard
  case .overheadBlock: Poses.overheadBlock
  case .sit: Poses.sit
  case .hugKnees: Poses.hugKnees
  case .squat: Poses.squat
  case .leanOnWall: Poses.leanOnWall
  case .crossArms: Poses.crossArms
  case .wave: Poses.wave
  case .lookBack: Poses.lookBack
  case .point: Poses.point
  case .joy: Poses.joy
  case .despair: Poses.despair
  case .surprise: Poses.surprise
  case .think: Poses.think
  case .anger: Poses.anger
  case .shy: Poses.shy
  }
}

/// 포즈 40개. 분류별 파일이 이 이름공간에 하나씩 더한다.
enum Poses {}
