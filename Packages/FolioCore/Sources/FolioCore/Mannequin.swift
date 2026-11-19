import Foundation
import simd

// 마네킹 계산은 모두 머리 높이 배수 3D 좌표로 한다: x = 캐릭터의 왼쪽, y = 위(발바닥 = 0), z = 캐릭터의 앞.
// VRM 1.0 모델 좌표와 축이 같아서, 나중에 VRM 뼈 위치를 그대로 넣어도 아래 계산이 바뀌지 않는다.
typealias Vec3 = SIMD3<Double>
typealias Rotation = simd_double3x3

/// VRM 사람형 뼈대 표준 이름(명세 「뼈대 이름」). 순서는 부모가 자식보다 먼저 오게 둔다 — 정운동학을 한 번에 돌리려고.
enum Bone: String, CaseIterable, Sendable {
  case hips, spine, chest, neck, head
  case leftUpperArm, leftLowerArm, leftHand
  case rightUpperArm, rightLowerArm, rightHand
  case leftUpperLeg, leftLowerLeg, leftFoot
  case rightUpperLeg, rightLowerLeg, rightFoot

  /// allCases 안의 자리. 뼈마다 값을 배열에 두려고 쓴다(사전보다 정운동학이 훨씬 가볍다).
  var index: Int {
    switch self {
    case .hips: 0
    case .spine: 1
    case .chest: 2
    case .neck: 3
    case .head: 4
    case .leftUpperArm: 5
    case .leftLowerArm: 6
    case .leftHand: 7
    case .rightUpperArm: 8
    case .rightLowerArm: 9
    case .rightHand: 10
    case .leftUpperLeg: 11
    case .leftLowerLeg: 12
    case .leftFoot: 13
    case .rightUpperLeg: 14
    case .rightLowerLeg: 15
    case .rightFoot: 16
    }
  }

  var parent: Bone? {
    switch self {
    case .hips: nil
    case .spine: .hips
    case .chest: .spine
    case .neck: .chest
    case .head: .neck
    case .leftUpperArm, .rightUpperArm: .chest
    case .leftLowerArm: .leftUpperArm
    case .leftHand: .leftLowerArm
    case .rightLowerArm: .rightUpperArm
    case .rightHand: .rightLowerArm
    case .leftUpperLeg, .rightUpperLeg: .hips
    case .leftLowerLeg: .leftUpperLeg
    case .leftFoot: .leftLowerLeg
    case .rightLowerLeg: .rightUpperLeg
    case .rightFoot: .rightLowerLeg
    }
  }
}

/// 뼈마다 값 하나. Bone.index 자리에 둔다.
struct BoneMap<Value> {
  var values: [Value]

  init(repeating value: Value) { values = Array(repeating: value, count: Bone.allCases.count) }

  subscript(bone: Bone) -> Value {
    get { values[bone.index] }
    set { values[bone.index] = newValue }
  }
}

extension BoneMap: Sendable where Value: Sendable {}

enum Side: CaseIterable, Sendable {
  case left, right

  /// 왼쪽이 +x라서 오른쪽은 x 부호를 뒤집는다.
  var sign: Double { self == .left ? 1 : -1 }
}

/// 팔 하나·다리 하나. 뒤쪽 판정과 원통·관절을 줄기 단위로 다룬다.
struct LimbChain: Sendable, Equatable {
  enum Kind: Sendable { case arm, leg }
  let kind: Kind
  let side: Side

  static let all: [LimbChain] = [
    LimbChain(kind: .arm, side: .left), LimbChain(kind: .arm, side: .right),
    LimbChain(kind: .leg, side: .left), LimbChain(kind: .leg, side: .right),
  ]

  /// 뿌리(어깨·고관절) → 가운데(팔꿈치·무릎) → 끝(손목·발목).
  var bones: [Bone] {
    switch (kind, side) {
    case (.arm, .left): [.leftUpperArm, .leftLowerArm, .leftHand]
    case (.arm, .right): [.rightUpperArm, .rightLowerArm, .rightHand]
    case (.leg, .left): [.leftUpperLeg, .leftLowerLeg, .leftFoot]
    case (.leg, .right): [.rightUpperLeg, .rightLowerLeg, .rightFoot]
    }
  }

  /// 몸통에서 이 줄기와 비교할 뼈 — 팔은 가슴, 다리는 골반.
  var core: Bone { kind == .arm ? .chest : .hips }
}

/// 쉬는 자세(VRM 기본처럼 팔을 옆으로 편 T자)의 뼈대. 캐릭터 비율(높이선·폭·팔·손·발)로 뼈 길이가 정해진다.
struct Skeleton: Sendable {
  let lines: HeightLines
  /// 뼈마다 시작점(관절 중심)의 쉬는 자세 위치.
  let rest: BoneMap<Vec3>
  let width: Double
  /// 몸통 덩어리를 어깨·고관절과 함께 넓히고 좁히려고 둔다.
  let shift: JointShift
  let headRadius: Double
  /// 체형·과장이 정한 몸 윤곽의 볼륨과 몸통 덩어리 크기.
  let volume: BodyVolume
  let torsoSize: TorsoSize
  /// 손·발·얼굴 비율을 정할 때 쓰는 등신 — 데포르메 체형이면 실제보다 낮은 등신처럼 손발을 뭉툭하게, 얼굴을 아래로 모은다.
  let detailHeads: Double
  /// 손끝·발끝·뒤꿈치 — 끝 뼈에는 자식이 없어서 따로 둔다(쉬는 자세 위치).
  let handTip: [Side: Vec3]
  let toe: [Side: Vec3]
  /// 발 원통의 뒤 끝(뒤꿈치 위). 발은 발목 아래에 뒤꿈치~발끝 덩어리로 그린다 — 발바닥 접점 둘을 모두 덮으려고.
  let heelCenter: [Side: Vec3]
  /// 발바닥 접점: 뒤꿈치와 발끝 아래. 발끝을 세우면(달리기·점프) 발끝 아래가 가장 낮아진다.
  let heel: [Side: Vec3]
  let toeSole: [Side: Vec3]

  /// 어깨·고관절은 `widths`(좌우 관절 중심 사이 거리)의 절반, 팔은 어깨~손목이 `armReach`, 손끝·발끝은 `hand`·`foot`.
  /// 팔다리 굵기는 등신의 폭 비율을 따른다(명세에서 고치는 값이 아니다).
  init(proportions p: ProportionSet) {
    let l = p.lines
    let w = widthScale(l.heads)
    let torso = l.shoulder - l.crotch
    let shoulderX = p.shoulderWidth / 2
    let hipX = p.hipWidth / 2
    let (reach, hand) = (p.armReach, p.hand)
    let upperArm = reach * Limbs.upperArmShare
    lines = l
    width = w
    shift = JointShift(p)
    volume = BodyVolume(p.build, exaggeration: p.exaggeration)
    torsoSize = TorsoSize(lines: l, width: w, shift: shift, volume: volume)
    detailHeads = Self.detailHeads(heads: l.heads, volume: volume)
    headRadius = Self.headRadius(heads: l.heads, volume: volume)

    // 발목 높이와 발 길이는 설정화 실루엣과 같은 식이라 두 그림의 발이 같은 크기로 보인다.
    let ankleY = l.knee * 0.16
    let heelBack = 0.2 * w
    let toeForward = p.foot - heelBack
    let (heelRadius, toeRadius) = (Self.footRadii.heel * w, Self.footRadii.toe * w)

    var rest = BoneMap(repeating: Vec3(0, 0, 0))
    rest[.hips] = Vec3(0, l.crotch + torso * 0.08, 0)
    rest[.spine] = Vec3(0, l.crotch + torso * 0.33, 0)
    rest[.chest] = Vec3(0, l.crotch + torso * 0.6, 0)
    rest[.neck] = Vec3(0, l.shoulder + (l.chin - l.shoulder) * 0.25, 0)
    // 머리 뼈는 머리 구의 아래쪽(목 위 끝)에서 돈다 — 끄덕일 때 머리가 목 위에서 돌게.
    rest[.head] = Vec3(0, l.heads - 2 * headRadius + 0.02, 0)
    var handTip: [Side: Vec3] = [:]
    var toe: [Side: Vec3] = [:]
    var heelCenter: [Side: Vec3] = [:]
    var heel: [Side: Vec3] = [:]
    var toeSole: [Side: Vec3] = [:]
    for side in Side.allCases {
      let s = side.sign
      let arm = LimbChain(kind: .arm, side: side).bones
      rest[arm[0]] = Vec3(s * shoulderX, l.shoulder, 0)
      rest[arm[1]] = Vec3(s * (shoulderX + upperArm), l.shoulder, 0)
      rest[arm[2]] = Vec3(s * (shoulderX + reach), l.shoulder, 0)
      handTip[side] = Vec3(s * (shoulderX + reach + hand), l.shoulder, 0)
      // 서 있을 때 다리가 무릎·발목 쪽으로 조금 모이게 둔다.
      let leg = LimbChain(kind: .leg, side: side).bones
      rest[leg[0]] = Vec3(s * hipX, l.crotch, 0)
      rest[leg[1]] = Vec3(s * hipX * 0.93, l.knee, 0)
      rest[leg[2]] = Vec3(s * hipX * 0.88, ankleY, 0)
      toe[side] = Vec3(s * hipX * 0.88, toeRadius, toeForward)
      heelCenter[side] = Vec3(s * hipX * 0.88, heelRadius, -heelBack)
      heel[side] = Vec3(s * hipX * 0.88, 0, -heelBack)
      toeSole[side] = Vec3(s * hipX * 0.88, 0, toeForward)
    }
    self.rest = rest
    self.handTip = handTip
    self.toe = toe
    self.heelCenter = heelCenter
    self.heel = heel
    self.toeSole = toeSole
  }

  func restPosition(_ bone: Bone) -> Vec3 { rest[bone] }

  static func detailHeads(heads: Double, volume: BodyVolume) -> Double {
    min(heads, 7 - 4 * volume.deform)
  }

  /// 애니메이션식 머리: 머리 원(두개골)은 머리 끝에서 코 밑쯤까지만 덮고 그 아래로 턱이 매달린다.
  /// 데포르메일수록 원이 커져 턱 끝 가까이까지 덮는다. 머리 끝은 그대로 등신에 닿는다.
  static func headRadius(heads: Double, volume: BodyVolume) -> Double {
    0.4 + 0.07 * stylization(heads: detailHeads(heads: heads, volume: volume))
  }

  /// 어깨세모근이 어깨 관절 중심에서 옆으로 나온 거리(폭 비율 w × 굵기의 배수). 설정화 정면 실루엣에서 잰 값이다.
  static let deltoidReach = 0.232

  /// 발 원통의 뒤꿈치·발끝 반지름(폭 비율 w의 배수). 원통 바닥이 발바닥 접점에 닿도록 축 높이도 이 값으로 정한다.
  static let footRadii = (heel: 0.09, toe: 0.055)

  /// 발볼(엄지발가락 밑동)의 자리 — 뒤꿈치에서 잰 발 길이의 몫(`FootAnatomy.toeTable`의 엄지 밑동과 같다).
  static let ballFraction = 0.73

  /// 마디 굵기(시작, 끝 반지름). 그린 팔다리 면(`ConstructionBody`)의 굵은 쪽을 따라, 카메라가 그 안으로 들어가지 않게 한다.
  func radii(_ bone: Bone) -> (Double, Double) {
    let w = width * volume.girth
    switch bone {
    case .neck: return (0.17 * width * volume.neck, 0.14 * width * volume.neck)
    case .leftUpperArm, .rightUpperArm: return (0.17 * w, 0.11 * w)
    case .leftLowerArm, .rightLowerArm: return (0.12 * w, 0.078 * w)
    case .leftHand, .rightHand: return (0.078 * w, 0.05 * w)
    case .leftUpperLeg, .rightUpperLeg: return (0.3 * w, 0.15 * w)
    case .leftLowerLeg, .rightLowerLeg: return (0.16 * w, 0.065 * w)
    // 발은 뒤꿈치 → 발끝 원통이라 시작 반지름이 뒤꿈치, 끝이 발끝이다.
    case .leftFoot, .rightFoot: return (Self.footRadii.heel * w, Self.footRadii.toe * w)
    case .hips, .spine, .chest, .head: return (0, 0)
    }
  }

  /// 관절 원 반지름 — 어깨·팔꿈치·손목·고관절·무릎·발목.
  func jointRadius(_ bone: Bone) -> Double {
    let w = width
    switch bone {
    case .leftUpperArm, .rightUpperArm: return 0.12 * w
    case .leftLowerArm, .rightLowerArm: return 0.09 * w
    case .leftHand, .rightHand: return 0.07 * w
    case .leftUpperLeg, .rightUpperLeg: return 0.15 * w
    case .leftLowerLeg, .rightLowerLeg: return 0.12 * w
    case .leftFoot, .rightFoot: return 0.085 * w
    default: return 0
    }
  }

  /// 몸통 덩어리(가슴 달걀·골반 그릇)를 감싸는 상자. 카메라가 몸 안으로 들어가지 않게 하는 부피로 쓴다.
  struct Block: Sendable {
    let bone: Bone
    let bottom: Double
    let top: Double
    let bottomHalf: (x: Double, z: Double)
    let topHalf: (x: Double, z: Double)
  }

  var blocks: [Block] {
    let t = torsoSize
    let rib = (t.ribMaxHalfWidth, t.ribHalfDepth * (1 + 0.4 * t.ribTaper))
    let pelvis = (t.pelvisHalfWidth, t.pelvisHalfDepth)
    return [
      Block(
        bone: .chest, bottom: t.ribCenter - t.ribHalfHeight, top: t.ribCenter + t.ribHalfHeight,
        bottomHalf: rib, topHalf: rib),
      Block(
        bone: .hips, bottom: t.pelvisBottom, top: t.pelvisRim, bottomHalf: pelvis, topHalf: pelvis),
    ]
  }
}

/// 자세를 잡은 뼈대. 위치와 회전은 모두 장면 3D 좌표.
struct PosedBody: Sendable {
  let skeleton: Skeleton
  var origin: BoneMap<Vec3>
  /// 쉬는 자세 축에서 지금 자세 축으로 가는 회전.
  var rotation: BoneMap<Rotation>
  /// 발가락을 위로 젖힌 각(도, `PosePreset.toeBend`). 발바닥 접점이 젖힌 발가락을 따라간다.
  var toeBend: [Side: Double] = [:]

  /// 쉬는 자세의 한 점을 그 뼈에 붙여 함께 움직인 위치.
  func attached(_ restPoint: Vec3, to bone: Bone) -> Vec3 {
    origin[bone] + rotation[bone] * (restPoint - skeleton.restPosition(bone))
  }

  func joint(_ bone: Bone) -> Vec3 { origin[bone] }

  var headCenter: Vec3 {
    let l = skeleton.lines
    return attached(Vec3(0, l.heads - skeleton.headRadius, 0), to: .head)
  }

  /// 머리 끝 — 머리 구에서 머리 뼈의 위쪽 방향 끝점.
  var headTop: Vec3 { attached(Vec3(0, skeleton.lines.heads, 0), to: .head) }

  /// 명세의 가슴선(보조선)이 몸 가운데 축과 만나는 점.
  var chestLine: Vec3 { attached(Vec3(0, skeleton.lines.guide.chest, 0), to: .chest) }

  func handTip(_ side: Side) -> Vec3 {
    attached(skeleton.handTip[side]!, to: LimbChain(kind: .arm, side: side).bones[2])
  }

  func toe(_ side: Side) -> Vec3 {
    attached(skeleton.toe[side]!, to: LimbChain(kind: .leg, side: side).bones[2])
  }

  func heelCenter(_ side: Side) -> Vec3 {
    attached(skeleton.heelCenter[side]!, to: LimbChain(kind: .leg, side: side).bones[2])
  }

  /// 발바닥이 바닥에 닿는 세 점: 뒤꿈치, 발볼(발가락 밑동 아래), 발끝. 발끝은 젖힌 발가락(`toeBend`)을 따라 들린다 —
  /// 뒤꿈치를 들고 발가락을 젖혀 발볼로 디딜 때 발끝을 바닥에 맞추면 그린 발이 뜨기 때문이다.
  func soles(_ side: Side) -> [Vec3] {
    let foot = LimbChain(kind: .leg, side: side).bones[2]
    let heel = skeleton.heel[side]!
    let tip = skeleton.toeSole[side]!
    let ball = heel + (tip - heel) * Skeleton.ballFraction
    let bend = (toeBend[side] ?? 0) * .pi / 180
    let toes = ball + rotationX(-bend) * (tip - ball)
    return [heel, ball, toes].map { attached($0, to: foot) }
  }

  func lowestSole(_ side: Side) -> Double { soles(side).map(\.y).min()! }

  /// 몸 전체를 회전한 뒤 옮긴다(먼저 돌고, 그다음 옮김).
  func transformed(rotation r: Rotation, offset: Vec3) -> PosedBody {
    var moved = self
    for bone in Bone.allCases {
      moved.origin[bone] = r * origin[bone] + offset
      moved.rotation[bone] = r * rotation[bone]
    }
    return moved
  }
}

extension Skeleton {
  /// 정운동학: 뼈마다 부모 축 기준의 회전을 받아 위치를 쌓는다. 회전이 없는 뼈는 쉬는 자세 그대로다.
  func posed(_ local: [Bone: Rotation]) -> PosedBody {
    var origin = BoneMap(repeating: Vec3(0, 0, 0))
    var rotation = BoneMap(repeating: Rotation(diagonal: Vec3(1, 1, 1)))
    for bone in Bone.allCases {
      let turn = local[bone] ?? Rotation(1)
      if let parent = bone.parent {
        origin[bone] =
          origin[parent] + rotation[parent] * (restPosition(bone) - restPosition(parent))
        rotation[bone] = rotation[parent] * turn
      } else {
        origin[bone] = restPosition(bone)
        rotation[bone] = turn
      }
    }
    return PosedBody(skeleton: self, origin: origin, rotation: rotation)
  }
}

/// 축마다 도 단위 회전. 적용 순서는 z → x → y(부모 축 기준): 팔은 z로 내리고, x로 앞뒤로 흔들고, y로 수평으로 돈다.
func rotation(x: Double = 0, y: Double = 0, z: Double = 0) -> Rotation {
  rotationY(y * .pi / 180) * rotationX(x * .pi / 180) * rotationZ(z * .pi / 180)
}

func rotationX(_ a: Double) -> Rotation {
  Rotation(rows: [Vec3(1, 0, 0), Vec3(0, cos(a), -sin(a)), Vec3(0, sin(a), cos(a))])
}

func rotationY(_ a: Double) -> Rotation {
  Rotation(rows: [Vec3(cos(a), 0, sin(a)), Vec3(0, 1, 0), Vec3(-sin(a), 0, cos(a))])
}

func rotationZ(_ a: Double) -> Rotation {
  Rotation(rows: [Vec3(cos(a), -sin(a), 0), Vec3(sin(a), cos(a), 0), Vec3(0, 0, 1)])
}
