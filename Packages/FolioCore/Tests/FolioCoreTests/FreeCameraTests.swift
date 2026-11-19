import CoreGraphics
import Foundation
import Testing
import simd

@testable import FolioCore

// 자유 카메라(명세 「구도 잡기와 그리기」)의 계산: 빠른 구도, 손동작, 옛 장면 호환, 점프 준비.

/// 카메라 값을 넣기 전(커밋 32fdd6e)의 자동 배치가 그린 가이드에서 뽑은 값. 그때는 마네킹을 방향만큼 돌리고 카메라는
/// 늘 −z를 봤다. 지금은 마네킹을 두고 카메라를 돌리므로, 같은 값이 나오면 빠른 구도가 이전 자동 배치와 같은 구도다.
/// 열린 선을 닫힌 선으로 자르던 잘못(잘린 행동선에 끝→처음 조각이 붙음)은 그 커밋에도 같이 고쳐 놓고 뽑았다 — 배치만 견주려고.
/// 가이드를 작화 밑그림으로 바꾸며 머리 원(두개골)이 작아져(반지름 0.46 → 0.40) 머리 끝을 맞추는 크기가 달라졌으므로,
/// 같은 배치 규칙으로 다시 뽑았다. 머리 상자에는 이제 턱선(얼굴 쐐기 윤곽)도 든다.
/// action = 행동선 점 다섯 개(처음·¼·½·¾·끝), head = 머리 윤곽의 경계 상자, horizon = 지평선 두 끝.
private struct Golden {
  let aspect: FrameAspect
  let motion: Motion
  let shot: ShotSize
  let angle: CameraAngle
  let roll: Double
  let direction: Double
  let heads: Double
  let actionCount: Int
  let action: [(Double, Double)]
  let head: [Double]
  let horizon: [(Double, Double)]

  var settings: SceneSettings {
    SceneSettings(
      aspect: aspect, motion: motion, shot: shot, angle: angle, direction: direction, roll: roll)
  }
}

private let goldens: [Golden] = [
  Golden(
    aspect: .wide, motion: .stand, shot: .full, angle: .eye, roll: 0.0, direction: 30.0, heads: 7.0,
    actionCount: 49,
    action: [
      (1920.0428965634699, 271.1950036137489), (1921.6715881487537, 492.22238735062473),
      (1921.6715881487537, 723.1114506048642), (1921.6715881487537, 991.3357666406401),
      (1921.6715881487537, 1823.3971295911824),
    ],
    head: [1821.6707415485143, 172.7999999999999, 2018.415122339476, 421.9620416651041],
    horizon: [(0.0, 295.7779159895588), (3840.0000000000146, 295.7779159895588)]),
  Golden(
    aspect: .wide, motion: .walk, shot: .knee, angle: .low, roll: -12.0, direction: 135.0,
    heads: 7.0,
    actionCount: 47,
    action: [
      (2385.766614241225, 335.3416909464875), (2454.1347132210108, 595.8064495152641),
      (2537.8717894861616, 913.7182630003526), (2639.3213997460166, 1310.5714248611525),
      (2557.808855190688, 2544.0),
    ],
    head: [2243.925499138193, 192.86364886734316, 2527.406812124532, 571.9698676940146],
    horizon: [(988.3311747983244, 2160.0), (3840.0, 1553.8590794935408)]),
  Golden(
    aspect: .tall, motion: .run, shot: .waist, angle: .high, roll: 20.0, direction: 250.0,
    heads: 5.0,
    actionCount: 40,
    action: [
      (1316.7508048778523, 1196.0990275733614), (875.0529760599974, 2009.9965356185573),
      (428.5595904543431, 2605.401677450981), (83.73428879352969, 3173.627418846681),
      (-384.0, 3732.3754794395663),
    ],
    head: [611.9350204577954, 472.1565669816275, 2037.018760901878, 2064.5067104467444],
    horizon: []),
  Golden(
    aspect: .cinema, motion: .sit, shot: .bust, angle: .eye, roll: 7.0, direction: 90.0, heads: 9.0,
    actionCount: 28,
    action: [
      (2582.313142257308, 383.7861324941692), (2574.101846138761, 723.6594212272898),
      (2555.48900337015, 1105.636384858773), (2515.895324275385, 1582.5628364600884),
      (2479.6906199393993, 1992.0),
    ],
    head: [2322.1530198151595, 128.35415611075155, 2836.7782847835774, 753.086566903271],
    horizon: [(0.0, 130.58985973871677), (3840.0, 602.0825736058687)]),
  Golden(
    aspect: .square, motion: .point, shot: .face, angle: .low, roll: -20.0, direction: 0.0,
    heads: 3.0,
    actionCount: 20,
    action: [
      (1836.2611260598267, 1690.340747524563), (2112.2761327079074, 2457.989189128331),
      (2409.988489293694, 3285.2395763424875), (2636.999490367564, 3912.69823907754),
      (2750.2152587033015, 4224.0),
    ],
    head: [453.0601762317877, 320.93582686491345, 3345.182924370965, 3273.201876046529],
    horizon: [(487.9802035639441, 3840.0), (3839.9999999999854, 2619.9645694262217)]),
  Golden(
    aspect: .standard, motion: .swing, shot: .full, angle: .high, roll: 0.0, direction: 180.0,
    heads: 6.0,
    actionCount: 49,
    action: [
      (1873.3505724119032, 435.0584166211348), (1930.2634237317034, 808.8786809119457),
      (1976.0541969321102, 1138.876827339611), (1988.788575494169, 1507.84418330689),
      (1716.0571983073355, 2253.657868187985),
    ],
    head: [1679.1011276876313, 230.4000000000002, 2067.455641158038, 676.4802237090138],
    horizon: []),
  Golden(
    aspect: .wide, motion: .lookBack, shot: .full, angle: .low, roll: 15.0, direction: 315.0,
    heads: 7.0,
    actionCount: 49,
    action: [
      (1490.5284762355245, 294.7448564754148), (1443.5544882145705, 487.46998335130655),
      (1387.0955250195937, 698.5899798956264), (1318.144654852917, 956.4216269459866),
      (1050.2594320910844, 1838.902365496143),
    ],
    head: [1396.5220662505526, 200.54080218339283, 1584.5897019531599, 417.39296051979267],
    horizon: [(0.0, 1331.1975967019243), (3093.132678543596, 2159.9999999999964)]),
  Golden(
    aspect: .wide, motion: .jump, shot: .full, angle: .eye, roll: 0.0, direction: 60.0, heads: 7.0,
    actionCount: 49,
    action: [
      (2599.4528362101664, 275.62564268046526), (2540.8275536860815, 497.3936663009016),
      (2496.4462764299738, 739.1776968153679), (2482.8562553820225, 1025.4228686741849),
      (2475.637985714492, 1796.8805808266907),
    ],
    head: [2472.5588261741864, 172.8, 2702.294814944121, 392.6988765932335],
    horizon: [(0.0, 301.313981878123), (3839.9999999999854, 301.313981878123)]),
  Golden(
    aspect: .tall, motion: .stand, shot: .full, angle: .eye, roll: 0.0, direction: 30.0, heads: 5.5,
    actionCount: 49,
    action: [
      (1080.0971521215347, 544.7645559064126), (1084.0394223790315, 999.308752124957),
      (1084.0394223790315, 1420.4377379737527), (1084.0394223790315, 1909.1642520231705),
      (1084.0394223790315, 3255.6943455764144),
    ],
    head: [842.6006165959643, 307.20000000000005, 1317.5939832029344, 873.7916536993705],
    horizon: [(0.0, 585.8251421049074), (2159.9999999999854, 585.8251421049074)]),
]

private func actionPoints(_ guide: SceneGuide) -> [CGPoint] {
  guide.strokes.filter { $0.kind == .actionLine }.flatMap(\.points)
}

private func headBox(_ guide: SceneGuide) -> [Double] {
  let head = guide.strokes.filter { $0.kind == .head }.flatMap(\.points)
  let xs = head.map { Double($0.x) }
  let ys = head.map { Double($0.y) }
  return [xs.min()!, ys.min()!, xs.max()!, ys.max()!]
}

private func mannequin(_ guide: SceneGuide) -> [GuideStroke] {
  guide.strokes.filter { ![.composition, .horizon, .floor].contains($0.kind) }
}

private func close(_ a: [GuideStroke], _ b: [GuideStroke], tolerance: Double) -> Bool {
  guard a.count == b.count else { return false }
  for (s, t) in zip(a, b) {
    guard s.kind == t.kind, s.isBehind == t.isBehind, s.points.count == t.points.count else {
      return false
    }
    for (p, q) in zip(s.points, t.points) where hypot(p.x - q.x, p.y - q.y) > tolerance {
      return false
    }
  }
  return true
}

private func allFinite(_ guide: SceneGuide) -> Bool {
  guide.strokes.allSatisfy { s in
    s.points.count >= 2 && s.points.allSatisfy { $0.x.isFinite && $0.y.isFinite }
  }
}

@Suite("빠른 구도 — 이전 자동 배치와 같다")
struct QuickFramingTests {
  @Test func 이전_자동_배치가_그린_마네킹과_지평선이_그대로다() {
    for g in goldens {
      let guide = sceneGuide(g.settings, proportions: .defaults(heads: g.heads))
      let points = actionPoints(guide)
      #expect(points.count == g.actionCount, "\(g.motion) \(g.shot)")
      let n = points.count
      for (i, expected) in zip([0, n / 4, n / 2, 3 * n / 4, n - 1], g.action) {
        let p = points[i]
        #expect(hypot(p.x - expected.0, p.y - expected.1) < 1e-6, "\(g.motion) 행동선 \(i)")
      }
      for (a, b) in zip(headBox(guide), g.head) { #expect(abs(a - b) < 1e-6, "\(g.motion) 머리") }
      let horizon = guide.strokes.filter { $0.kind == .horizon }.flatMap(\.points)
      #expect(horizon.count == g.horizon.count)
      for (p, expected) in zip(horizon, g.horizon) {
        #expect(hypot(p.x - expected.0, p.y - expected.1) < 1e-6, "\(g.motion) 지평선")
      }
    }
  }

  // 장면을 열 때 빠른 구도를 카메라 값으로 바꿔 넣는다. 그 값으로 그려도 같은 그림이어야 손동작이 그 구도에서 시작한다.
  @Test func 빠른_구도를_카메라_값으로_넣어도_같은_그림이다() {
    for g in goldens {
      let proportions = ProportionSet.defaults(heads: g.heads)
      var settings = g.settings
      let before = sceneGuide(settings, proportions: proportions)
      settings.camera = settings.quickCamera(lens: .standard, proportions: proportions)
      let after = sceneGuide(settings, proportions: proportions)
      #expect(close(before.strokes, after.strokes, tolerance: 1e-6), "\(g.motion)")
    }
  }

  @Test func 빠른_구도의_카메라_값() {
    let proportions = ProportionSet.defaults(heads: 7)
    let settings = SceneSettings(motion: .stand, shot: .full, angle: .low, direction: 390)
    let c = settings.quickCamera(lens: .wide, proportions: proportions)
    #expect(c.direction == 30)
    #expect(c.pitch == 20)
    #expect(c.roll == 0)
    #expect(c.lens == .wide)
    // 바라보는 점은 머리 끝과 골반의 가운데(샷 범위의 가운데).
    let body = Skeleton(proportions: proportions).pose(.stand)
    let pelvis = (body.joint(.leftUpperLeg) + body.joint(.rightUpperLeg)) / 2
    let center = (body.headTop + pelvis) / 2
    #expect(abs(c.target.y - center.y) < 1e-12 && abs(c.target.z - center.z) < 1e-12)
    // 30°는 정면에서 30° 안이라 몸이 가운데에 온다.
    #expect(abs(c.frame.x - 0.5) < 1e-9)
    // 광각으로 맞추면 표준보다 가까이 간다.
    let standard = settings.quickCamera(lens: .standard, proportions: proportions)
    #expect(c.distance < standard.distance * 0.7)
  }

  @Test func 메뉴로_고른_빠른_구도는_기울기를_0으로_하고_렌즈는_그대로다() {
    let proportions = ProportionSet.defaults(heads: 7)
    var settings = SceneSettings(roll: 12)
    settings.camera = settings.quickCamera(lens: .telephoto, proportions: proportions)
    #expect(settings.camera?.roll == 12)
    settings.applyQuick(shot: .bust, angle: .high, direction: -90, proportions: proportions)
    #expect(settings.shot == .bust && settings.angle == .high && settings.direction == 270)
    #expect(settings.camera?.roll == 0)
    #expect(settings.camera?.lens == .telephoto)
    #expect(settings.camera?.pitch == -30)
  }
}

@Suite("손동작 (명세 「구도 잡기와 그리기」 조작 표)")
struct CameraGestureTests {
  private let proportions = ProportionSet.defaults(heads: 7)

  private func start(_ settings: SceneSettings = SceneSettings()) -> (
    CameraControl, SceneCameraState
  ) {
    (
      CameraControl(settings: settings, proportions: proportions),
      settings.quickCamera(lens: .standard, proportions: proportions)
    )
  }

  private func targetImage(_ c: SceneCameraState, _ aspect: FrameAspect = .wide) -> CGPoint {
    SceneCamera(c, size: canvas(aspect)).project(Vec3(c.target.x, c.target.y, c.target.z))!
  }

  @Test func 높이각은_위아래_60도에서_멈춘다() {
    let (control, c) = start()
    #expect(control.orbit(c, by: CGVector(dx: 0, dy: -5)).pitch == 60)
    #expect(control.orbit(c, by: CGVector(dx: 0, dy: 5)).pitch == -60)
    // 위로 끌면 올려다보고(+), 아래로 끌면 내려다본다(−). 프레임 짧은 변만큼 = 120°.
    #expect(abs(control.orbit(c, by: CGVector(dx: 0, dy: -0.25)).pitch - 30) < 1e-9)
    #expect(abs(control.orbit(c, by: CGVector(dx: 0, dy: 0.25)).pitch + 30) < 1e-9)
  }

  @Test func 올려다보면_카메라가_바라보는_점보다_낮고_지평선이_내려간다() {
    let (control, c) = start()
    let up = control.orbit(c, by: CGVector(dx: 0, dy: -0.3))
    let down = control.orbit(c, by: CGVector(dx: 0, dy: 0.3))
    let size = canvas(.wide)
    #expect(SceneCamera(up, size: size).eye.y < up.target.y)
    #expect(SceneCamera(down, size: size).eye.y > down.target.y)
    func horizonY(_ s: SceneCameraState) -> Double {
      let (a, b) = SceneCamera(s, size: size).horizon
      return (a.y + b.y) / 2
    }
    #expect(horizonY(up) > horizonY(c))
    #expect(horizonY(down) < horizonY(c))
  }

  @Test func 가로로_끌면_마네킹_둘레를_돌고_90도는_화면_왼쪽을_본다() {
    let (control, c) = start()
    // 오른쪽으로 끌면 마네킹 앞면이 오른쪽으로 돈다(방향이 준다). 왼쪽으로 ½ = 60°.
    #expect(abs(control.orbit(c, by: CGVector(dx: 0.25, dy: 0)).direction - 0) < 1e-9)
    let side = control.orbit(c, by: CGVector(dx: -0.5, dy: 0))
    #expect(abs(side.direction - 90) < 1e-9)
    #expect(abs(control.orbit(c, by: CGVector(dx: 1, dy: 0)).direction - 270) < 1e-9)
    // 방향 90°에서 얼굴 앞쪽 점이 머리 중심보다 화면 왼쪽에 맺힌다.
    let body = Skeleton(proportions: proportions).pose(.stand)
    let camera = SceneCamera(side, size: canvas(.wide))
    let nose = body.headCenter + body.rotation[.head] * Vec3(0, 0, 0.5)
    #expect(camera.project(nose)!.x < camera.project(body.headCenter)!.x - 50)
    // 방향 0°이면 마네킹이 카메라를 본다.
    let front = SceneCamera(control.orbit(c, by: CGVector(dx: 0.25, dy: 0)), size: canvas(.wide))
    #expect(front.depth(nose) < front.depth(body.headCenter))
  }

  @Test func 돌거나_가까이_가도_바라보는_점은_프레임_위치에_머문다() {
    let (control, c) = start(SceneSettings(direction: 100))
    let expected = CGPoint(x: c.frame.x * 3840, y: c.frame.y * 2160)
    for moved in [
      control.orbit(c, by: CGVector(dx: 0.7, dy: -0.2)),
      control.zoom(c, by: 2.5),
      control.roll(c, by: 33),
      control.orbit(control.zoom(c, by: 0.5), by: CGVector(dx: -0.4, dy: 0.45)),
    ] {
      let p = targetImage(moved)
      #expect(hypot(p.x - expected.x, p.y - expected.y) < 1e-6)
    }
  }

  @Test func 두_손가락_끌기는_바라보는_점을_손가락만큼_옮기고_프레임_밖으로는_나가지_않는다() {
    for aspect in FrameAspect.allCases {
      let settings = SceneSettings(aspect: aspect)
      let (control, c) = start(settings)
      let size = canvas(aspect)
      let short = min(size.width, size.height)
      let moved = control.pan(c, by: CGVector(dx: -0.1, dy: 0.15))
      let (a, b) = (targetImage(c, aspect), targetImage(moved, aspect))
      #expect(abs(b.x - a.x + 0.1 * short) < 1e-6 && abs(b.y - a.y - 0.15 * short) < 1e-6)
      let far = control.pan(c, by: CGVector(dx: 10, dy: -10))
      #expect(far.frame.x == 1 && far.frame.y == 0)
    }
  }

  @Test func 기울기는_45도에서_멈추고_0_가까이에서는_0에_붙는다() {
    let (control, c) = start()
    #expect(control.roll(c, by: 80).roll == 45)
    #expect(control.roll(c, by: -80).roll == -45)
    #expect(control.roll(c, by: 1.5).roll == 0)
    #expect(control.roll(c, by: 12).roll == 12)
  }

  @Test func 가까이_가도_카메라가_몸_안으로_들어가지_않는다() {
    for motion in Motion.allCases {
      for heads in [3.0, 7, 9] {
        let p = ProportionSet.defaults(heads: heads)
        for shot in [ShotSize.full, .face] {
          let settings = SceneSettings(motion: motion, shot: shot)
          let control = CameraControl(settings: settings, proportions: p)
          let body = Skeleton(proportions: p).pose(motion)
          let volumes = BodyVolumes(body)
          for direction in stride(from: 0.0, to: 360, by: 45) {
            for pitch in [-60.0, -20, 0, 35, 60] {
              var c = settings.quickCamera(lens: .wide, proportions: p)
              c.direction = direction
              c.pitch = pitch
              let near = control.zoom(c, by: 1e6)
              #expect(near.distance >= control.minimumDistance(near) - 1e-9)
              #expect(near.distance >= CameraControl.clearance)
              // 프레임 짧은 변(16:9라 세로)에 머리 하나는 담긴다.
              #expect(2 * near.distance * tan(60.0 * .pi / 360) >= 1 - 1e-9)
              // 눈은 모든 몸 부피 밖(틈 포함)에 있다.
              let eye = SceneCamera(near, size: canvas(.wide)).eye
              for (center, radius) in volumes.spheres {
                #expect(length(eye - center) >= radius + CameraControl.clearance - 1e-6)
              }
              var s = settings
              s.camera = near
              #expect(allFinite(sceneGuide(s, proportions: p)))
            }
          }
        }
      }
    }
  }

  @Test func 몸을_지나는_자리로_돌면_거리를_밀어내고_지나면_돌아온다() {
    // 광각으로 가슴 앞에 바짝 다가간 뒤 한 바퀴 돈다. 옆으로 돌면 옆에 내린 팔이 카메라 앞을 막는다.
    let settings = SceneSettings(direction: 0)
    let control = CameraControl(settings: settings, proportions: proportions)
    let c = control.zoom(settings.quickCamera(lens: .wide, proportions: proportions), by: 1e6)
    let swept = stride(from: 0.0, through: 3, by: 1.0 / 120).map {
      control.orbit(c, by: CGVector(dx: $0, dy: 0))
    }
    #expect(swept.allSatisfy { $0.distance >= c.distance })
    #expect(swept.map(\.distance).max()! > c.distance + 0.1)
    // 한 바퀴(프레임 짧은 변의 세 배 = 360°) 돌아오면 처음 거리다.
    #expect(abs(swept.last!.distance - c.distance) < 1e-9)
  }

  @Test func 멀리_가는_것은_최대_거리에서_멈춘다() {
    let (control, c) = start()
    #expect(control.zoom(c, by: 1e-6).distance == control.maximumDistance)
    #expect(control.maximumDistance == 7 * 40)
    #expect(control.zoom(c, by: 0).distance == c.distance)
    #expect(control.zoom(c, by: .nan).distance == c.distance)
  }

  @Test func 렌즈를_바꾸면_바라보는_점_둘레가_같은_크기로_보이게_거리를_옮긴다() {
    var settings = SceneSettings()
    let (control, quick) = start(settings)
    let c = control.zoom(quick, by: 1.2)
    let wide = control.changeLens(c, to: .wide)
    let ratio = tan(35.0 * .pi / 360) / tan(60.0 * .pi / 360)
    #expect(abs(wide.distance - c.distance * ratio) < 1e-9)
    // 손댄 카메라는 setLens도 같은 길을 간다.
    settings.camera = c
    settings.setLens(.wide, proportions: proportions)
    #expect(settings.camera == wide)
    // 손대지 않은 빠른 구도는 새 렌즈로 다시 맞춘다.
    var untouched = SceneSettings()
    untouched.camera = quick
    untouched.setLens(.telephoto, proportions: proportions)
    #expect(untouched.camera == untouched.quickCamera(lens: .telephoto, proportions: proportions))
  }

  @Test func 모션을_바꾸면_손대지_않은_빠른_구도만_다시_맞춘다() {
    let (control, quick) = start()
    var untouched = SceneSettings()
    untouched.camera = quick
    untouched.setMotion(.jumpReady, proportions: proportions)
    #expect(untouched.motion == .jumpReady)
    #expect(untouched.camera == untouched.quickCamera(lens: .standard, proportions: proportions))
    #expect(untouched.camera != quick)

    var moved = SceneSettings()
    moved.camera = control.orbit(quick, by: CGVector(dx: 0.1, dy: 0.05))
    let kept = moved.camera
    moved.setMotion(.sit, proportions: proportions)
    #expect(moved.motion == .sit && moved.camera == kept)
  }

  @Test func 손동작으로_돈_바닥_격자는_두_소실점으로_모인다() {
    let (control, c) = start()
    var settings = SceneSettings()
    settings.camera = control.orbit(c, by: CGVector(dx: -0.25, dy: 0.1))
    let camera = SceneCamera(settings.camera!, size: canvas(.wide))
    // 격자는 마지막 빠른 구도의 방향(30°)에 맞춰 깔려 있다.
    let turn = rotationY(30 * .pi / 180)
    let vanishing = [turn * Vec3(1, 0, 0), turn * Vec3(0, 0, 1)].map { d -> CGPoint in
      let v = camera.view(camera.eye + d)
      return camera.image(view: v.z > 0 ? v : -v)
    }
    let floor = sceneGuide(settings, proportions: proportions).strokes.filter {
      $0.kind == .floor
    }
    #expect(floor.count > 20)
    for line in floor {
      let (a, b) = (line.points[0], line.points[line.points.count - 1])
      let sines = vanishing.map { vp -> Double in
        let along = CGVector(dx: b.x - a.x, dy: b.y - a.y)
        let toward = CGVector(dx: vp.x - a.x, dy: vp.y - a.y)
        let cross = along.dx * toward.dy - along.dy * toward.dx
        return abs(cross) / (hypot(along.dx, along.dy) * hypot(toward.dx, toward.dy))
      }
      #expect(sines.min()! < 1e-6)
    }
  }
}

@Suite("옛 장면 호환")
struct LegacySceneTests {
  /// 카메라 값과 상태가 들어오기 전에 저장된 장면(golden 두 번째와 같은 설정).
  private let json = """
    {"id":"old-scene","name":"옛 장면","characterID":"leader",
     "settings":{"aspect":"wide","motion":"walk","shot":"knee","angle":"low","dutch":-12,"yaw":135,
                 "composition":"golden","showsFloor":true},
     "layers":[{"id":"8C1D4C3E-2B7A-4E55-9F0B-3C2E1A0D9B11","name":"레이어 1",
                "isVisible":true,"opacity":1}],
     "activeLayerID":"8C1D4C3E-2B7A-4E55-9F0B-3C2E1A0D9B11","guideVisible":true,"guideOpacity":0.6}
    """

  @Test func 카메라_값이_없는_옛_장면은_저장된_구도로_그리기_상태로_열린다() throws {
    var scene = try JSONDecoder().decode(SceneDocument.self, from: Data(json.utf8))
    #expect(scene.mode == .drawing)
    #expect(scene.settings.camera == nil)
    #expect(scene.settings.direction == 135 && scene.settings.roll == -12)
    #expect(scene.settings.composition == .golden && scene.guideOpacity == 0.6)

    let proportions = ProportionSet.defaults(heads: 7)
    let before = sceneGuide(scene.settings, proportions: proportions)
    let filled = scene.fillCamera(proportions: proportions)
    #expect(filled)
    let camera = try #require(scene.settings.camera)
    #expect(
      camera
        == SceneCameraState.quick(
          shot: .knee, angle: .low, direction: 135, lens: .standard, roll: -12, motion: .walk,
          aspect: .wide, proportions: proportions))
    #expect(camera.roll == -12 && camera.lens == .standard && camera.pitch == 20)
    // 옛 앱이 그리던 그림(golden)과 같다.
    let after = sceneGuide(scene.settings, proportions: proportions)
    #expect(close(mannequin(before), mannequin(after), tolerance: 1e-6))
    let golden = goldens[1]
    #expect(golden.motion == .walk && golden.direction == 135)
    let points = actionPoints(after)
    let n = points.count
    for (i, expected) in zip([0, n / 4, n / 2, 3 * n / 4, n - 1], golden.action) {
      #expect(hypot(points[i].x - expected.0, points[i].y - expected.1) < 1e-6)
    }

    // 다시 저장하면 카메라 값과 상태가 들어가고, 다시 읽어도 같다.
    let data = try JSONEncoder().encode(scene)
    #expect(try JSONDecoder().decode(SceneDocument.self, from: data) == scene)
    let keys = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    #expect(keys?["mode"] as? String == "drawing")
    let settings = keys?["settings"] as? [String: Any]
    #expect(settings?["camera"] != nil && settings?["yaw"] as? Double == 135)
  }
}

@Suite("점프 준비")
struct JumpReadyTests {
  @Test func 모션_목록에서_점프_앞에_있다() {
    let all = Motion.allCases
    #expect(all.firstIndex(of: .jumpReady)! + 1 == all.firstIndex(of: .jump)!)
    #expect(Motion.jumpReady.label == "점프 준비")
  }

  @Test(arguments: [3.0, 5, 7, 9])
  func 두_발이_바닥에_평평하게_닿는다(heads: Double) {
    let body = Skeleton(proportions: .defaults(heads: heads)).pose(.jumpReady)
    for side in Side.allCases {
      // 뒤꿈치와 발끝 아래가 모두 바닥에 닿는다(발이 평평하다).
      for sole in body.soles(side) { #expect(abs(sole.y) < 0.02 * heads / 7) }
      #expect(abs(body.lowestSole(side)) < 1e-9)
    }
    for bone in Bone.allCases { #expect(body.joint(bone).y > 0) }
  }

  @Test(arguments: [3.0, 7, 9])
  func 웅크리고_팔을_뒤로_젖힌다(heads: Double) {
    let skeleton = Skeleton(proportions: .defaults(heads: heads))
    let ready = skeleton.pose(.jumpReady)
    let stand = skeleton.pose(.stand)
    // 엉덩이가 서 있을 때보다 확실히 낮고, 무릎이 발목보다 앞에 나온다.
    #expect(ready.joint(.hips).y < stand.joint(.hips).y * 0.8)
    #expect(ready.joint(.leftLowerLeg).z > ready.joint(.leftFoot).z)
    // 상체는 앞으로 숙이고, 두 손은 어깨보다 뒤에 있다.
    #expect(ready.joint(.neck).z > ready.joint(.hips).z)
    for side in Side.allCases {
      let shoulder = ready.joint(LimbChain(kind: .arm, side: side).bones[0])
      #expect(ready.handTip(side).z < shoulder.z - 0.3 * heads / 7)
    }
    // 얼굴은 앞(뛸 쪽)을 본다 — 바닥을 내려다보지 않는다.
    let face = ready.rotation[.head] * Vec3(0, 0, 1)
    #expect(face.z > 0.9)
  }
}

@Suite("모든 모션 × 렌즈 × 높이각 끝값")
struct FreeCameraExtremesTests {
  @Test(arguments: Motion.allCases)
  func 점이_유한하고_머리가_그려진다(motion: Motion) {
    for heads in [3.0, 7, 9] {
      let p = ProportionSet.defaults(heads: heads)
      for lens in Lens.allCases {
        for aspect in [FrameAspect.wide, .tall, .cinema] {
          var settings = SceneSettings(aspect: aspect, motion: motion)
          settings.camera = settings.quickCamera(lens: lens, proportions: p)
          let control = CameraControl(settings: settings, proportions: p)
          for pitch in [-60.0, 60] {
            for (dx, scale, roll) in [(0.0, 1.0, 0.0), (0.4, 1e6, 45), (-0.9, 1e-6, -45)] {
              var c = control.orbit(settings.camera!, by: CGVector(dx: dx, dy: 0))
              c.pitch = pitch
              c = control.roll(control.zoom(c, by: scale), by: roll)
              var s = settings
              s.camera = c
              let guide = sceneGuide(s, proportions: p)
              #expect(allFinite(guide), "\(motion) \(lens) \(pitch)")
              // 끝값에서도 마네킹이 그려진다(바짝 다가가면 머리는 프레임 밖일 수 있다).
              #expect(
                guide.strokes.contains { [.limb, .torso, .head].contains($0.kind) },
                "\(heads) \(lens) \(aspect) \(pitch) \(dx) \(scale) \(c.distance) \(c.target)")
            }
          }
        }
      }
    }
  }
}
