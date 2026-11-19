import Foundation
import simd

// 머리 로컬 축(이 파일의 관례): 쉬는 자세의 월드 축 그대로 — x = 캐릭터의 왼쪽, y = 위, z = 얼굴이 보는 쪽.
// 원점은 머리 뼈의 시작점(`head` 뼈, 머리 구 아래쪽)이고, 자세를 잡은 머리는 머리 뼈의 월드 회전을 씌운 것이다.
// 그래서 얼굴이 향한 방향은 `PosedBody.rotation[.head]`가 정한다.

/// 애니메이션식 얼굴 구성(명세 「가이드 그림체」 머리). 설정화와 장면 마네킹이 같이 쓴다.
/// 머리 원(두개골) 아래로 턱이 매달리고, 눈높이는 머리 가운데보다 낮으며 눈 자리가 크다.
struct HeadAnatomy: Sendable {
  /// 머리 끝에서 잰 거리(머리 높이 = 1): 눈높이, 코 밑, 입.
  let eye: Double
  let nose: Double
  let mouth: Double
  /// 눈 가운데의 옆 거리, 눈 자리의 폭·높이, 입 폭(머리 배수).
  let eyeX: Double
  let eyeWidth: Double
  let eyeHeight: Double
  let mouthWidth: Double
  /// 턱 끝이 둥근 정도(0 뾰족 ~ 1 둥긂).
  let round: Double
  /// 데포르메 정도(`stylization`).
  let deform: Double

  /// 등신이 낮을수록(데포르메일수록) 얼굴이 아래로 모이고 눈이 커지며 턱이 둥글어진다.
  init(heads: Double, round: Double = 0.2) {
    let d = stylization(heads: heads)
    deform = d
    eye = 0.56 + 0.08 * d
    nose = 0.74 + 0.04 * d
    mouth = 0.85 + 0.03 * d
    eyeX = 0.17 + 0.01 * d
    eyeWidth = 0.2 + 0.05 * d
    eyeHeight = 0.15 + 0.07 * d
    mouthWidth = 0.1 + 0.02 * d
    self.round = max(round, 0.9 * d)
  }

  /// 귀는 눈높이에서 코 밑까지.
  var earHeight: Double { nose - eye }

  /// 얼굴(뺨~턱) 쐐기의 단면 키: (t, [반폭, 반깊이, 가운데 z, 높이]). t = 0이 눈높이 조금 아래, 1이 턱 끝이다.
  /// 앞에서는 머리 원 옆에서 턱 끝으로 모이는 V자 턱선, 옆에서는 귀 밑에서 턱 끝으로 내려오는 선이 이 면의 윤곽으로 나온다.
  func jawKeys(radius R: Double, center c: Double, top: Double) -> [(t: Double, v: [Double])] {
    let (eyeY, noseY, mouthY, chinY) = (top - eye, top - nose, top - mouth, top - 1)
    let (r, d) = (round, deform)
    let y0 = eyeY - 0.02
    let span = y0 - chinY
    // 맨 위 단면은 그 높이의 머리 구와 같게 — 얼굴 앞선이 머리 구에서 끊기지 않고 이어진다.
    let onSphere = max(R * R - (y0 - c) * (y0 - c), 0).squareRoot()
    func key(_ y: Double, half: Double, front: Double, back: Double) -> (t: Double, v: [Double]) {
      ((y0 - y) / span, [half, (front - back) / 2, (front + back) / 2, y])
    }
    return [
      key(y0, half: onSphere * 0.98, front: onSphere, back: -R * 0.35),
      key(noseY, half: R * (0.8 + 0.06 * r), front: R * 0.98, back: -R * 0.3),
      key(
        mouthY, half: R * (0.56 + 0.16 * r - 0.14 * d), front: R * 0.92, back: -R * (0.05 + 0.1 * r)
      ),
      key(
        chinY + 0.03, half: R * (0.2 + 0.18 * r - 0.04 * d), front: R * 0.86,
        back: R * (0.45 - 0.15 * r)),
      key(chinY, half: R * (0.06 + 0.1 * r), front: R * 0.82, back: R * (0.68 - 0.1 * r)),
    ]
  }

  /// 옆에서 본 귀 윤곽. u: 0 = 코 높이 → 1 = 눈높이, v: 0 = 앞(귀구슬) → 1 = 뒤(귓바퀴).
  /// 앞선은 얼굴에 붙어 곧고, 귓바퀴가 위·뒤로 넓게 돌아 아래의 좁은 귓불로 모인다.
  static let earOutline: [(u: Double, v: Double)] = [
    (0.05, 0.18), (0.18, 0.08), (0.32, 0), (0.45, 0.02), (0.58, 0.1), (0.72, 0.06), (0.88, 0.12),
    (0.98, 0.32), (1, 0.55), (0.94, 0.8), (0.8, 0.97), (0.6, 1), (0.4, 0.92), (0.24, 0.76),
    (0.1, 0.58), (0, 0.42), (0.01, 0.28),
  ]
  /// 귓바퀴 안쪽 선: 맞귀바퀴(귓바퀴 안쪽의 둥근 턱).
  static let earInner: [(u: Double, v: Double)] = [
    (0.64, 0.22), (0.8, 0.4), (0.84, 0.62), (0.7, 0.8), (0.48, 0.8), (0.3, 0.66), (0.2, 0.48),
  ]
  /// 귀 폭 ÷ 귀 높이, 위쪽이 뒤로 기우는 정도(귀 높이에 대한 몫).
  static let earAspect = 0.58
  static let earTilt = 0.18
}

struct HeadSize: Sendable, Equatable {
  /// 머리 구 반지름과, 머리 뼈 원점에서 잰 머리 구 중심·머리 끝 높이(쉬는 자세).
  let radius: Double
  let center: Double
  let top: Double
  /// 얼굴 비율을 정하는 등신(데포르메 체형이면 실제보다 낮은 등신으로 본다).
  let heads: Double
  /// 턱 끝이 둥근 정도(체형이 정한다).
  let round: Double

  /// 턱 끝 — 명세의 턱선(머리 끝 − 1).
  var chin: Double { top - 1 }
}

extension Skeleton {
  var headSize: HeadSize {
    let bone = rest[.head].y
    return HeadSize(
      radius: headRadius, center: lines.heads - headRadius - bone, top: lines.heads - bone,
      heads: detailHeads, round: volume.chinRound)
  }
}

/// 머리 하나의 3D 세부: 머리 구(두개골), 그 아래로 매달린 얼굴 쐐기(턱선이 이 면의 윤곽), 얼굴 가운데선과 눈높이선,
/// 큰 눈 자리(아몬드)와 눈동자 자리, 코·입, 양쪽 귀, 머리카락 부피(점선)와 앞머리 시작선.
/// `bone`·`rotation`은 머리 뼈의 원점과 월드 회전이다.
func headDetail(bone: Vec3, rotation: Rotation, size: HeadSize) -> DetailShapes {
  let anatomy = HeadAnatomy(heads: size.heads, round: size.round)
  let frame = DetailFrame(
    origin: bone, rotation: rotation, axes: (Vec3(1, 0, 0), Vec3(0, 1, 0), Vec3(0, 0, 1)))
  let (R, c, top) = (size.radius, size.center, size.top)
  let eyeY = top - anatomy.eye
  let noseY = top - anatomy.nose
  let mouthY = top - anatomy.mouth
  func onSphere(_ x: Double, _ y: Double) -> Double {
    max(R * R - x * x - (y - c) * (y - c), 0).squareRoot()
  }
  func sphereNormal(_ p: Vec3) -> Vec3 { normalize(p - Vec3(0, c, 0)) }

  var shapes = DetailShapes()
  shapes.spheres.append(DetailSphere(center: frame.point(Vec3(0, c, 0)), radius: R, role: .mass))

  // 얼굴 쐐기.
  let keys = anatomy.jawKeys(radius: R, center: c, top: top)
  let jaw = smoothKeys(keys)
  let face = Sweep(
    axis: { t in
      let v = jaw(t)
      return (Vec3(0, v[3], v[2]), Vec3(1, 0, 0), Vec3(0, 0, 1))
    },
    range: 0...1,
    profile: { t in
      let v = jaw(t)
      // 턱 끝 8%는 원호로 닫아 턱 끝이 한 점(턱선 높이)으로 모인다.
      let q = (t - 0.92) / (1 - 0.92)
      let tip = t > 0.92 ? max(0, 1 - q * q).squareRoot() : 1
      return Section(a: v[0] * tip, b: v[1] * tip)
    },
    placement: .rigid(Placement(frame)))
  shapes.surfaces.append(face.grid(around: 32, along: 14, kind: .head))
  // 목 선을 턱 뒤에서 자르는 가림막: 머리 구와 얼굴 쐐기를 따라 놓은 구.
  shapes.spheres.append(
    DetailSphere(center: frame.point(Vec3(0, c, 0)), radius: R * 0.995, role: .occluder))
  for k in 0...10 {
    let v = jaw(Double(k) / 10 * 0.94)
    shapes.spheres.append(
      DetailSphere(
        center: frame.point(Vec3(0, v[3], v[2])), radius: min(v[0], v[1]) * 0.97, role: .occluder))
  }

  // 얼굴 가운데선: 이마(머리 구 위) → 눈높이 → 얼굴 쐐기 앞면을 따라 턱 끝.
  let forehead = (0...8).map { k -> Vec3 in
    let y = c + R * 0.75 - (c + R * 0.75 - eyeY) * Double(k) / 8
    return Vec3(0, y, onSphere(0, y))
  }
  let front = face.meridian(.pi / 2, from: 0.06, to: 1, count: 12)
  shapes.curves.append(
    DetailCurve(
      points: forehead.map(frame.point) + front.points,
      closed: false,
      normals: forehead.map { frame.direction(sphereNormal($0)) } + (front.normals ?? []),
      kind: .faceCross))
  // 눈높이선: 얼굴 앞을 감싸는 가로 호.
  let eyeHalf = onSphere(0, eyeY)
  let eyeLine = (0...24).map { k -> Vec3 in
    let a = -1.25 + 2.5 * Double(k) / 24
    return Vec3(eyeHalf * sin(a), eyeY, eyeHalf * cos(a))
  }
  shapes.curves.append(
    frame.curve(eyeLine, normals: eyeLine.map { normalize(Vec3($0.x, 0, $0.z)) }, kind: .faceCross))

  // 큰 눈 자리(위 눈꺼풀이 높고 납작한 아몬드)와 눈동자 자리(세로 타원). 머리 구 겉에 붙인다.
  for sx in [1.0, -1.0] {
    let ex = sx * anatomy.eyeX
    let lid = (0..<24).map { k -> Vec3 in
      let a = 2 * Double.pi * Double(k) / 24
      let upper = sin(a) > 0
      let x = ex + anatomy.eyeWidth / 2 * cos(a) * (upper ? 1 : 0.94)
      let y =
        eyeY + anatomy.eyeHeight * 0.52 * sin(a) * (upper ? 1 : 0.85) + sx * (x - ex) * 0.12
      return Vec3(x, y, onSphere(x, y) * 1.012)
    }
    shapes.curves.append(
      frame.curve(lid, closed: true, normals: lid.map(sphereNormal), kind: .headDetail))
    let iris = (0..<18).map { k -> Vec3 in
      let a = 2 * Double.pi * Double(k) / 18
      let x = ex - sx * 0.006 + anatomy.eyeWidth * 0.24 * cos(a)
      let y = eyeY - anatomy.eyeHeight * 0.04 + anatomy.eyeHeight * 0.44 * sin(a)
      return Vec3(x, y, onSphere(x, y) * 1.014)
    }
    shapes.curves.append(
      frame.curve(iris, closed: true, normals: iris.map(sphereNormal), kind: .headDetail))
  }
  // 코(작게 튀어나온 꺾임)와 입. 얼굴 쐐기 앞면에 붙인다.
  func frontZ(_ y: Double) -> Double {
    let v = jaw((keys[0].v[3] - y) / (keys[0].v[3] - keys[keys.count - 1].v[3]))
    return v[2] + v[1]
  }
  let nz = frontZ(noseY)
  let nose = [
    Vec3(0, noseY + 0.06, nz - 0.004), Vec3(-0.008, noseY + 0.006, nz + 0.03),
    Vec3(0.02, noseY - 0.004, nz + 0.004),
  ]
  shapes.curves.append(frame.curve(nose, normals: [Vec3(0, 0, 1)], kind: .headDetail))
  let mz = frontZ(mouthY)
  let mouth = (0...6).map { k -> Vec3 in
    let x = anatomy.mouthWidth * (Double(k) / 6 - 0.5)
    let curve = 1 - pow(2 * x / anatomy.mouthWidth, 2)
    return Vec3(x, mouthY - 0.008 * curve, mz - abs(x) * 0.5)
  }
  shapes.curves.append(frame.curve(mouth, normals: [Vec3(0, 0, 1)], kind: .headDetail))

  // 귀: 머리 옆, 눈높이와 코 밑 사이. 뒤로 갈수록 머리에서 벌어져 앞·뒤에서도 보인다.
  let earHeight = eyeY - noseY
  let earWidth = earHeight * HeadAnatomy.earAspect
  // 귀 앞선은 그 높이의 머리 옆면(머리 구나 얼굴 쐐기 중 넓은 쪽)에 붙는다 — 코 높이는 머리 구 아래 끝이라 좁다.
  func sideHalf(_ y: Double) -> Double {
    let t = (keys[0].v[3] - y) / (keys[0].v[3] - keys[keys.count - 1].v[3])
    return max(onSphere(0, y), t >= 0 && t <= 1 ? jaw(t)[0] : 0)
  }
  for sx in [1.0, -1.0] {
    func ear(_ points: [(u: Double, v: Double)]) -> [Vec3] {
      points.map { u, v in
        let y = noseY + u * earHeight
        return Vec3(
          sx * (sideHalf(y) * 0.97 + v * earWidth * tan(degrees(36))), y,
          -R * 0.1 - v * earWidth - u * HeadAnatomy.earTilt * earHeight)
      }
    }
    let side = [Vec3(sx, 0, 0)]
    shapes.curves.append(
      frame.curve(
        ear(HeadAnatomy.earOutline), closed: true, normals: side, kind: .headDetail))
    shapes.curves.append(
      frame.curve(ear(HeadAnatomy.earInner), normals: side, kind: .headDetail))
  }

  // 머리카락 부피(점선): 머리 구보다 한 겹 크게, 눈높이 위만. 앞머리 시작선도 점선으로.
  shapes.hair.append(
    HairShell(
      center: frame.point(Vec3(0, c + 0.05 * R, -0.05 * R)), radius: R * 1.14,
      cutPoint: frame.point(Vec3(0, eyeY + 0.03, 0)), cutUp: frame.direction(Vec3(0, 1, 0))))
  let hy = top - 0.22
  let hr = onSphere(0, hy)
  let hairline = (0...16).map { k -> Vec3 in
    let a = -1.05 + 2.1 * Double(k) / 16
    return Vec3(hr * sin(a), hy - 0.04 * cos(a * 1.5), hr * cos(a) * 1.01)
  }
  shapes.curves.append(
    frame.curve(hairline, normals: hairline.map { normalize(Vec3($0.x, 0, $0.z)) }, kind: .hair))
  return shapes
}
