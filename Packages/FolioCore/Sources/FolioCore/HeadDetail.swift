import Foundation
import simd

// 머리 로컬 축(이 파일의 관례): 쉬는 자세의 월드 축 그대로 — x = 캐릭터의 왼쪽, y = 위, z = 얼굴이 보는 쪽.
// 원점은 머리 뼈의 시작점(`head` 뼈, 머리 구 아래쪽)이고, 자세를 잡은 머리는 머리 뼈의 월드 회전을 씌운 것이다.
// 그래서 얼굴이 향한 방향은 `PosedBody.rotation[.head]`가 정한다.

/// 얼굴 높이선과 귀 모양. 설정화 실루엣(귀)과 장면 마네킹(머리 세부)이 같이 쓴다.
struct HeadAnatomy: Sendable {
  /// 머리 끝에서 잰 거리(머리 높이 = 1): 눈높이, 코 밑, 입.
  let eye: Double
  let nose: Double
  let mouth: Double

  /// 사람 비율은 눈이 머리 높이의 가운데다. 데포르메일수록 얼굴이 아래로 모이고 이마가 넓어진다.
  init(heads: Double) {
    let d = stylization(heads: heads)
    eye = 0.5 + 0.07 * d
    nose = 0.72 + 0.04 * d
    mouth = 0.84 + 0.02 * d
  }

  /// 귀는 눈높이에서 코 밑까지(명세).
  var earHeight: Double { nose - eye }

  /// 옆에서 본 귀 윤곽. u: 0 = 코 높이 → 1 = 눈높이, v: 0 = 앞(귀구슬) → 1 = 뒤(귓바퀴).
  /// 앞선은 얼굴에 붙어 곧고, 귓바퀴가 위·뒤로 넓게 돌아 아래의 좁은 귓불로 모인다.
  static let earOutline: [(u: Double, v: Double)] = [
    (0.05, 0.18), (0.18, 0.08), (0.32, 0), (0.45, 0.02), (0.58, 0.1), (0.72, 0.06), (0.88, 0.12),
    (0.98, 0.32), (1, 0.55), (0.94, 0.8), (0.8, 0.97), (0.6, 1), (0.4, 0.92), (0.24, 0.76),
    (0.1, 0.58), (0, 0.42), (0.01, 0.28),
  ]
  /// 귓바퀴 안쪽 선들: 맞귀바퀴(귓바퀴 안쪽의 둥근 턱)와 귀구슬 뒤 귓구멍 둘레.
  static let earInner: [[(u: Double, v: Double)]] = [
    [(0.64, 0.22), (0.8, 0.4), (0.84, 0.62), (0.7, 0.8), (0.48, 0.8), (0.3, 0.66), (0.2, 0.48)],
    [(0.52, 0.16), (0.46, 0.34), (0.32, 0.38), (0.22, 0.26)],
  ]
  /// 귀 폭 ÷ 귀 높이, 위쪽이 뒤로 기우는 정도(귀 높이에 대한 몫).
  static let earAspect = 0.58
  static let earTilt = 0.18

  /// 앞(또는 뒤)에서 본 귀: 머리 옆으로 비스듬히 벌어진 귓바퀴. u는 위와 같고, out은 머리 옆선에서 바깥으로 나온 거리
  /// (귀 높이에 대한 몫). 처음과 끝은 머리 안쪽이라 머리 윤곽에 가려진다.
  static let earFront: [(u: Double, out: Double)] = [
    (0.97, -0.1), (1, 0.08), (0.93, 0.22), (0.76, 0.29), (0.52, 0.27), (0.3, 0.21), (0.12, 0.13),
    (0, 0.06), (0.03, -0.1),
  ]
  static let earFrontInner: [(u: Double, out: Double)] = [(0.86, 0.06), (0.62, 0.14), (0.36, 0.1)]
}

struct HeadSize: Sendable, Equatable {
  /// 머리 구 반지름과, 머리 뼈 원점에서 잰 머리 구 중심·머리 끝 높이(쉬는 자세).
  let radius: Double
  let center: Double
  let top: Double
  let heads: Double

  /// 턱 끝 — 명세의 턱선(머리 끝 − 1).
  var chin: Double { top - 1 }
}

extension Skeleton {
  var headSize: HeadSize {
    let bone = rest[.head].y
    return HeadSize(
      radius: headRadius, center: lines.heads - headRadius - bone, top: lines.heads - bone,
      heads: lines.heads)
  }
}

/// 머리 하나의 3D 세부: 머리 구, 옆면(로미스식으로 잘라 낸 원), 턱선(옆면 아래 귀 앞에서 턱 끝까지),
/// 눈썹에서 턱까지의 얼굴 가운데선, 눈·코·입 높이선, 양쪽 귀. 곡선마다 점의 겉면 방향을 붙인다.
/// `bone`·`rotation`은 머리 뼈의 원점과 월드 회전이다.
func headDetail(bone: Vec3, rotation: Rotation, size: HeadSize) -> DetailShapes {
  let anatomy = HeadAnatomy(heads: size.heads)
  let frame = DetailFrame(
    origin: bone, rotation: rotation, axes: (Vec3(1, 0, 0), Vec3(0, 1, 0), Vec3(0, 0, 1)))
  let r = size.radius
  let c = size.center
  let eyeY = size.top - anatomy.eye
  let noseY = size.top - anatomy.nose
  let mouthY = size.top - anatomy.mouth
  let chinY = size.chin
  // 옆면: 머리 구를 양옆에서 잘라 낸 평면. 귀와 턱선이 이 면에 붙는다.
  let cut = 0.72
  let cutRadius = r * (1 - cut * cut).squareRoot()

  var shapes = DetailShapes()
  shapes.spheres.append(DetailSphere(center: frame.point(Vec3(0, c, 0)), radius: r, role: .mass))
  // 옆면 원은 구와 평면이 만나는 모서리라, 겉면 방향을 두 면의 가운데로 둔다.
  for s in [1.0, -1] {
    let circle = (0..<32).map { i in
      let a = Double(i) / 32 * 2 * .pi
      return Vec3(s * r * cut, c + cutRadius * sin(a), cutRadius * cos(a))
    }
    shapes.curves.append(
      frame.curve(
        circle, closed: true,
        normals: circle.map { normalize(($0 - Vec3(0, c, 0)) / r + Vec3(s, 0, 0)) }))
  }

  // 턱선: 귀 앞 아래 → 턱모서리 → 턱 끝 → 반대쪽. 귀 앞에서 시작해 귀가 턱 뒤에 오게 한다.
  let half: [Vec3] = [
    Vec3(r * 0.7, noseY, -r * 0.02), Vec3(r * 0.66, mouthY - (mouthY - chinY) * 0.35, -r * 0.06),
    Vec3(r * 0.5, chinY + (mouthY - chinY) * 0.3, r * 0.42), Vec3(r * 0.2, chinY + 0.01, r * 0.76),
  ]
  let jaw = catmullRom(
    half + [Vec3(0, chinY, r * 0.8)] + half.reversed().map { Vec3(-$0.x, $0.y, $0.z) },
    samples: 6)
  // 턱선은 얼굴 옆·아래를 감싸므로 바깥(수평)과 아래 사이를 본다.
  shapes.curves.append(
    frame.curve(
      jaw, normals: jaw.map { normalize(normalize(Vec3($0.x, 0, $0.z)) + Vec3(0, -0.6, 0)) }))

  // 얼굴 가운데선: 눈썹(머리 구의 가로 가운데) → 눈 → 코 → 입 → 턱 끝. 그 위 이마의 세로선은 마네킹의 얼굴 십자가 긋는다.
  func onSphere(_ y: Double) -> Double { (max(r * r - (y - c) * (y - c), 0)).squareRoot() }
  let faceFront: [(y: Double, z: Double)] = [
    (c, r), (eyeY, onSphere(eyeY)), (noseY, r * 0.96), (mouthY, r * 0.9), (chinY, r * 0.8),
  ]
  shapes.curves.append(
    frame.curve(
      catmullRom(faceFront.map { Vec3(0, $0.y, $0.z) }, samples: 6),
      normals: [normalize(Vec3(0, 0.15, 1))]))

  // 눈·코·입 높이선: 얼굴 앞을 감싸는 가로 호. 눈은 머리 구 위, 코·입은 턱 쪽으로 좁아지는 얼굴 면 위다.
  let eyeRadius = onSphere(eyeY)
  let eyeSpan = asin(min(1, r * cut / max(eyeRadius, 1e-9)))
  let rows: [(y: Double, width: Double, depth: Double, span: Double)] = [
    (eyeY, eyeRadius, eyeRadius, eyeSpan), (noseY, r * 0.72, r * 0.96, degrees(62)),
    (mouthY, r * 0.62, r * 0.9, degrees(58)),
  ]
  for row in rows {
    let angles = (0...16).map { -row.span + 2 * row.span * Double($0) / 16 }
    shapes.curves.append(
      frame.curve(
        angles.map { Vec3(row.width * sin($0), row.y, row.depth * cos($0)) },
        normals: angles.map { normalize(Vec3(sin($0) / row.width, 0, cos($0) / row.depth)) }))
  }

  // 귀: 옆면 바로 바깥, 눈높이와 코 밑 사이. 뒤로 갈수록 머리에서 조금 벌어진다.
  let earHeight = eyeY - noseY
  let earWidth = earHeight * HeadAnatomy.earAspect
  func ear(_ points: [(u: Double, v: Double)], side s: Double) -> [Vec3] {
    points.map { u, v in
      Vec3(
        s * (r * (cut + 0.06) + v * earWidth * tan(degrees(28))), noseY + u * earHeight,
        -r * 0.08 - v * earWidth - u * HeadAnatomy.earTilt * earHeight)
    }
  }
  // 귀는 머리 옆에서 벌어져 있어 앞·뒤에서도 보이고, 반대쪽 옆에서만 머리에 가린다.
  for s in [1.0, -1] {
    let side = [Vec3(s, 0, 0)]
    shapes.curves.append(
      frame.curve(ear(HeadAnatomy.earOutline, side: s), closed: true, normals: side))
    for line in HeadAnatomy.earInner {
      shapes.curves.append(frame.curve(ear(line, side: s), normals: side))
    }
  }
  return shapes
}
