import Foundation
import simd

// 발 로컬 축(이 파일의 관례):
//   f = 발끝 쪽(앞), l = 새끼발가락 쪽(바깥), u = 위. 원점은 발목 관절 중심(`leftFoot`·`rightFoot` 뼈의 시작점).
// 쉬는 자세(`Skeleton`)에서 발끝은 캐릭터의 앞(+z), 위는 +y, 바깥은 왼발 +x · 오른발 −x다.
// 자세를 잡은 발은 이 축에 발 뼈의 월드 회전(`PosedBody.rotation[.leftFoot]`)을 씌운 것이다.
// 길이 비율은 뒤꿈치 끝에서 잰 발 길이 L의 몫(0 = 뒤꿈치, 1 = 엄지발가락 끝)이다.

/// 발가락 하나. 엄지발가락은 따로, 나머지 넷은 3D에서 한 덩어리로 묶고 설정화에서는 하나씩 그린다.
struct ToeSpec: Sendable {
  /// 1 = 엄지발가락 … 5 = 새끼발가락.
  let number: Int
  /// 밑동 관절(MTP)과 끝의 앞뒤 위치(L의 몫).
  let joint: Double
  let tip: Double
  /// 가운데의 바깥쪽 위치와 폭(발볼 폭 B의 몫).
  let center: Double
  let width: Double
}

/// 발 크기. 3D 마네킹과 설정화 실루엣이 같은 비율을 쓴다.
struct FootSize: Sendable, Equatable {
  /// 뒤꿈치 끝 → 엄지발가락 끝(`ProportionSet.foot`).
  let length: Double
  /// 발목 관절 중심에서 뒤꿈치 끝까지(뒤로).
  let heelBack: Double
  /// 발바닥에서 발목 관절 중심까지.
  let ankleHeight: Double
  let heads: Double

  static func restAxes(_ side: Side) -> (Vec3, Vec3, Vec3) {
    (Vec3(0, 0, 1), Vec3(side.sign, 0, 0), Vec3(0, 1, 0))
  }
}

extension Skeleton {
  var footSize: FootSize {
    let ankle = rest[.leftFoot]
    let back = heel[.left]!
    return FootSize(
      length: toeSole[.left]!.z - back.z, heelBack: ankle.z - back.z,
      ankleHeight: ankle.y - back.y, heads: detailHeads)
  }
}

struct FootAnatomy: Sendable {
  let length: Double
  /// 발볼(발가락 밑동 줄) 폭.
  let breadth: Double
  /// 발가락 밑동 위 발등의 높이(발바닥에서).
  private(set) var jointHeight: Double
  /// 엄지발가락의 높이(두께)와 나머지 발가락의 두께.
  private(set) var bigToeHeight: Double
  private(set) var toeHeight: Double
  let toes: [ToeSpec]

  // 사람 발: 엄지발가락이 가장 길고, 밑동 줄은 엄지 쪽에서 새끼 쪽으로 비스듬히 뒤로 물러난다.
  static let toeTable: [ToeSpec] = [
    ToeSpec(number: 1, joint: 0.73, tip: 1, center: -0.33, width: 0.28),
    ToeSpec(number: 2, joint: 0.71, tip: 0.985, center: -0.09, width: 0.18),
    ToeSpec(number: 3, joint: 0.68, tip: 0.955, center: 0.09, width: 0.17),
    ToeSpec(number: 4, joint: 0.65, tip: 0.915, center: 0.25, width: 0.16),
    ToeSpec(number: 5, joint: 0.61, tip: 0.865, center: 0.4, width: 0.15),
  ]

  init(length: Double, heads: Double) {
    let d = stylization(heads: heads)
    self.length = length
    // 데포르메 발은 짧고 뭉툭하다 — 폭을 넓히고 발가락을 두껍게.
    breadth = length * (0.37 + 0.05 * d)
    jointHeight = length * (0.13 + 0.03 * d)
    bigToeHeight = length * (0.085 + 0.02 * d)
    toeHeight = length * (0.06 + 0.015 * d)
    toes = Self.toeTable
  }

  /// 발목이 낮은 캐릭터(낮은 등신에 큰 발)에서 발등·발가락이 발목보다 높아지지 않게 높이만 줄인다.
  func fitted(ankleHeight: Double) -> FootAnatomy {
    let k = min(1, ankleHeight * 0.6 / jointHeight)
    var copy = self
    copy.jointHeight *= k
    copy.bigToeHeight *= k
    copy.toeHeight *= k
    return copy
  }
}

/// 발 하나의 3D 세부: 뒤꿈치에서 엄지발가락 끝까지 쓸어 만든 발 덩어리(바닥이 평평하고 안쪽 아치가 들린 면),
/// 발가락 관절선(밑동 줄, 엄지 마디, 나머지 마디)과 발가락 사이 선. `toeBend`(도, + = 발가락을 위로 젖힘)는
/// 발끝으로 서거나 땅을 박차는 자세에서 발가락이 밑동 줄을 축으로 꺾이게 한다.
func footDetail(
  ankle: Vec3, rotation: Rotation, side: Side, size: FootSize, toeBend: Double = 0
) -> DetailShapes {
  let anatomy = FootAnatomy(length: size.length, heads: size.heads).fitted(
    ankleHeight: size.ankleHeight)
  let frame = DetailFrame(origin: ankle, rotation: rotation, axes: FootSize.restAxes(side))
  let (length, b) = (size.length, anatomy.breadth)
  let sole = -size.ankleHeight
  /// 뒤꿈치에서 잰 몫 → 발목 기준 앞뒤 위치.
  func f(_ fraction: Double) -> Double { -size.heelBack + fraction * length }

  // 발가락은 밑동 줄(엄지·새끼 MTP를 잇는 축) 둘레로 젖힌다.
  let toes = anatomy.toes
  let big = toes[0]
  let little = toes[4]
  let pivotA = Vec3(f(big.joint), big.center * b, sole + anatomy.jointHeight * 0.55)
  let pivotB = Vec3(f(little.joint), little.center * b, sole + anatomy.jointHeight * 0.45)
  let axis = normalize(pivotB - pivotA)
  func bent(_ p: Vec3, weight: Double = 1) -> Vec3 {
    guard toeBend != 0, weight > 0 else { return p }
    return pivotA + rotate(p - pivotA, around: axis, by: -degrees(toeBend) * weight)
  }

  var shapes = DetailShapes()
  shapes.surfaces.append(
    footSweep(anatomy, size: size, frame: frame, side: side, bent: bent).grid(around: 24, along: 18)
  )

  // 발등·발가락 위에 그은 선은 위를 본다(발가락은 젖힌 만큼 함께 돈다) — 발바닥 쪽에서 보면 가려진 선이 된다.
  let up = Vec3(0, 0, 1)
  let toeUp = rotate(up, around: axis, by: -degrees(toeBend))
  let th = anatomy.toeHeight
  let bigRadius = anatomy.bigToeHeight / 2
  let span = big.tip - big.joint
  let jointLine = toes.map { toe in
    Vec3(f(toe.joint), toe.center * b, sole + anatomy.jointHeight * (toe.number == 1 ? 1 : 0.9))
  }
  shapes.curves.append(frame.curve(jointLine, normals: [up]))
  shapes.curves.append(
    frame.curve(
      [-0.45, 0, 0.45].map { s in
        bent(
          Vec3(
            f(big.joint + span * 0.55), big.center * b + s * big.width * b,
            sole + bigRadius * 2.05))
      }, normals: [toeUp]))
  shapes.curves.append(
    frame.curve(
      toes.dropFirst().map { toe in
        bent(Vec3(f(toe.joint + (toe.tip - toe.joint) * 0.5), toe.center * b, sole + th * 1.1))
      }, normals: [toeUp]))
  // 엄지발가락과 나머지 사이, 나머지 발가락 사이 선 — 넷을 한 덩어리로 두어도 몇 개인지 읽히게.
  for (a, c) in zip(toes, toes.dropFirst()) {
    let l = (a.center + a.width / 2 + c.center - c.width / 2) / 2
    let back = (a.joint + c.joint) / 2
    let front = (a.tip + c.tip) / 2
    let height = a.number == 1 ? bigRadius * 1.6 : th * 1.1
    shapes.curves.append(
      frame.curve(
        [Vec3(f(back), l * b, sole + height), Vec3(f(front), l * b, sole + height * 0.75)].map {
          bent($0)
        }, normals: [toeUp]))
  }
  return shapes
}

/// 발 덩어리: 발 로컬 축(f 앞, l 바깥, u 위)을 따라 뒤꿈치 → 발등 → 발볼 → 엄지발가락 끝으로 쓴다.
/// 단면은 바닥이 평평한 둥근 사각형이고 바닥이 발바닥(발목 아래 `ankleHeight`)에 닿는다. 발가락 쪽은 젖힘을 따라 꺾인다.
func footSweep(
  _ anatomy: FootAnatomy, size: FootSize, frame: DetailFrame, side: Side,
  bent: @escaping (Vec3, Double) -> Vec3
) -> Sweep {
  let (length, b) = (size.length, anatomy.breadth)
  let ankle = size.ankleHeight
  let sole = -ankle
  let (jh, bt) = (anatomy.jointHeight, anatomy.bigToeHeight)
  // (몫, 반폭 ÷ B, 반높이, 바닥에서 뜬 높이, 가운데 옆 ÷ B). 끝(뒤꿈치·엄지발가락 끝)은 한 점으로 모인다.
  // 뜬 높이를 따로 두어 0인 구간의 아랫면이 정확히 발바닥에 놓인다.
  let keys: [(t: Double, v: [Double])] = [
    (0, [0, 0, 0.3 * ankle, 0]), (0.05, [0.2, 0.24 * ankle, 0.04 * ankle, 0]),
    (0.2, [0.26, 0.42 * ankle, 0, 0]), (0.42, [0.33, 0.44 * ankle, 0, -0.02]),
    (0.6, [0.43, 0.7 * jh, 0.02 * jh, -0.02]), (0.73, [0.49, 0.52 * jh, 0.01 * jh, -0.03]),
    (0.88, [0.42, 0.6 * bt, 0, -0.1]), (1, [0, 0, 0.45 * bt, -0.3]),
  ]
  let f = smoothKeys(keys)
  var sweep = Sweep(
    axis: { q in
      let v = f(q)
      return (
        Vec3(-size.heelBack + q * length, v[3] * b, sole + max(v[1], 0) + max(v[2], 0)),
        Vec3(0, 1, 0), Vec3(0, 0, 1)
      )
    },
    range: 0...1,
    profile: { q in
      let v = f(q)
      // 양 끝 3%는 원호로 닫아 뒤꿈치와 발끝이 둥글다.
      let edge = min(q, 1 - q) / 0.03
      let k = edge < 1 ? max(0, 1 - (1 - edge) * (1 - edge)).squareRoot() : 1
      return Section(a: max(v[0], 0) * b * k, b: max(v[1], 0) * k)
    },
    placement: .custom { p, q in frame.point(bent(p, smoothstep(0.64, 0.78, q))) })
  sweep.exponent = 3
  // 안쪽 아치: 발 가운데의 안쪽 아래가 들려 있다.
  sweep.lobes = [Lobe(t: 0.42, width: 0.14, angle: -.pi * 0.7, sharpness: 3, amount: -0.25)]
  return sweep
}
