import CoreGraphics
import Foundation
import Testing
import simd

@testable import FolioCore

// 세계관 스케치(명세 5단계): 걷기·고개·눈높이 범위, 충돌, 옮겨 가기, 기본 세계의 선 가이드.

private func camera(_ x: Double, _ y: Double, _ z: Double, yaw: Double = 0, pitch: Double = 0)
  -> WorldCameraState
{
  WorldCameraState(position: WorldPoint(x: x, y: y, z: z), yaw: yaw, pitch: pitch)
}

/// 조이스틱을 `seconds`초 동안 밀고 있는 것처럼 60분의 1초씩 걷는다.
private func hold(
  _ control: WorldControl, _ start: WorldCameraState, stick: CGVector, seconds: Double
) -> WorldCameraState {
  var c = start
  for _ in 0..<Int(seconds * 60) { c = control.walk(c, stick: stick, duration: 1.0 / 60) }
  return c
}

private func boxWorld(_ shapes: [WorldShape]) -> World {
  World(
    id: "test", name: "시험", shapes: shapes, shots: [], start: camera(0, 1.6, 0), ceiling: 50,
    bounds: WorldBounds(minX: -100, maxX: 100, minZ: -100, maxZ: 100), gridCell: 2,
    fadeDistance: 200)
}

@Suite struct WorldCameraTests {
  let empty = WorldControl(world: .empty)

  @Test func lookTurnsWithTheFingerAndStopsAtEightyDegrees() {
    let start = camera(0, 1.6, 0, yaw: 10)
    // 오른쪽으로 끌면 장면이 손가락을 따라가 왼쪽(yaw +)을 보게 된다.
    let turned = empty.look(start, by: CGVector(dx: 0.5, dy: 0))
    #expect(abs(turned.yaw - (10 + 0.5 * Lens.standard.verticalFieldOfView)) < 1e-9)
    #expect(empty.look(start, by: CGVector(dx: 0, dy: 10)).pitch == 80)
    #expect(empty.look(start, by: CGVector(dx: 0, dy: -10)).pitch == -80)
    // 한 바퀴를 넘어도 0 ≤ yaw < 360.
    let spun = empty.look(start, by: CGVector(dx: -20, dy: 0))
    #expect(spun.yaw >= 0 && spun.yaw < 360)
  }

  @Test func walkingFollowsTheHeadingOnFlatGround() {
    let start = camera(0, 1.6, 0, yaw: 90)  // 서쪽(−x)을 본다.
    let ahead = hold(empty, start, stick: CGVector(dx: 0, dy: 1), seconds: 1)
    #expect(abs(ahead.position.x - -WorldControl.walkSpeed) < 0.05)
    #expect(abs(ahead.position.z) < 1e-9)
    #expect(abs(ahead.position.y - 1.6) < 1e-9)
    let right = hold(empty, start, stick: CGVector(dx: 1, dy: 0), seconds: 1)
    // 서쪽을 볼 때 오른쪽은 북쪽(−z).
    #expect(abs(right.position.z - -WorldControl.walkSpeed) < 0.05)
    // 고개를 들어도 걷는 방향은 수평이다.
    var up = start
    up.pitch = 60
    #expect(abs(hold(empty, up, stick: CGVector(dx: 0, dy: 1), seconds: 1).position.y - 1.6) < 1e-9)
  }

  @Test func eyeHeightStaysBetweenTwentyCentimetresAndTheWorldHeight() {
    let start = camera(0, 1.6, 0)
    let low = empty.raise(start, by: 50)
    #expect(abs(empty.eyeHeight(low) - WorldControl.minimumEyeHeight) < 1e-9)
    let high = empty.raise(start, by: -50)
    #expect(abs(high.position.y - World.empty.ceiling) < 1e-9)
    // 위로 끌면 올라간다: 프레임 높이만큼이면 네 배.
    #expect(abs(empty.raise(start, by: -1).position.y - 6.4) < 1e-9)
  }

  @Test func wallsStopTheWalkInTheCorridor() {
    let control = WorldControl(world: .corridor)
    // 가운데에서 동쪽 벽(x 1.5)을 향해 5초 걷는다.
    let start = camera(0, 1.6, 14, yaw: -90)
    let end = hold(control, start, stick: CGVector(dx: 0, dy: 1), seconds: 5)
    #expect(end.position.x <= 1.5 - WorldControl.radius + 1e-6)
    #expect(end.position.x > 1.0)
    // 비스듬히 밀면(앞 + 오른쪽 = 남쪽) 벽을 따라 미끄러져 나아간다.
    let slid = hold(control, end, stick: CGVector(dx: 0.7, dy: 0.7), seconds: 1)
    #expect(slid.position.z > end.position.z + 1)
    #expect(slid.position.x <= 1.5 - WorldControl.radius + 1e-6)
  }

  @Test func buildingsBlockTheAlleyAndNothingIsEverEntered() {
    let world = World.alley
    let control = WorldControl(world: world)
    // z 0의 서쪽 건물 앞면은 x −2.25(골목 폭 2.1 + 물러난 0.15)다.
    let west = hold(control, camera(0, 1.6, 0, yaw: 90), stick: CGVector(dx: 0, dy: 1), seconds: 3)
    #expect(abs(west.position.x - (-2.25 + WorldControl.radius)) < 0.01)
    // 사방으로 걸어도 어느 덩어리에도 들어가지 않는다.
    var c = west
    for heading in stride(from: 0.0, to: 360, by: 30) {
      c.yaw = heading
      c = hold(control, c, stick: CGVector(dx: 0.3, dy: 1), seconds: 3)
      #expect(world.geometry.isFree(c.position.vector, radius: WorldControl.radius * 0.99))
      #expect(abs(c.position.y - 1.6) < 1e-6 || control.eyeHeight(c) > 1)
    }
  }

  @Test func stairsAreClimbedStepByStep() {
    let control = WorldControl(world: .mountainTemple)
    // 계단 아래(z 49)에서 북쪽으로 올라간다.
    let start = camera(0, 1.6, 49.5, yaw: 0)
    let end = hold(control, start, stick: CGVector(dx: 0, dy: 1), seconds: 20)
    #expect(end.position.z < 5)
    #expect(end.position.y > 15)
    #expect(abs(control.eyeHeight(end) - 1.6) < 0.2)
  }

  @Test func theCorridorCeilingStopsTheEye() {
    let control = WorldControl(world: .corridor)
    let raised = control.raise(camera(0, 1.6, 10), by: -10)
    #expect(raised.position.y < 3.2 - WorldControl.radius + 1e-6)
    #expect(raised.position.y > 2.5)
  }

  @Test func orbitTurnsAroundTheCentrePointAndKeepsItInView() {
    let world = boxWorld([
      WorldShape(.box(width: 4, depth: 4, height: 4), at: WorldPlacement(0, 0, -10))
    ])
    let control = WorldControl(world: world)
    let start = camera(0, 2, 0)
    var gesture = WorldOrbitGesture(control: control, start: start)
    // 화면 가운데에 보이는 상자 앞면이 중심이다.
    #expect(abs(gesture.pivot.z - -8) < 1e-6)
    gesture.add(orbit: CGVector(dx: 0.25, dy: 0))
    let c = gesture.camera
    // 오른쪽으로 끌면 세계가 오른쪽으로 돈다 = 카메라는 왼쪽으로 돌아가며 yaw가 준다.
    #expect(abs(normalizedDegrees(c.yaw) - 330) < 1e-6)
    let distance = length(c.position.vector - gesture.pivot.vector)
    #expect(abs(distance - 8) < 1e-6)
    let forward = c.viewpoint.basis.forward
    #expect(dot(normalize(gesture.pivot.vector - c.position.vector), forward) > 0.9999)
    // 아래로 끌면 위에서 내려다본다.
    gesture.add(orbit: CGVector(dx: 0, dy: 0.2))
    #expect(gesture.camera.pitch < 0)
    #expect(gesture.camera.position.y > 2)
    // 벌리면 가까이, 상자 안으로는 들어가지 않는다.
    gesture.add(scale: 100)
    #expect(
      world.geometry.isFree(gesture.camera.position.vector, radius: WorldControl.radius * 0.99))
  }

  @Test func rollSnapsToZeroAndStopsAtFortyFiveDegrees() {
    var gesture = WorldOrbitGesture(control: empty, start: camera(0, 1.6, 0))
    gesture.add(rotation: 1.5)
    #expect(gesture.camera.roll == 0)
    gesture.add(rotation: 100)
    #expect(gesture.camera.roll == 45)
  }

  // 명세: 10° 미만의 더치는 실수로 읽히므로 두 손가락으로 돌릴 때 ±5° 안은 0°로 붙인다 — 장면 카메라와 같다.
  @Test func rollSnapsWithinFiveDegreesLikeTheSceneCamera() {
    #expect(WorldControl.rollSnap == 5 && WorldControl.rollSnap == CameraControl.rollSnap)
    var gesture = WorldOrbitGesture(control: empty, start: camera(0, 1.6, 0))
    gesture.add(rotation: 4.9)
    #expect(gesture.camera.roll == 0)
    gesture.add(rotation: -9.8)
    #expect(gesture.camera.roll == 0)
    gesture.add(rotation: 10.4)
    #expect(abs(gesture.camera.roll - 5.5) < 1e-9)
  }

  @Test func transitionsEaseFromOneShotToTheNext() {
    let a = WorldCameraState(
      position: WorldPoint(x: 0, y: 1.6, z: 0), yaw: 350, pitch: 0, lens: .wide)
    let b = WorldCameraState(
      position: WorldPoint(x: 30, y: 1.6, z: -40), yaw: 20, pitch: 30, lens: .telephoto)
    let move = WorldCameraTransition(from: a, to: b, ceiling: 100)
    #expect(move.duration >= 0.55 && move.duration <= 2.2)
    #expect(move.viewpoint(at: 0) == a.viewpoint)
    let end = move.viewpoint(at: move.duration)
    #expect(length(end.eye.vector - b.position.vector) < 1e-9)
    #expect(abs(end.verticalFieldOfView - b.lens.verticalFieldOfView) < 1e-9)
    // 350° → 20°는 0°를 지나는 짧은 쪽으로 돈다.
    let mid = move.viewpoint(at: move.duration / 2)
    #expect(mid.yaw > 350 || mid.yaw < 20)
    // 멀리 가면 가운데에서 위로 뜬다.
    #expect(mid.eye.y > 1.6 + 1)
    var previous = a.viewpoint.verticalFieldOfView
    for k in 1...20 {
      let fov = move.viewpoint(at: move.duration * Double(k) / 20).verticalFieldOfView
      #expect(fov <= previous + 1e-9)
      previous = fov
    }
    // 천장이 낮으면 뜨지 않는다.
    let low = WorldCameraTransition(from: a, to: b, ceiling: 2)
    #expect(abs(low.viewpoint(at: low.duration / 2).eye.y - 1.6) < 1e-9)
  }

  @Test func sketchStateRoundTripsAndNamesSavedShots() throws {
    var state = WorldSketchState.new(.alley)
    #expect(state.camera == World.alley.start)
    #expect(state.saveShot().name == "구도 1")
    state.camera.yaw = 45
    #expect(state.saveShot(named: "  모퉁이  ").name == "모퉁이")
    #expect(state.saveShot().name == "구도 2")
    state.renameShot(state.savedShots[0].id, to: "첫 구도")
    state.removeShot(state.savedShots[1].id)
    let data = try JSONEncoder().encode(state)
    let back = try JSONDecoder().decode(WorldSketchState.self, from: data)
    #expect(back == state)
    #expect(back.savedShots.map(\.name) == ["첫 구도", "구도 2"])
    #expect(back.resolvedWorld.id == "alley")
    #expect(WorldSketchState(world: "없는 세계", camera: state.camera).resolvedWorld.id == "empty")
  }
}

@Suite struct WorldGuideTests {
  @Test func everyWorldHasRecommendedShotsFromAFreeSpot() {
    #expect(World.builtIn.count == 7)
    #expect(Set(World.builtIn.map(\.id)).count == 7)
    for world in World.builtIn {
      #expect((3...4).contains(world.shots.count), "\(world.name)")
      let control = WorldControl(world: world)
      for shot in world.shots + [WorldShot(name: "처음", camera: world.start)] {
        let p = shot.camera.position.vector
        #expect(
          world.geometry.isFree(p, radius: WorldControl.radius), "\(world.name) \(shot.name)")
        #expect(control.eyeHeight(shot.camera) >= WorldControl.minimumEyeHeight - 1e-9)
        #expect(p.y <= world.ceiling + 1e-9, "\(world.name) \(shot.name)")
        #expect(WorldCameraState.pitchRange.contains(shot.camera.pitch))
      }
    }
  }

  @Test func everyRecommendedShotDrawsFiniteLinesInsideTheCanvas() {
    let size = CGSize(width: 640, height: 360)
    for world in World.builtIn {
      for shot in world.shots {
        let guide = worldGuide(world, camera: shot.camera, canvasSize: size)
        let label = "\(world.name) · \(shot.name)"
        #expect(!guide.strokes.isEmpty, "\(label)")
        if !world.shapes.isEmpty {
          let structure = guide.strokes.filter {
            [.outline, .edge, .valley, .contact].contains($0.kind)
          }
          #expect(structure.count >= 10, "\(label)")
        }
        // 지평선은 프레임 안에 걸칠 때만 긋는다.
        let horizonInFrame = abs(shot.camera.pitch) < shot.camera.lens.verticalFieldOfView / 2
        #expect(guide.strokes.contains { $0.kind == .horizon } == horizonInFrame, "\(label)")
        for stroke in guide.strokes {
          #expect(stroke.points.count >= 2)
          #expect(stroke.points.count == stroke.strengths.count)
          for p in stroke.points {
            #expect(p.x.isFinite && p.y.isFinite, "\(label)")
            #expect(
              p.x >= -1e-6 && p.x <= size.width + 1e-6 && p.y >= -1e-6 && p.y <= size.height + 1e-6)
          }
          for s in stroke.strengths { #expect(s.isFinite && s >= 0 && s <= 1) }
        }
      }
    }
  }

  @Test func aBoxSeenFaceOnShowsOnlyItsFrontOutline() {
    let world = boxWorld([
      WorldShape(.box(width: 2, depth: 2, height: 2), at: WorldPlacement(0, 0, -10))
    ])
    let size = CGSize(width: 800, height: 600)
    let guide = worldGuide(world, camera: camera(0, 1, 0), canvasSize: size)
    let structure = guide.strokes.filter { $0.kind == .outline || $0.kind == .edge }
    #expect(structure.count == 4)
    #expect(structure.allSatisfy { $0.startsAtCorner && $0.endsAtCorner })
    // 앞면 사각형: 가로 x ±1, 세로 y 0~2, 깊이 9.
    let projection = WorldProjection(camera(0, 1, 0).viewpoint, size: size)
    let a = projection.image(view: projection.view(P3(-1, 2, -9)))
    let b = projection.image(view: projection.view(P3(1, 0, -9)))
    for stroke in structure {
      for p in stroke.points {
        let inside = p.x > a.x + 3 && p.x < b.x - 3 && p.y > a.y + 3 && p.y < b.y - 3
        #expect(!inside)
      }
    }
  }

  @Test func linesBehindANearerBoxAreHidden() {
    // 큰 상자 앞에 작은 상자: 큰 상자 앞면 아래 모서리가 작은 상자 뒤에서 끊긴다.
    let world = boxWorld([
      WorldShape(.box(width: 20, depth: 2, height: 6), at: WorldPlacement(0, 0, -20)),
      WorldShape(.box(width: 4, depth: 2, height: 4), at: WorldPlacement(0, 0, -8)),
    ])
    let size = CGSize(width: 1200, height: 800)
    let viewpoint = camera(0, 1.6, 0).viewpoint
    let guide = worldGuide(world, viewpoint: viewpoint, canvasSize: size)
    let projection = WorldProjection(viewpoint, size: size)
    let near = (
      projection.image(view: projection.view(P3(-2, 4, -7))),
      projection.image(view: projection.view(P3(2, 0, -7)))
    )
    var hiddenFound = false
    for stroke in guide.strokes
    where stroke.kind != .grid && stroke.kind != .perspective
      && stroke.kind != .horizon
    {
      for p in stroke.points {
        let inside =
          p.x > near.0.x + 3 && p.x < near.1.x - 3 && p.y > near.0.y + 3
          && p.y < near.1.y - 3
        if inside { hiddenFound = true }
      }
    }
    #expect(!hiddenFound)
    // 큰 상자의 바닥 모서리는 작은 상자 양옆으로 두 조각이 남는다.
    let bottomY = projection.image(view: projection.view(P3(0, 0, -19))).y
    let bottom = guide.strokes.filter { s in
      s.kind != .grid && s.points.allSatisfy { abs($0.y - bottomY) < 2 }
    }
    #expect(bottom.count >= 2)
  }

  @Test func distantLinesAreFainter() {
    let world = boxWorld([
      WorldShape(.box(width: 2, depth: 2, height: 2), at: WorldPlacement(-3, 0, -6)),
      WorldShape(.box(width: 20, depth: 20, height: 20), at: WorldPlacement(40, 0, -150)),
    ])
    let guide = worldGuide(
      world, camera: camera(0, 1.6, 0), canvasSize: CGSize(width: 1200, height: 800))
    let solid = guide.strokes.filter { $0.kind == .outline || $0.kind == .edge }
    let left = solid.filter { $0.points[0].x < 600 }.flatMap(\.strengths)
    let right = solid.filter { $0.points[0].x > 600 }.flatMap(\.strengths)
    #expect(!left.isEmpty && !right.isEmpty)
    #expect(left.max()! > right.max()! + 0.2)
  }

  @Test func theRasterIsPremultipliedPaleBlue() {
    let world = World.corridor
    let guide = worldGuide(
      world, camera: world.shots[0].camera, canvasSize: CGSize(width: 640, height: 360))
    let image = WorldGuideRaster.render(guide)
    #expect(image.width == 640 && image.height == 360)
    var painted = 0
    for i in stride(from: 0, to: image.rgba.count, by: 4) {
      let (r, g, b, a) = (image.rgba[i], image.rgba[i + 1], image.rgba[i + 2], image.rgba[i + 3])
      #expect(r <= a && g <= a && b <= a)
      if a > 0 {
        painted += 1
        #expect(b >= r)
      }
    }
    #expect(painted > 640 * 360 / 50)
  }

  @Test func theGPUMatrixLandsWhereTheGuideDoes() {
    let viewpoint = WorldViewpoint(
      eye: WorldPoint(x: 3, y: 2, z: 5), yaw: 30, pitch: 12, roll: 10, verticalFieldOfView: 35)
    let canvas = CGSize(width: 3840, height: 2160)
    let drawable = CGSize(width: 2360, height: 1640)
    let frame = CGRect(x: 100, y: 200, width: 2000, height: 1125)
    let m = viewpoint.clipMatrix(canvasSize: canvas, frame: frame, drawableSize: drawable)
    let projection = WorldProjection(viewpoint, size: canvas)
    for p in [P3(0, 0, -10), P3(5, 7, -30), P3(-12, 1, -4)] {
      let clip = m * SIMD4<Float>(Float(p.x), Float(p.y), Float(p.z), 1)
      let ndc = SIMD2<Double>(Double(clip.x / clip.w), Double(clip.y / clip.w))
      let x = (ndc.x + 1) / 2 * drawable.width
      let y = (1 - ndc.y) / 2 * drawable.height
      let expected = projection.image(view: projection.view(p))
      let k = frame.width / canvas.width
      #expect(abs(x - (frame.minX + expected.x * k)) < 0.05)
      #expect(abs(y - (frame.minY + expected.y * k)) < 0.05)
      #expect(clip.z / clip.w > 0 && clip.z / clip.w < 1)
    }
  }

  @Test func renderMeshesAreWholeTriangles() {
    for world in World.builtIn where !world.shapes.isEmpty {
      let mesh = world.renderMesh
      #expect(mesh.indices.count % 3 == 0)
      #expect(mesh.vertices.count == mesh.indices.count * WorldRenderMesh.floatsPerVertex)
      #expect(mesh.vertices.allSatisfy { $0.isFinite })
    }
  }
}
