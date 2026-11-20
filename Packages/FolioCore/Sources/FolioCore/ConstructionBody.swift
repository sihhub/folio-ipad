import Foundation
import simd

// 명세 「가이드 그림체」의 몸: 달걀형 가슴(갈비뼈)과 그릇형 골반을 척추 S곡선으로 잇고, 팔다리는 근육 덩어리가 붙은
// 관으로 쓸어 만든다. 자세 잡은 뼈대(`PosedBody`)에 붙여 3D로 만들고(보는 쪽과 상관없음), 그리는 쪽이 정해지면
// `ConstructionDrawing`이 윤곽과 겉면 선을 뽑는다 — 설정화(정사영)와 장면(원근)이 같은 몸을 쓴다.

/// 몸 윤곽의 볼륨(그리기 보조라 약속에 들지 않는다). 체형이 정하고 과장이 대비를 키운다.
struct BodyVolume: Sendable, Equatable {
  /// 팔다리 굵기 배수.
  var girth = 1.0
  /// 근육 덩어리 부푸는 배수.
  var muscle = 1.0
  /// 가슴 달걀의 폭·깊이 배수와 위쪽이 넓은 정도(역삼각).
  var rib = 1.0
  var ribDepth = 1.0
  var ribTaper = 0.18
  /// 허리·골반 폭 배수.
  var waist = 1.0
  var pelvis = 1.0
  /// 배·가슴·엉덩이 앞뒤 볼륨.
  var belly = 0.0
  var bust = 0.0
  var glute = 0.0
  var neck = 1.0
  /// 턱 끝이 둥근 정도.
  var chinRound = 0.2
  /// 데포르메 정도(0~1). 손발·얼굴을 낮은 등신처럼 그리고 근육을 지운다.
  var deform = 0.0

  init(_ build: ProportionSet.Build = .standard, exaggeration e: Double = 0) {
    switch build {
    case .standard:
      break
    case .slim:
      (girth, muscle, rib, ribDepth, ribTaper) = (0.82, 0.6, 0.9, 0.9, 0.1)
      (waist, pelvis, neck, chinRound) = (0.9, 0.92, 0.88, 0.1)
    case .muscular:
      (girth, muscle, rib, ribDepth, ribTaper) = (1.14, 2.3, 1.14, 1.12, 0.28)
      (waist, pelvis, neck, chinRound) = (0.96, 1, 1.4, 0.35)
    case .heavy:
      (girth, muscle, rib, ribDepth, ribTaper) = (1.36, 0.8, 1.22, 1.3, 0.03)
      (waist, pelvis, neck, chinRound) = (1.5, 1.28, 1.45, 0.85)
      belly = 0.35
    case .feminine:
      (girth, muscle, rib, ribDepth, ribTaper) = (0.88, 0.45, 0.88, 0.94, 0.04)
      (waist, pelvis, neck, chinRound) = (0.8, 1.16, 0.84, 0.12)
      bust = 1
      glute = 0.18
    case .deformed:
      (girth, muscle, rib, ribDepth, ribTaper) = (1.15, 0.25, 1, 1.08, 0)
      (waist, pelvis, neck, chinRound) = (1.12, 1.05, 0.92, 1)
      belly = 0.18
      deform = 0.85
    }
    // 과장: 체형이 보통에서 벗어난 만큼을 키우고, 어깨와 허리의 대비·근육을 소년만화처럼 더한다.
    // 근육은 키울수록 물결처럼 울퉁불퉁해지므로 몫을 절반쯤만 반영하고, 달걀 기울기는 방패꼴이 되기 전에 멈춘다.
    let c = 1 + e
    func amplified(_ v: Double) -> Double { 1 + (v - 1) * c }
    // 데포르메는 팔다리를 더 굵히지 않는다 — 굵어진 어깨세모근이 어깨를 머리 폭 밖으로 밀어내지 않게.
    if deform == 0 { girth = 1 + (girth - 1) * (1 + 0.5 * e) }
    rib = 1 + (rib - 1) * (1 + 0.5 * e)
    ribDepth = amplified(ribDepth)
    // 허리는 잘록한 쪽만 키운다. 넓은 허리(육중형·데포르메)까지 키우면 과장할수록 어깨와 허리의 대비가 줄어 통이 된다
    // — 명세는 모든 체형에서 과장할수록 대비가 커진다.
    waist = (waist < 1 ? amplified(waist) : waist) * (1 - 0.14 * e)
    pelvis = amplified(pelvis)
    neck = amplified(neck)
    muscle = 1 + 0.55 * (amplified(muscle) * (1 + 0.3 * e) - 1)
    ribTaper = min(ribTaper * c + 0.06 * e, 0.38)
    belly *= c
    glute *= c
  }
}

/// 몸통 덩어리의 크기(쉬는 자세 높이, 머리 배수). 그림과 카메라가 들어가면 안 되는 부피가 같은 값을 쓴다.
struct TorsoSize: Sendable, Equatable {
  /// 가슴 달걀: 가운데 높이, 반높이, 반폭, 반깊이, 위가 넓은 정도.
  let ribCenter: Double
  let ribHalfHeight: Double
  let ribHalfWidth: Double
  let ribHalfDepth: Double
  let ribTaper: Double
  /// 골반 그릇: 바닥, 테두리 높이, 테두리 반폭·반깊이.
  let pelvisBottom: Double
  let pelvisRim: Double
  let pelvisHalfWidth: Double
  let pelvisHalfDepth: Double

  init(lines l: HeightLines, width w: Double, shift: JointShift, volume v: BodyVolume) {
    let torso = l.shoulder - l.crotch
    ribCenter = l.shoulder - 0.3 * torso
    ribHalfHeight = 0.33 * torso
    // 가슴은 어깨 폭을 고친 만큼 일부만 따라간다 — 다 따라가면 어깨 관절보다 넓어진다.
    ribHalfWidth = 0.6 * w * v.rib + 0.3 * shift.shoulder
    ribHalfDepth = 0.44 * w * v.ribDepth
    ribTaper = v.ribTaper
    pelvisBottom = l.crotch - 0.06 * torso
    pelvisRim = l.crotch + 0.28 * torso
    pelvisHalfWidth = (0.52 * w + 0.9 * shift.hip) * v.pelvis
    pelvisHalfDepth = 0.4 * w * (0.8 + 0.2 * v.pelvis)
  }

  /// 달걀 단면(t: 0 = 아래 끝 ~ 1 = 위 끝). 위가 넓은 달걀이라 역삼각 상체가 된다.
  func rib(_ t: Double) -> Section {
    let v = 2 * t - 1
    let r = max(0, 1 - v * v).squareRoot()
    return Section(
      a: ribHalfWidth * r * (1 + ribTaper * v), b: ribHalfDepth * r * (1 + 0.4 * ribTaper * v))
  }

  /// 그릇 단면(t: 0 = 바닥 ~ 1 = 테두리). 아래가 둥글게 모이고 테두리에서 가장 넓다.
  func pelvis(_ t: Double) -> Section {
    let r = max(0, 1 - (1 - t) * (1 - t)).squareRoot()
    return Section(a: pelvisHalfWidth * r * (0.92 + 0.08 * t), b: pelvisHalfDepth * r)
  }

  /// 달걀의 가장 넓은 반폭(위가 넓은 만큼 가운데보다 조금 위에서).
  var ribMaxHalfWidth: Double {
    (0...20).map { rib(0.5 + Double($0) / 40).a }.max() ?? ribHalfWidth
  }
}

/// 자세 잡은 몸의 3D 덩어리(보는 쪽과 상관없음).
struct BodyForms: Sendable {
  let body: PosedBody
  var torso = DetailShapes()
  var neck = DetailShapes()
  var head = DetailShapes()
  var limbs: [(chain: LimbChain, shapes: DetailShapes)] = []

  /// `hands`·`toeBend`는 모션의 손 모양·발가락 젖힘(`PosePreset`). 적지 않은 손은 느슨히 굽힌 손이다.
  init(_ body: PosedBody, hands: [Side: HandShape] = [:], toeBend: [Side: Double] = [:]) {
    self.body = body
    let builder = FormBuilder(body: body)
    torso = builder.torso()
    neck = builder.neck()
    head = headDetail(
      bone: body.joint(.head), rotation: body.rotation[.head], size: body.skeleton.headSize)
    for chain in LimbChain.all {
      var shapes = builder.limb(chain)
      let end = chain.bones[2]
      switch chain.kind {
      case .arm:
        var hand = handDetail(
          wrist: body.joint(end), rotation: body.rotation[end], side: chain.side,
          size: body.skeleton.handSize, pose: (hands[chain.side] ?? .relaxed).pose)
        hand.tag(.hand)
        shapes.append(hand)
      case .leg:
        var foot = footDetail(
          ankle: body.joint(end), rotation: body.rotation[end], side: chain.side,
          size: body.skeleton.footSize, toeBend: toeBend[chain.side] ?? 0)
        foot.tag(.foot)
        shapes.append(foot)
      }
      limbs.append((chain, shapes))
    }
  }

}

/// 최근에 만든 몸 덩어리. 장면은 카메라를 끄는 동안 같은 몸(모션·비율)을 매번 다시 그리는데, 몸 덩어리를 만드는 데가
/// 그리기보다 무거워서 기억해 둔다. 몸은 모션과 비율로만 정해지므로(`nil` 모션 = 설정화 A자 자세) 그 둘을 키로 쓴다.
/// 그리기는 메인 스레드 밖 여러 곳에서 불리므로 잠금으로 지킨다.
final class BodyFormsCache: @unchecked Sendable {
  static let shared = BodyFormsCache()

  struct Key: Equatable {
    let motion: Motion?
    let proportions: ProportionSet
  }

  private let lock = NSLock()
  private var entries: [(key: Key, forms: BodyForms)] = []
  /// 설정화·장면 미리보기와 정식 그림이 번갈아 와도 서로 밀어내지 않을 만큼.
  private let capacity = 4

  func forms(_ key: Key, make: () -> BodyForms) -> BodyForms {
    lock.lock()
    if let index = entries.firstIndex(where: { $0.key == key }) {
      let entry = entries.remove(at: index)
      entries.append(entry)
      lock.unlock()
      return entry.forms
    }
    lock.unlock()
    let forms = make()
    lock.lock()
    entries.append((key, forms))
    if entries.count > capacity { entries.removeFirst(entries.count - capacity) }
    lock.unlock()
    return forms
  }
}

extension DetailShapes {
  /// 종류를 정하지 않은 면·선에 종류를 붙인다(손·발은 관절 원까지 손·발 선으로 긋는다).
  mutating func tag(_ kind: GuideStroke.Kind) {
    surfaces = surfaces.map {
      $0.kind == nil ? SurfaceGrid(points: $0.points, centers: $0.centers, kind: kind) : $0
    }
    curves = curves.map {
      $0.kind == nil
        ? DetailCurve(points: $0.points, closed: $0.closed, normals: $0.normals, kind: kind) : $0
    }
    spheres = spheres.map {
      $0.kind == nil
        ? DetailSphere(center: $0.center, radius: $0.radius, role: $0.role, kind: kind) : $0
    }
  }
}

/// 몸 덩어리를 만드는 쪽. 모양 수치(머리 배수, 폭 비율 w의 배수)는 그리기 보조라 약속에 들지 않는다.
private struct FormBuilder {
  let body: PosedBody
  var s: Skeleton { body.skeleton }
  var v: BodyVolume { s.volume }
  var size: TorsoSize { s.torsoSize }

  // MARK: 몸통

  var ribcage: Sweep {
    let w = s.width
    let size = size
    var sweep = Sweep(
      axis: straightAxis(
        Vec3(0, size.ribCenter - size.ribHalfHeight, -0.02 * w),
        Vec3(0, size.ribCenter + size.ribHalfHeight, -0.04 * w), lateral: Vec3(1, 0, 0),
        front: Vec3(0, 0, 1)),
      range: 0...1, profile: size.rib, placement: .rigid(.bone(body, .chest)))
    for side in [1.0, -1.0] {
      if v.bust > 0 {
        sweep.lobes.append(
          Lobe(
            t: 0.58, width: 0.16, angle: .pi / 2 - side * 0.55, sharpness: 6, amount: 0.16 * v.bust)
        )
      }
      if v.muscle > 1.2 {
        // 큰가슴근: 앞면 위쪽이 판처럼 부푼다.
        sweep.lobes.append(
          Lobe(
            t: 0.68, width: 0.18, angle: .pi / 2 - side * 0.5, sharpness: 4,
            amount: 0.05 * (v.muscle - 1)))
      }
    }
    return sweep
  }

  /// 골반 그릇. 앞으로 조금 기울어 앞 테두리가 낮다.
  var pelvis: Sweep {
    let w = s.width
    let size = size
    var sweep = Sweep(
      axis: { t in
        (
          Vec3(0, size.pelvisBottom + (size.pelvisRim - size.pelvisBottom) * t, -0.03 * w * t),
          Vec3(1, 0, 0), normalize(Vec3(0, -0.16, 1))
        )
      },
      range: 0...1, profile: size.pelvis, placement: .rigid(.bone(body, .hips)))
    if v.glute > 0 {
      sweep.lobes.append(Lobe(t: 0.45, width: 0.3, angle: -.pi / 2, sharpness: 2, amount: v.glute))
    }
    return sweep
  }

  /// 허리: 달걀 아래와 그릇 위를 잇는 옆구리. 위아래 뼈를 섞어 따라서 몸을 비틀면 함께 꼬인다.
  var waist: Sweep {
    let l = s.lines
    let torso = l.shoulder - l.crotch
    let w = s.width
    let size = size
    let ribBottom = size.ribCenter - size.ribHalfHeight
    let y0 = l.crotch + 0.18 * torso
    let y1 = ribBottom + 0.2 * 2 * size.ribHalfHeight
    let pel = size.pelvis((y0 - size.pelvisBottom) / (size.pelvisRim - size.pelvisBottom))
    let rib = size.rib((y1 - ribBottom) / (2 * size.ribHalfHeight))
    let halfWidth = (0.42 * w + s.shift.torso(at: 0.35)) * v.waist
    let halfDepth = 0.33 * w * (0.7 + 0.3 * v.ribDepth)
    let tw = (l.guide.waist - y0) / (y1 - y0)
    let f = smoothKeys([
      (t: 0, v: [pel.a, pel.b]), (t: tw, v: [halfWidth, halfDepth]),
      (t: 1, v: [rib.a * 0.99, rib.b * 0.99]),
    ])
    var sweep = Sweep(
      axis: straightAxis(
        Vec3(0, y0, -0.03 * w), Vec3(0, y1, -0.02 * w), lateral: Vec3(1, 0, 0),
        front: Vec3(0, 0, 1)),
      range: 0...1,
      profile: { t in
        let k = f(t)
        return Section(a: k[0], b: k[1])
      },
      placement: .blend([.bone(body, .hips), .bone(body, .chest)]) { t in
        let k = smoothstep(0.1, 0.9, t)
        return [1 - k, k]
      })
    if v.belly > 0 {
      sweep.lobes.append(
        Lobe(t: 0.35, width: 0.45, angle: .pi / 2, sharpness: 1.5, amount: v.belly))
    }
    return sweep
  }

  func torso() -> DetailShapes {
    var shapes = DetailShapes()
    let (rib, pel, wst) = (ribcage, pelvis, waist)
    shapes.surfaces = [
      rib.grid(around: 44, along: 22), pel.grid(around: 44, along: 16),
      wst.grid(around: 36, along: 10),
    ]
    // 골반 테두리(그릇이 어느 쪽으로 기울었는지)와 앞 가운데선(몸통이 어디를 보는지).
    shapes.curves = [
      pel.ring(1, kind: .construction),
      rib.meridian(.pi / 2, from: 0.93, to: 0.06, kind: .construction),
      wst.meridian(.pi / 2, from: 0, to: 1, count: 10, kind: .construction),
      pel.meridian(.pi / 2, from: 1, to: 0.08, kind: .construction),
    ]
    shapes.curves.append(spine())
    shapes.curves += shoulderGirdle()
    return shapes
  }

  /// 척추: 머리 밑 → 목 → 등(뒤로 굽음) → 허리(앞으로 굽음) → 엉치. 몸 안쪽 선이라 늘 실선(겉면 방향 없음)이다.
  func spine() -> DetailCurve {
    let l = s.lines
    let torso = l.shoulder - l.crotch
    let depth = size.ribHalfDepth
    let head = s.rest[.head]
    let keys: [(Vec3, Bone)] = [
      (Vec3(0, head.y + 0.04, -0.1), .head),
      (Vec3(0, l.shoulder + 0.05, -0.5 * depth), .neck),
      (Vec3(0, l.shoulder - 0.3 * torso, -0.82 * depth), .chest),
      (Vec3(0, l.shoulder - 0.62 * torso, -0.62 * depth), .spine),
      (Vec3(0, l.crotch + 0.32 * torso, -0.38 * depth), .spine),
      (Vec3(0, l.crotch + 0.12 * torso, -0.62 * depth), .hips),
      (Vec3(0, l.crotch - 0.02 * torso, -0.45 * depth), .hips),
    ]
    let posed = keys.map { body.attached($0.0, to: $0.1) }
    return DetailCurve(points: catmullRom(posed, samples: 8), closed: false, kind: .construction)
  }

  /// 어깨 끝: 위팔 윗끝의 둥근 덩어리(어깨세모근)에서 가슴 위쪽으로 가장 높은 점(쉬는 자세 가슴 좌표). 승모근이 여기서
  /// 어깨세모근과 만나 한 선으로 이어진다. 든 팔은 덩어리가 몸통 안으로 들어가므로 관절 바로 바깥(어깨세모근이 뭉치는 곳)까지
  /// 본다 — 팔을 들면 어깨 끝도 따라 올라간다.
  func shoulderTop(_ chain: LimbChain) -> Vec3 {
    let arm = limbSweeps(chain)[0]
    let cap = shoulderCap(chain)
    let end = max(cap.start + cap.length, 0.05)
    let toChest = body.rotation[.chest].transpose
    let (origin, rest) = (body.origin[.chest], s.rest[.chest])
    var top = Vec3(0, -Double.infinity, 0)
    for i in 0...16 {
      let t = cap.start + (end - cap.start) * Double(i) / 16
      for k in 0..<48 {
        let q = toChest * (arm.point(t, 2 * .pi * Double(k) / 48) - origin) + rest
        if q.y > top.y { top = q }
      }
    }
    return top
  }

  /// 어깨선(목 옆 → 어깨 끝, 승모근)과 빗장뼈. 어깨선은 앞·뒤 어디서 봐도 윤곽이라 겉면 방향을 두지 않는다.
  /// 승모근은 목 옆 가운데쯤에서 내려와 어깨 끝에서 거의 수평이 된다 — 목이 어깨에 묻히지 않고 드러나게(명세 「어깨」).
  func shoulderGirdle() -> [DetailCurve] {
    let l = s.lines
    let w = s.width
    let neckHalf = 0.135 * w * v.neck
    var curves: [DetailCurve] = []
    for side in Side.allCases {
      let sx = side.sign
      let chain = LimbChain(kind: .arm, side: side)
      let shoulderX = s.rest[chain.bones[0]].x
      let top = shoulderTop(chain)
      let neckBase = Vec3(sx * neckHalf * 0.95, l.shoulder + 0.5 * (l.chin - l.shoulder), -0.03 * w)
      let middle = Vec3(
        sx * (abs(neckBase.x) + (abs(top.x) - abs(neckBase.x)) * 0.4),
        neckBase.y - (neckBase.y - top.y) * 0.7, -0.04 * w)
      let keys = catmullRom([neckBase, middle, top], samples: 8)
      // 목 쪽은 목을, 어깨 쪽은 가슴을 따른다. 사이를 섞어 고개를 돌려도 선이 끊기지 않게.
      let trapezius = keys.indices.map { i -> Vec3 in
        let k = 1 - smoothstep(0, 0.5, Double(i) / Double(keys.count - 1))
        return body.attached(keys[i], to: .neck) * k + body.attached(keys[i], to: .chest) * (1 - k)
      }
      curves.append(DetailCurve(points: trapezius, closed: false, kind: .torso))
      let notch = Vec3(sx * 0.035 * w, l.shoulder + 0.01, 0.3 * w)
      let acromion = Vec3(shoulderX - sx * 0.07 * w, l.shoulder + 0.06 * w, 0.06 * w)
      let bend = Vec3(
        sx * (abs(notch.x) + (abs(acromion.x) - abs(notch.x)) * 0.45), l.shoulder + 0.03, 0.27 * w)
      let clavicle = catmullRom([notch, bend, acromion], samples: 6).map {
        body.attached($0, to: .chest)
      }
      let up = body.rotation[.chest] * normalize(Vec3(0, 0.5, 1))
      curves.append(
        DetailCurve(
          points: clavicle, closed: false, normals: clavicle.map { _ in up }, kind: .construction))
    }
    return curves
  }

  // MARK: 목

  func neck() -> DetailShapes {
    let l = s.lines
    let w = s.width
    let headY = s.rest[.head].y
    let (a, b) = (0.135 * w * v.neck, 0.145 * w * v.neck)
    let sections = keyedSections(
      [(0, a * 1.22, b * 1.1), (0.45, a, b), (1, a * 0.96, b * 1.02)], scale: 1)
    let sweep = Sweep(
      axis: straightAxis(
        Vec3(0, l.shoulder - 0.02, -0.03 * w), Vec3(0, headY + 0.1, -0.05), lateral: Vec3(1, 0, 0),
        front: Vec3(0, 0, 1)),
      range: 0...1, profile: sections,
      placement: .blend([.bone(body, .chest), .bone(body, .neck), .bone(body, .head)]) { t in
        let k1 = smoothstep(0, 0.45, t)
        let k2 = smoothstep(0.55, 1, t)
        return [1 - k1, k1 * (1 - k2), k1 * k2]
      })
    var shapes = DetailShapes()
    shapes.surfaces = [sweep.grid(around: 28, along: 10, kind: .limb)]
    // 목빗근: 귀 뒤 → 목 앞 아래(빗장뼈 사이). 두 줄이 V로 모인다.
    let face = HeadAnatomy(heads: s.detailHeads, round: v.chinRound)
    let headSize = s.headSize
    let axis = body.joint(.neck)
    for side in Side.allCases {
      let sx = side.sign
      let mastoid = body.attached(
        s.rest[.head] + Vec3(sx * 0.27, headSize.top - face.nose - 0.02, -0.12), to: .head)
      let notch = body.attached(Vec3(sx * 0.03 * w, l.shoulder + 0.02, 0.2 * w), to: .chest)
      let middle = body.attached(
        Vec3(sx * 0.1 * w * v.neck, (l.shoulder + headY) / 2 + 0.05, 0.1 * w * v.neck), to: .neck)
      let points = catmullRom([mastoid, middle, notch], samples: 8)
      let normals = points.map { p -> Vec3 in
        let d = p - axis
        return normalize(Vec3(d.x, 0, d.z) + body.rotation[.neck] * Vec3(0, 0, 0.3))
      }
      shapes.curves.append(
        DetailCurve(points: points, closed: false, normals: normals, kind: .headDetail))
    }
    return shapes
  }

  // MARK: 팔다리

  /// 위팔 윗끝(어깨세모근 덩어리)을 둥글게 닫는 곳과 닫는 길이(위팔 축 t). 관절 뒤쪽 끝은 팔을 내리면 위로, 들면 몸통 안으로
  /// 돈다. 내린 팔에서 길게 뻗으면 어깨를 으쓱한 것처럼 어깨선 위로 솟으므로(명세 「어깨」) 관절 바로 뒤에서 닫고, 수평보다 든
  /// 팔은 길게 뻗어 어깨가 몸통으로 이어지게 한다 — 든 팔을 짧게 닫으면 관절에 꽂은 인형 팔처럼 보인다. 내린 팔의 길이는
  /// 팔 굵기에 묶어 등신·체형과 상관없이 같은 둥근 모양이 되게 한다.
  func shoulderCap(_ chain: LimbChain) -> (start: Double, length: Double, raised: Double) {
    let b = chain.bones
    let upperArm = length(s.rest[b[1]] - s.rest[b[0]])
    let wg = s.width * v.girth
    let lowered = (start: -0.04 * wg / upperArm, length: 0.2 * wg / upperArm)
    let raised = (start: -0.3, length: 0.26)
    let d = body.rotation[.chest].transpose * (body.joint(b[1]) - body.joint(b[0]))
    let elevation = acos(min(max(-d.y / length(d), -1), 1)) * 180 / .pi
    let k = smoothstep(75, 115, elevation)
    return (
      lowered.start + (raised.start - lowered.start) * k,
      lowered.length + (raised.length - lowered.length) * k, k
    )
  }

  /// 위·아래 마디의 면. 단면 각: 0 = 바깥(팔은 쉬는 자세의 위), π/2 = 앞, π = 안쪽, −π/2 = 뒤.
  func limbSweeps(_ chain: LimbChain) -> [Sweep] {
    let w = s.width
    let g = v.girth
    let m = v.muscle * (1 - 0.7 * v.deform)
    let b = chain.bones
    let (a0, a1, a2) = (s.rest[b[0]], s.rest[b[1]], s.rest[b[2]])
    let (lateral, medial, front, back) = (0.0, Double.pi, Double.pi / 2, -Double.pi / 2)
    let sign = chain.side.sign
    let upper = SweepPlacement.rigid(.bone(body, b[0]))
    let lower = SweepPlacement.rigid(.bone(body, b[1]))
    switch chain.kind {
    case .arm:
      let (up, forward) = (Vec3(0, 1, 0), Vec3(0, 0, 1))
      let (start, cap, raised) = shoulderCap(chain)
      var arm = Sweep(
        axis: straightAxis(a0, a1, lateral: up, front: forward), range: start...1.06,
        profile: capped(
          keyedSections(
            [
              (start, 0.16, 0.15), (0.02, 0.17, 0.15), (0.3, 0.15, 0.14), (0.6, 0.13, 0.135),
              (0.88, 0.108, 0.11), (1.06, 0.095, 0.1),
            ], scale: w * g), start: start, length: cap),
        placement: upper)
      arm.lobes = [
        // 데포르메는 어깨세모근도 둥글게 줄인다 — 머리 폭 안에 든 어깨(`Skeleton.deltoidReach`)를 넘지 않게.
        Lobe(
          t: 0.12, width: 0.22, angle: lateral, sharpness: 1,
          amount: (0.24 + 0.08 * m) * (1 - 0.6 * v.deform)),
        Lobe(t: 0.56, width: 0.2, angle: front, sharpness: 2.5, amount: 0.18 * m),
        Lobe(t: 0.42, width: 0.24, angle: back + 0.3, sharpness: 2, amount: 0.14 * m),
        // 내린 팔은 겨드랑이 쪽 윗끝을 얇게 깎아, 둥근 끝이 몸통 쪽으로 말려 들어가 관절 공처럼 보이지 않게 한다.
        Lobe(
          t: start + 0.5 * cap, width: 0.5 * cap, angle: medial, sharpness: 1.5,
          amount: -0.3 * (1 - raised)),
      ]
      var forearm = Sweep(
        axis: straightAxis(a1, a2, lateral: up, front: forward), range: -0.05...1,
        profile: keyedSections(
          [
            (-0.05, 0.1, 0.105), (0.2, 0.115, 0.12), (0.5, 0.092, 0.1), (0.85, 0.062, 0.082),
            (1, 0.056, 0.078),
          ],
          scale: w * g),
        placement: lower)
      forearm.lobes = [
        Lobe(t: 0.2, width: 0.2, angle: lateral + 0.7, sharpness: 2, amount: 0.24 * m),
        Lobe(t: 0.26, width: 0.22, angle: medial - 0.5, sharpness: 2, amount: 0.12 * m),
      ]
      return [arm, forearm]
    case .leg:
      let (out, forward) = (Vec3(sign, 0, 0), Vec3(0, 0, 1))
      var thigh = Sweep(
        axis: straightAxis(a0, a1, lateral: out, front: forward), range: -0.14...1.05,
        profile: keyedSections(
          [
            (-0.14, 0.24, 0.24), (0.05, 0.3, 0.28), (0.35, 0.27, 0.26), (0.7, 0.2, 0.2),
            (0.95, 0.15, 0.145), (1.05, 0.14, 0.14),
          ], scale: w * g),
        placement: upper)
      // 허벅지 안쪽이 가운데를 넘지 않게 눌러 둔다 — 굵은 다리끼리 안쪽 선이 꼬이지 않게.
      thigh.minimumX = (sign, 0.015 * w)
      thigh.lobes = [
        Lobe(t: 0.02, width: 0.13, angle: lateral, sharpness: 2, amount: 0.12 + v.glute * 0.5),
        Lobe(t: 0.4, width: 0.26, angle: lateral + 0.25, sharpness: 2, amount: 0.1 * m),
        Lobe(t: 0.45, width: 0.26, angle: front, sharpness: 2, amount: 0.08 * m),
        Lobe(t: 0.8, width: 0.12, angle: medial - 0.5, sharpness: 2, amount: 0.18 * m),
        Lobe(t: 0.4, width: 0.26, angle: back, sharpness: 2, amount: 0.06 * m),
        Lobe(t: 0.2, width: 0.2, angle: medial, sharpness: 2, amount: 0.08),
      ]
      // 장딴지는 안쪽 덩어리가 바깥보다 낮고 크다. 복사뼈는 안쪽이 높다.
      var shin = Sweep(
        axis: straightAxis(a1, a2, lateral: out, front: forward), range: -0.04...1,
        profile: keyedSections(
          [
            (-0.04, 0.14, 0.14), (0.1, 0.14, 0.135), (0.35, 0.128, 0.125), (0.65, 0.092, 0.088),
            (0.92, 0.066, 0.064), (1, 0.064, 0.062),
          ], scale: w * g),
        placement: lower)
      shin.lobes = [
        Lobe(t: 0.27, width: 0.16, angle: -0.75, sharpness: 1.6, amount: 0.26 * m),
        Lobe(t: 0.34, width: 0.16, angle: -2.35, sharpness: 1.6, amount: 0.32 * m),
        Lobe(t: 0.2, width: 0.2, angle: front - 0.4, sharpness: 2, amount: 0.05 * m),
        Lobe(t: 0.99, width: 0.05, angle: lateral, sharpness: 2, amount: 0.12),
        Lobe(t: 0.95, width: 0.05, angle: medial, sharpness: 2, amount: 0.12),
      ]
      return [thigh, shin]
    }
  }

  func limb(_ chain: LimbChain) -> DetailShapes {
    var shapes = DetailShapes()
    // 위팔은 윗끝의 짧은 둥근 덩어리(어깨)가 모나지 않게 줄을 더 둔다.
    shapes.surfaces = limbSweeps(chain).enumerated().map { i, sweep in
      sweep.grid(around: 32, along: chain.kind == .arm && i == 0 ? 28 : 16, kind: .limb)
    }
    // 관절 표시: 어깨·팔꿈치·손목·고관절·무릎·발목.
    shapes.spheres = chain.bones.map {
      DetailSphere(
        center: body.joint($0), radius: s.jointRadius($0) * 0.7, role: .joint, kind: .joint)
    }
    return shapes
  }
}

/// 쉬는 자세 좌표의 직선 축. e1은 `lateral`, e2는 `front`를 축에 수직으로 맞춘 것이다.
func straightAxis(_ a: Vec3, _ b: Vec3, lateral: Vec3, front: Vec3) -> (Double) -> (
  c: Vec3, e1: Vec3, e2: Vec3
) {
  let u = normalize(b - a)
  let e1 = normalize(lateral - u * dot(lateral, u))
  let e2 = normalize(front - u * dot(front, u) - e1 * dot(front, e1))
  return { t in (a + (b - a) * t, e1, e2) }
}

// MARK: - 그리기

/// 먼 쪽 팔다리 판정. 줄기마다 뿌리 관절(어깨·고관절)이 반대쪽 뿌리에 비해 보는 사람 반대편으로 20° 넘게 돌아가 있으면
/// 먼 쪽 줄기로 본다. 먼 쪽 줄기 가운데서도 몸통 뼈(팔은 가슴, 다리는 골반)보다 먼 곳만 뒤쪽으로 둔다 — 먼 쪽 팔이라도
/// 앞으로 뻗으면 몸통 앞으로 나와 보이기 때문이다. 정면·뒤에서는 양쪽이 같은 깊이라 아무것도 뒤로 가지 않는다.
struct LimbVisibility {
  let body: PosedBody
  let view: GuideView

  private static let farSide = sin(20.0 * Double.pi / 180)

  func isFarSide(_ chain: LimbChain) -> Bool {
    let opposite = LimbChain(kind: chain.kind, side: chain.side == .left ? .right : .left)
    let root = body.joint(chain.bones[0])
    let other = body.joint(opposite.bones[0])
    let outward = Vec3(root.x - other.x, 0, root.z - other.z)
    let e = view.toEye((root + other) / 2)
    let toward = Vec3(e.x, 0, e.z)
    guard length(outward) > 1e-9, length(toward) > 1e-9 else { return false }
    return dot(normalize(outward), normalize(toward)) < -Self.farSide
  }

  func isBehind(_ point: Vec3, in chain: LimbChain) -> Bool {
    isFarSide(chain) && view.depth(point) > view.depth(body.joint(chain.core))
  }
}

/// 그리기 전의 3D 선 한 줄.
struct GuideLine: Sendable {
  var points: [Vec3]
  var closed: Bool
  var kind: GuideStroke.Kind
  /// 보는 사람에게서 가려진 선 — 장면은 점선으로 옅게, 설정화는 긋지 않는다.
  var isBehind: Bool
}

/// 몸 덩어리를 한 보는 쪽에서 그린다: 면은 윤곽, 겉면 선은 보이는 쪽·가려진 쪽으로 나누고, 먼 쪽 팔다리는 몸통 뒤로 간 곳을 가린다.
struct ConstructionDrawing {
  let forms: BodyForms
  let view: GuideView

  var body: PosedBody { forms.body }

  /// 머리 원의 점 수 — 장면의 빠른 구도가 머리 끝을 맞출 때와 같아야 그린 머리 끝이 맞춘 자리에 온다.
  static let headCount = headOutlineCount

  var lines: [GuideLine] {
    var out: [GuideLine] = []
    out += draw(forms.torso, default: .torso, behind: { _ in false })
    for (chain, shapes) in forms.limbs {
      out += draw(shapes, default: .limb, behind: { isBehind($0, in: chain) })
    }
    let occluders = forms.head.spheres.filter { $0.role == .occluder }
    out += draw(forms.neck, default: .limb, behind: { _ in false }).flatMap {
      cut($0, by: occluders)
    }
    out += draw(forms.head, default: .headDetail, behind: { _ in false })
    return out
  }

  // MARK: 뒤쪽 판정

  var visibility: LimbVisibility { LimbVisibility(body: body, view: view) }

  func isFarSide(_ chain: LimbChain) -> Bool { visibility.isFarSide(chain) }

  func isBehind(_ point: Vec3, in chain: LimbChain) -> Bool {
    visibility.isBehind(point, in: chain)
  }

  // MARK: 모양 → 선

  /// `behind`는 줄기 단위 뒤쪽 판정이고, 겉면 방향이 있는 선은 거기에 더해 스스로 보는 사람 반대쪽을 보는 부분을 나눈다.
  func draw(
    _ shapes: DetailShapes, default kind: GuideStroke.Kind, behind: (Vec3) -> Bool
  ) -> [GuideLine] {
    var out: [GuideLine] = []
    for grid in shapes.surfaces {
      for line in grid.contours(view) {
        out.append(
          GuideLine(
            points: line.points, closed: line.closed, kind: grid.kind ?? kind,
            isBehind: behind(middle(line.points))))
      }
    }
    for sphere in shapes.spheres where sphere.role != .occluder {
      let mass = sphere.role == .mass
      let ring = view.sphereOutline(
        center: sphere.center, radius: sphere.radius, count: mass ? Self.headCount : 20)
      out.append(
        GuideLine(
          points: ring, closed: true, kind: mass ? .head : sphere.kind ?? .joint,
          isBehind: behind(sphere.center)))
    }
    for curve in shapes.curves {
      out += split(curve, kind: curve.kind ?? kind, behind: behind(middle(curve.points)))
    }
    for shell in shapes.hair {
      out += hair(shell)
    }
    return out
  }

  private func middle(_ points: [Vec3]) -> Vec3 {
    points.reduce(Vec3(0, 0, 0), +) / Double(max(points.count, 1))
  }

  /// 겉면 방향이 보는 쪽(살짝 넘어간 윤곽 근처까지)인 점이 이어진 구간은 실선, 나머지는 가려진 선.
  func split(_ curve: DetailCurve, kind: GuideStroke.Kind, behind: Bool) -> [GuideLine] {
    let points = curve.points
    guard points.count >= 2 else { return [] }
    guard let normals = curve.normals, !behind else {
      return [GuideLine(points: points, closed: curve.closed, kind: kind, isBehind: behind)]
    }
    func shown(_ i: Int) -> Bool { dot(normals[i], view.toEye(points[i])) > -0.05 }
    let order = Array(points.indices) + (curve.closed ? [0] : [])
    if order.allSatisfy(shown) {
      return [GuideLine(points: points, closed: curve.closed, kind: kind, isBehind: false)]
    }
    var result: [GuideLine] = []
    var run = [points[order[0]]]
    var state = shown(order[0])
    for i in order.dropFirst() {
      if shown(i) != state {
        // 바뀌는 점 사이 가운데에서 잘라 두 구간이 끊기지 않게 잇는다.
        let joint = (run[run.count - 1] + points[i]) / 2
        run.append(joint)
        result.append(GuideLine(points: run, closed: false, kind: kind, isBehind: !state))
        run = [joint]
        state.toggle()
      }
      run.append(points[i])
    }
    result.append(GuideLine(points: run, closed: false, kind: kind, isBehind: !state))
    return result
  }

  /// 머리카락 부피: 한 겹 큰 구의 윤곽에서 자르는 면 위쪽만. 닫힌 고리는 잘리는 자리에서 시작하게 돌려 한 줄로 잇는다.
  func hair(_ shell: HairShell) -> [GuideLine] {
    let ring = view.sphereOutline(center: shell.center, radius: shell.radius, count: 96)
    let above = ring.map { dot($0 - shell.cutPoint, shell.cutUp) > 0 }
    guard above.contains(true) else { return [] }
    if above.allSatisfy({ $0 }) {
      return [GuideLine(points: ring, closed: true, kind: .hair, isBehind: false)]
    }
    let start = above.firstIndex(of: false)!
    var out: [GuideLine] = []
    var run: [Vec3] = []
    for k in 0...ring.count {
      let i = (start + k) % ring.count
      if above[i] {
        run.append(ring[i])
      } else {
        if run.count >= 2 {
          out.append(GuideLine(points: run, closed: false, kind: .hair, isBehind: false))
        }
        run = []
      }
    }
    return out
  }

  /// 가림막 안이나 뒤로 들어간 부분을 잘라 낸다(가려진 선으로도 긋지 않는다 — 목 선이 얼굴 위로 비치지 않게).
  func cut(_ line: GuideLine, by spheres: [DetailSphere]) -> [GuideLine] {
    var out: [GuideLine] = []
    var run: [Vec3] = []
    var whole = true
    for p in line.points {
      if view.occluded(p, by: spheres) {
        whole = false
        if run.count >= 2 {
          out.append(
            GuideLine(points: run, closed: false, kind: line.kind, isBehind: line.isBehind))
        }
        run = []
      } else {
        run.append(p)
      }
    }
    if whole { return [line] }
    if run.count >= 2 {
      out.append(GuideLine(points: run, closed: false, kind: line.kind, isBehind: line.isBehind))
    }
    return out
  }
}
