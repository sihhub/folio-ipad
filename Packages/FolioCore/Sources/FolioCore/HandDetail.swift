import Foundation
import simd

// 손 로컬 축(이 파일의 관례):
//   a = 손목 → 손끝(손의 긴 축), t = 엄지 쪽, n = 손바닥이 향하는 쪽. 원점은 손목 관절 중심(`leftHand`·`rightHand` 뼈의 시작점).
// 쉬는 자세(`Skeleton`, VRM처럼 팔을 옆으로 편 T자)에서 손바닥은 아래, 엄지는 앞이다:
//   왼손 a = +x, 오른손 a = −x, 두 손 모두 t = +z, n = −y.
// 자세를 잡은 손은 이 축에 손 뼈의 월드 회전(`PosedBody.rotation[.leftHand]`)을 씌운 것이다 — `attached`와 같은 규칙.
// 손가락 굽힘은 손바닥 쪽(+n)이 +, 벌림은 엄지 쪽(+t)이 +다. 왼손·오른손이 같은 숫자로 같은 모양이 된다.

enum Finger: Int, CaseIterable, Sendable {
  case thumb, index, middle, ring, little
}

/// 손가락마다의 마디 굽힘과 벌림. 모션마다 손 모양을 고를 수 있게 숫자로 둔다(그리기 보조라 약속에 들지 않는다).
struct HandPose: Sendable, Equatable {
  /// 마디 굽힘(도, + = 손바닥 쪽). 손가락은 [MCP, PIP, DIP], 엄지는 [맞섬(CMC), MCP, IP].
  /// 엄지의 맞섬은 손허리뼈를 손바닥 앞으로 드는 각이고, MCP·IP는 손바닥 가운데(새끼 쪽)로 굽는다.
  var bend: [Finger: [Double]]
  /// 벌림(도). 손가락은 손바닥 평면 안에서 엄지 쪽이 +, 엄지는 손바닥 평면에서 검지와 벌어진 각.
  var spread: [Finger: Double]

  func bend(_ finger: Finger) -> [Double] { bend[finger] ?? [0, 0, 0] }
  func spread(_ finger: Finger) -> Double { spread[finger] ?? 0 }
}

/// 명세 4단계 「손」의 네 가지 손 모양.
enum HandShape: String, CaseIterable, Sendable {
  case open, relaxed, fist, point

  var label: String {
    switch self {
    case .open: "편 손"
    case .relaxed: "느슨히 굽힘"
    case .fist: "주먹"
    case .point: "검지만 편 손"
    }
  }

  // 느슨한 손은 새끼 쪽으로 갈수록 더 굽는다(손가락 폭포) — 힘을 뺀 손이 그렇게 보인다.
  // 주먹의 엄지는 검지·중지의 가운데 마디를 덮는다.
  private static let fistFingers: [Finger: [Double]] = [
    .index: [86, 100, 62], .middle: [90, 102, 62], .ring: [92, 104, 62], .little: [94, 104, 62],
  ]
  private static let fistThumb: [Double] = [24, 30, 34]

  var pose: HandPose {
    switch self {
    case .open:
      return HandPose(
        bend: [
          .thumb: [10, 4, 4], .index: [0, 0, 0], .middle: [0, 0, 0], .ring: [0, 0, 0],
          .little: [0, 0, 0],
        ],
        spread: [.thumb: 30, .index: 6, .middle: 0, .ring: -5, .little: -12])
    case .relaxed:
      return HandPose(
        bend: [
          .thumb: [24, 12, 14], .index: [18, 26, 12], .middle: [24, 32, 16], .ring: [30, 38, 20],
          .little: [36, 44, 24],
        ],
        spread: [.thumb: 24, .index: 2, .middle: 0, .ring: -2, .little: -5])
    case .fist:
      var bend = Self.fistFingers
      bend[.thumb] = Self.fistThumb
      return HandPose(
        bend: bend, spread: [.thumb: 10, .index: 0, .middle: 0, .ring: -1, .little: -3])
    case .point:
      var bend = Self.fistFingers
      bend[.thumb] = Self.fistThumb
      bend[.index] = [0, 4, 2]
      return HandPose(
        bend: bend, spread: [.thumb: 10, .index: 2, .middle: 0, .ring: -1, .little: -3])
    }
  }
}

/// 손 크기. 3D 마네킹과 설정화 실루엣이 모두 이 값으로 `HandAnatomy`를 만든다.
struct HandSize: Sendable, Equatable {
  /// 손목 관절 중심 → 가운뎃손가락 끝(`ProportionSet.hand`).
  let length: Double
  /// 손목(아래팔 끝)의 폭. 손바닥 아래쪽이 아래팔과 이어지게 맞춘다.
  let wristWidth: Double
  let heads: Double

  /// 쉬는 자세에서 손 로컬 축(a, t, n)이 가리키는 월드 방향.
  static func restAxes(_ side: Side) -> (Vec3, Vec3, Vec3) {
    (Vec3(side.sign, 0, 0), Vec3(0, 0, 1), Vec3(0, -1, 0))
  }
}

extension Skeleton {
  var handSize: HandSize {
    HandSize(
      length: length(handTip[.left]! - rest[.leftHand]), wristWidth: 2 * radii(.leftHand).0,
      heads: detailHeads)
  }
}

/// 손가락 하나의 뼈대(손 로컬 좌표, 머리 배수).
struct FingerSpec: Sendable {
  let finger: Finger
  /// 손가락은 MCP(손허리손가락 관절), 엄지는 CMC(손목손허리 관절).
  let base: Vec3
  /// 마디 길이 셋. 엄지는 손허리뼈·첫마디·끝마디다 — 손허리뼈는 손바닥 안(엄지두덩)에 묻힌다.
  let segments: [Double]
  /// 밑동·관절 둘·끝의 반지름.
  let radii: [Double]
}

/// 손의 해부 비율. 손 길이 H에 대한 비율을 사람 손에서 가져오고, 등신이 낮을수록 손바닥을 넓히고 손가락을 짧게 한다.
struct HandAnatomy: Sendable {
  let length: Double
  /// 손가락 밑동 줄(MCP)의 폭.
  let breadth: Double
  /// 손목 → 가운뎃손가락 MCP.
  let palmLength: Double
  /// 손바닥 아래쪽(손목) 반폭. 아래팔 끝보다 좁아지지 않는다.
  let wristHalfWidth: Double
  /// 손바닥 두께(손목 쪽, 손가락 밑동 쪽).
  let thickness: (wrist: Double, knuckle: Double)
  /// `Finger.allCases` 순서.
  let fingers: [FingerSpec]

  init(_ size: HandSize) {
    let h = size.length
    let d = stylization(heads: size.heads)
    let breadth = h * (0.44 + 0.06 * d)
    let palm = h * (0.55 + 0.05 * d)
    let finger = h - palm
    length = h
    self.breadth = breadth
    palmLength = palm
    wristHalfWidth = max(size.wristWidth / 2, breadth * 0.3)
    thickness = (h * 0.17, h * 0.14)

    // (MCP 높이 ÷ 손바닥 길이, 엄지 쪽 위치 ÷ 폭, 손바닥 쪽 위치 ÷ H, 길이 ÷ 가운뎃손가락, 지름 ÷ 폭, 마디 비율)
    // 손의 긴 축은 가운뎃손가락을 지난다(사람 손도 손목 가운데와 셋째 손허리뼈가 한 줄) — 그래서 편 손의 가운뎃손가락 끝이
    // 마네킹의 손끝(`handTip`)과 같은 점이다. 손가락 밑동은 가운데가 가장 높은 활 모양이고, 검지·새끼 쪽이 손바닥 쪽으로
    // 조금 내려앉아 손등이 둥글다.
    let rows: [(Finger, Double, Double, Double, Double, Double, [Double])] = [
      (.index, 0.965, 0.25, 0.012, 0.89, 0.235, [0.46, 0.30, 0.24]),
      (.middle, 1, 0, 0, 1, 0.245, [0.46, 0.30, 0.24]),
      (.ring, 0.97, -0.25, 0.01, 0.94, 0.225, [0.46, 0.30, 0.24]),
      (.little, 0.885, -0.48, 0.03, 0.75, 0.19, [0.45, 0.28, 0.27]),
    ]
    let thumbScale = h * (1 - 0.08 * d)
    let thumb = FingerSpec(
      finger: .thumb, base: Vec3(h * 0.08, breadth * 0.2, h * 0.04),
      segments: [0.25, 0.17, 0.15].map { $0 * thumbScale },
      radii: [0.17, 0.135, 0.12, 0.105].map { $0 * breadth })
    fingers =
      [thumb]
      + rows.map { f, a, t, n, l, w, split in
        let r = breadth * w / 2
        return FingerSpec(
          finger: f, base: Vec3(palm * a, breadth * t, h * n),
          segments: split.map { $0 * finger * l }, radii: [r, r * 0.9, r * 0.8, r * 0.7])
      }
  }

  func spec(_ finger: Finger) -> FingerSpec { fingers[finger.rawValue] }

  /// 마디 중심 넷(밑동, 관절 둘, 끝). 굽혀도 마디 길이는 그대로다 — 방향만 돌린다.
  func joints(_ finger: Finger, pose: HandPose) -> [Vec3] {
    let spec = spec(finger)
    let bend = pose.bend(finger).map(degrees)
    let spread = degrees(pose.spread(finger))
    let palmar = Vec3(0, 0, 1)
    var d: Vec3
    var q: Vec3
    var steps: [Double]
    if finger == .thumb {
      d = Vec3(cos(spread), sin(spread), 0) * cos(bend[0]) + palmar * sin(bend[0])
      // 엄지는 손바닥 평면을 따라 새끼 쪽으로 굽는다(엄지손톱이 옆을 보는 손가락이라서). 손바닥 앞으로 조금 감싼다.
      let toward = Vec3(0, -1, 0.2)
      q = normalize(toward - d * dot(toward, d))
      steps = [0, bend[1], bend[2]]
    } else {
      d = Vec3(cos(spread), sin(spread), 0)
      q = palmar
      steps = bend
    }
    var p = spec.base
    var points = [p]
    for (length, angle) in zip(spec.segments, steps) {
      (d, q) = (d * cos(angle) + q * sin(angle), q * cos(angle) - d * sin(angle))
      p += d * length
      points.append(p)
    }
    return points
  }
}

extension HandPose {
  /// 주먹처럼 말아 쥔 손가락 — 밑동과 가운데 마디를 합쳐 150° 넘게 굽혔다. 느슨한 손(가장 굽은 새끼도 80°)과 확실히 갈린다.
  func isCurled(_ finger: Finger) -> Bool {
    let b = bend(finger)
    return finger != .thumb && b[0] + b[1] >= 150
  }
}

/// 손 하나의 3D 세부: 손바닥 덩어리(엄지두덩이 불룩한 면), 손가락마다 마디를 따라 쓸어 만든 면(끝은 둥글게 막힘),
/// 마디마다 관절 구, 손등의 손가락 밑동 줄(곡선). 말아 쥔 손가락들은 하나씩 그리지 않고 한 덩어리로 묶는다(`curledBundle`).
/// `wrist`·`rotation`은 손 뼈의 원점과 월드 회전이다.
func handDetail(
  wrist: Vec3, rotation: Rotation, side: Side, size: HandSize, pose: HandPose
) -> DetailShapes {
  let anatomy = HandAnatomy(size)
  let frame = DetailFrame(origin: wrist, rotation: rotation, axes: HandSize.restAxes(side))
  var shapes = DetailShapes()
  shapes.surfaces.append(palmSweep(anatomy, frame: frame).grid(around: 20, along: 8))
  var knuckles: [Vec3] = []
  var run: [Finger] = []
  for spec in anatomy.fingers {
    let finger = spec.finger
    if pose.isCurled(finger) {
      run.append(finger)
      continue
    }
    if !run.isEmpty {
      shapes.append(curledBundle(run, anatomy: anatomy, pose: pose, frame: frame))
      run = []
    }
    let joints = anatomy.joints(finger, pose: pose)
    shapes.surfaces.append(
      fingerSweep(spec, joints: joints, frame: frame).grid(around: 12, along: 11))
    // 엄지의 CMC는 손바닥 덩어리 안이라 관절 구를 그리지 않는다 — 명세의 엄지 2마디(MCP·IP)만 표시한다.
    for i in (finger == .thumb ? 1 : 0)..<3 {
      shapes.spheres.append(
        DetailSphere(center: frame.point(joints[i]), radius: spec.radii[i] * 0.55, role: .joint))
    }
    if finger != .thumb {
      knuckles.append(joints[0] - Vec3(0, 0, spec.radii[0]))
    }
  }
  if !run.isEmpty {
    shapes.append(curledBundle(run, anatomy: anatomy, pose: pose, frame: frame))
  }
  // 손등의 손가락 밑동 줄은 손등(−n)을 볼 때만 보인다.
  if knuckles.count > 1 {
    shapes.curves.append(frame.curve(knuckles, normals: [Vec3(0, 0, -1)]))
  }
  return shapes
}

/// 손바닥 덩어리: 손목에서 손가락 밑동까지. 엄지 쪽 손바닥(엄지두덩)이 불룩하고 단면은 납작한 둥근 사각형이다.
/// 로컬 축(a, t, n) 그대로 쓸고 `frame`으로 옮긴다.
func palmSweep(_ anatomy: HandAnatomy, frame: DetailFrame) -> Sweep {
  let index = anatomy.spec(.index)
  let little = anatomy.spec(.little)
  let lateral = index.base.y + index.radii[0]
  let medial = little.base.y - little.radii[0]
  let start = -0.02 * anatomy.length
  let end = anatomy.palmLength * 0.97
  let wrist = anatomy.wristHalfWidth
  let thickness = anatomy.thickness
  var sweep = Sweep(
    axis: { t in
      (Vec3(start + (end - start) * t, (lateral + medial) / 2 * t, 0), Vec3(0, 1, 0), Vec3(0, 0, 1))
    },
    range: 0...1,
    profile: { t in
      let half = wrist + ((lateral - medial) / 2 - wrist) * smoothstep(0, 0.7, t)
      let depth = thickness.wrist / 2 + (thickness.knuckle - thickness.wrist) / 2 * t
      return Section(a: half, b: depth)
    },
    placement: .rigid(Placement(frame)))
  sweep.exponent = 3
  sweep.lobes = [Lobe(t: 0.3, width: 0.25, angle: 0.6, sharpness: 2, amount: 0.22)]
  return sweep
}

/// 손가락 하나: 마디 중심을 잇는 꺾인 축을 따라 쓸고, 끝은 끝마디 반지름만큼 둥글게 막는다 —
/// 막힌 끝이 마디 끝점(편 가운뎃손가락이면 마네킹의 손끝)에 닿는다.
func fingerSweep(_ spec: FingerSpec, joints j: [Vec3], frame: DetailFrame) -> Sweep {
  let lengths = (0..<3).map { simd.length(j[$0 + 1] - j[$0]) }
  let total = lengths.reduce(0, +)
  let r = spec.radii
  func locate(_ t: Double) -> (k: Int, s: Double, d: Double) {
    let d = t * total
    var k = 0
    var acc = 0.0
    while k < 2 && d > acc + lengths[k] {
      acc += lengths[k]
      k += 1
    }
    return (k, min(max((d - acc) / max(lengths[k], 1e-12), 0), 1), d)
  }
  return Sweep(
    axis: { t in
      let (k, s, _) = locate(t)
      let u = normalize(j[k + 1] - j[k])
      var e2 = Vec3(0, 0, 1) - u * u.z
      if simd.length(e2) < 1e-6 { e2 = Vec3(0, 1, 0) - u * u.y }
      e2 = normalize(e2)
      return (j[k] + (j[k + 1] - j[k]) * s, normalize(cross(e2, u)), e2)
    },
    // 엄지의 손허리뼈는 손바닥 덩어리(엄지두덩) 안에 묻혀 있어 그 바깥부터 쓴다.
    range: (spec.finger == .thumb ? 0.2 : 0)...1,
    profile: { t in
      let (k, s, d) = locate(t)
      var radius = r[k] + (r[k + 1] - r[k]) * s
      let fromTip = total - d
      if fromTip < r[3] {
        let q = 1 - fromTip / r[3]
        radius = r[3] * max(0, 1 - q * q).squareRoot()
      }
      return Section(a: radius, b: radius * 0.92)
    },
    placement: .rigid(Placement(frame)))
}

/// 말아 쥔 이웃 손가락들의 덩어리. 손가락마다 옆에서 본 단면을 네 모서리로 잡는다:
/// A 손등 쪽 밑동 관절(주먹의 손가락 뿌리 관절 선), B 가운데 마디 관절의 바깥(주먹 앞면과 아랫면의 모서리),
/// C 끝마디 관절의 바깥, D 손바닥에 닿는 손끝. 바깥 두 손가락의 단면이 덩어리의 옆면이고, 네 모서리를 손가락마다 잇는
/// 가로선이 덩어리의 모서리가 된다. 앞면(A–B)과 아랫면(B–C)에는 손가락 사이 선을 그어 몇 개인지 읽게 한다.
/// 안쪽 마디(손가락끼리 맞닿은 면, 손바닥 쪽으로 접힌 끝마디)는 그리지 않는다 — 원통을 하나씩 그리면 이 선들이 엉켜
/// 주먹으로 읽히지 않는다. 점마다 겉면 방향을 붙여 카메라 반대쪽 모서리는 가려진 선으로 그리게 한다.
func curledBundle(
  _ fingers: [Finger], anatomy: HandAnatomy, pose: HandPose, frame: DetailFrame
) -> DetailShapes {
  let a = Vec3(1, 0, 0)
  let n = Vec3(0, 0, 1)
  let palm = anatomy.thickness.knuckle / 2
  // 손가락마다 단면 네 모서리(엄지 쪽 옆으로 `shift`만큼 옮긴 것).
  func section(_ finger: Finger, shift: Double = 0) -> [Vec3] {
    let j = anatomy.joints(finger, pose: pose)
    let r = anatomy.spec(finger).radii
    let t = Vec3(0, shift, 0)
    return [
      j[0] + a * (r[0] * 0.35) - n * r[0],
      j[1] + (a + n) * (r[1] * 0.75),
      j[2] + (n * 0.8 - a * 0.6) * r[2],
      Vec3(j[3].x - r[3], j[3].y, max(j[3].z, palm)),
    ].map { $0 + t }
  }
  let lateral = fingers[0]
  let medial = fingers[fingers.count - 1]
  let outer = section(lateral, shift: anatomy.spec(lateral).radii[0])
  let inner = section(medial, shift: -anatomy.spec(medial).radii[0])
  // 단면 네 변(A–B 앞면, B–C 아랫면, C–D 손바닥 쪽, D–A 손바닥 안)의 바깥 방향. 단면 가운데에서 멀어지는 쪽이다.
  let center = outer.reduce(Vec3(0, 0, 0), +) / 4
  let faces = (0..<4).map { i -> Vec3 in
    let (p, q) = (outer[i], outer[(i + 1) % 4])
    let along = q - p
    var normal = normalize(Vec3(along.z, 0, -along.x))
    if dot(normal, (p + q) / 2 - center) < 0 { normal = -normal }
    return normal
  }
  /// 모서리 k(A·B·C·D)의 바깥 방향 — 맞닿은 두 면의 가운데.
  func corner(_ k: Int) -> Vec3 { normalize(faces[(k + 3) % 4] + faces[k]) }

  var shapes = DetailShapes()
  shapes.curves.append(frame.curve(outer, closed: true, normals: [Vec3(0, 1, 0)]))
  shapes.curves.append(frame.curve(inner, closed: true, normals: [Vec3(0, -1, 0)]))
  let middles = fingers.map { section($0) }
  for k in 0..<4 {
    shapes.curves.append(
      frame.curve(
        [outer[k]] + middles.map { $0[k] } + [inner[k]], normals: [corner(k)]))
  }
  // 손가락 사이 선: 앞면(A→B)에서 아랫면(B→C)으로 모서리를 넘어간다.
  for (f, g) in zip(fingers, fingers.dropFirst()) {
    let (rf, rg) = (anatomy.spec(f).radii[0], anatomy.spec(g).radii[0])
    let (sf, sg) = (section(f, shift: -rf), section(g, shift: rg))
    let line = (0..<3).map { (sf[$0] + sg[$0]) / 2 }
    shapes.curves.append(frame.curve(line, normals: [faces[0], corner(1), faces[1]]))
  }
  return shapes
}
