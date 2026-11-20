import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

@Suite("캐릭터 그림 읽기")
struct FigureReadingTests {
  let aspect = 1.5

  /// 몸 축(세로)에 머리 단위로 표시 점을 놓는다. `unit`은 그림 높이에 대한 머리 하나의 길이.
  func marks(
    heads: Double, shoulder: Double, crotch: Double, knee: Double, unit: Double = 0.1,
    soleY: Double = 0.9, x: Double = 0.3, lean: Double = 0
  ) -> [HeightMark: CGPoint] {
    // `lean`은 몸 축이 수직에서 기운 각(도) — 그림 좌표에서 기울여 놓는다.
    let r = lean * .pi / 180
    func at(_ h: Double) -> CGPoint {
      let d = h * unit
      return CGPoint(x: x + d * sin(r) / aspect, y: soleY - d * cos(r))
    }
    return [
      .headTop: at(heads), .chin: at(heads - 1), .shoulder: at(shoulder), .crotch: at(crotch),
      .knee: at(knee), .sole: at(0),
    ]
  }

  // MARK: 등신 재기

  @Test func 찍은_점으로_등신과_선_높이를_잰다() throws {
    for lean in [0.0, 12] {
      let m = try #require(
        measureHeights(
          marks(heads: 6.5, shoulder: 5.1, crotch: 3.2, knee: 1.6, lean: lean), aspect: aspect))
      #expect(abs(m.heads - 6.5) < 1e-9)
      #expect(abs(m.chin - 5.5) < 1e-9)
      #expect(abs(m.shoulder - 5.1) < 1e-9)
      #expect(abs(m.crotch - 3.2) < 1e-9)
      #expect(abs(m.knee - 1.6) < 1e-9)
    }
  }

  @Test func 머리_끝_턱_발바닥이_없거나_뒤집히면_재지_않는다() {
    var m = marks(heads: 7, shoulder: 5.6, crotch: 3.5, knee: 1.75)
    m[.chin] = nil
    #expect(measureHeights(m, aspect: aspect) == nil)
    var flipped = marks(heads: 7, shoulder: 5.6, crotch: 3.5, knee: 1.75)
    // 턱이 머리 끝보다 위에 있으면 머리 하나의 길이가 0보다 작다.
    flipped[.chin] = CGPoint(x: 0.3, y: 0.1)
    #expect(measureHeights(flipped, aspect: aspect) == nil)
  }

  @Test func 찍지_않은_선은_그_등신의_기본값이다() throws {
    var m = marks(heads: 5, shoulder: 3.7, crotch: 2.15, knee: 1.075)
    m[.knee] = nil
    let measured = try #require(measureHeights(m, aspect: aspect))
    #expect(abs(measured.knee - HeightLines.defaults(heads: 5).knee) < 1e-9)
  }

  // MARK: 이 비율로 캐릭터 만들기

  @Test func 잰_비율로_캐릭터_비율을_만든다() {
    let (p, pulled) = ProportionSet.measured(
      HeightMeasurement(heads: 6, shoulder: 4.8, crotch: 2.9, knee: 1.4))
    #expect(p.heads == 6)
    #expect(abs(p.shoulder - 4.8) < 1e-9 && abs(p.crotch - 2.9) < 1e-9 && abs(p.knee - 1.4) < 1e-9)
    #expect(pulled.isEmpty)
    #expect(p.violations.isEmpty)
  }

  @Test func 등신은_메뉴_값으로_맞추고_선은_키에_견준_자리를_지킨다() {
    let (p, pulled) = ProportionSet.measured(
      HeightMeasurement(heads: 6.3, shoulder: 5.04, crotch: 3.15, knee: 1.26))
    #expect(p.heads == 6.5)
    let scale = 6.5 / 6.3
    #expect(abs(p.shoulder - 5.04 * scale) < 1e-9)
    #expect(abs(p.crotch / p.heads - 3.15 / 6.3) < 1e-9)
    #expect(pulled == ["등신 6.3 → 6.5"])
    #expect(p.violations.isEmpty)
  }

  @Test func 고른_체형의_폭을_쓰고_선은_잰_값_그대로다() {
    let m = HeightMeasurement(heads: 6.5, shoulder: 5.2, crotch: 3.2, knee: 1.6)
    for build in ProportionSet.Build.allCases {
      let (p, _) = ProportionSet.measured(m, build: build)
      let base = ProportionSet.defaults(heads: 6.5, build: build)
      #expect(p.build == build)
      #expect(
        abs(p.shoulder - 5.2) < 1e-9 && abs(p.crotch - 3.2) < 1e-9 && abs(p.knee - 1.6) < 1e-9)
      #expect(p.shoulderWidth == base.shoulderWidth && p.hipWidth == base.hipWidth)
      #expect(p.armReach == base.armReach && p.hand == base.hand && p.foot == base.foot)
      #expect(p.violations.isEmpty)
    }
    #expect(
      ProportionSet.measured(m, build: .slim).proportions.shoulderWidth
        < ProportionSet.measured(m).proportions.shoulderWidth)
  }

  @Test func 범위를_넘는_값은_끝으로_끌어당긴다() {
    // 2등신(아래 끝 3), 어깨가 턱 위, 무릎이 발바닥 아래.
    let (p, pulled) = ProportionSet.measured(
      HeightMeasurement(heads: 2, shoulder: 1.9, crotch: 0.8, knee: -0.2))
    #expect(p.heads == 3)
    #expect(p.violations.isEmpty)
    #expect(abs(p.shoulder - (p.chin - ProportionSet.minimumGap)) < 1e-9)
    #expect(abs(p.knee - ProportionSet.minimumGap) < 1e-9)
    #expect(pulled.first == "등신 2 → 3")
    #expect(pulled.contains { $0.hasPrefix("어깨") } && pulled.contains { $0.hasPrefix("무릎") })
    // 10등신은 위 끝 9로.
    #expect(
      ProportionSet.measured(HeightMeasurement(heads: 10, shoulder: 8, crotch: 5, knee: 2.5))
        .proportions.heads == 9)
  }

  // MARK: 행동선

  @Test func 행동선은_머리에서_척추를_지나_디딤발로_간다() throws {
    var joints = figureJoints(.stand, direction: 0, aspect: aspect)
    // 오른발을 들어 올리면 왼발이 디딤발이다.
    joints[.rightAnkle] = CGPoint(
      x: joints[.rightAnkle]!.x + 0.05, y: joints[.rightAnkle]!.y - 0.15)
    let line = actionLine(joints, aspect: aspect)
    #expect(line.count > 10)
    let first = try #require(line.first)
    let last = try #require(line.last)
    #expect(abs(first.x - joints[.nose]!.x) < 1e-9 && abs(first.y - joints[.nose]!.y) < 1e-9)
    #expect(
      abs(last.x - joints[.leftAnkle]!.x) < 1e-9 && abs(last.y - joints[.leftAnkle]!.y) < 1e-9)
    // 목·골반 가운데를 지난다.
    for j in [PoseJoint.neck, .root] {
      let p = joints[j]!
      #expect(line.contains { abs($0.x - p.x) < 1e-9 && abs($0.y - p.y) < 1e-9 })
    }
  }

  @Test func 두_발이_같은_높이면_골반_아래_발이_디딤발이다() throws {
    var joints = figureJoints(.stand, direction: 0, aspect: aspect)
    let rootX = joints[.root]!.x
    joints[.leftAnkle] = CGPoint(x: rootX + 0.2, y: joints[.leftAnkle]!.y)
    joints[.rightAnkle] = CGPoint(x: rootX - 0.01, y: joints[.leftAnkle]!.y)
    let last = try #require(actionLine(joints, aspect: aspect).last)
    #expect(abs(last.x - joints[.rightAnkle]!.x) < 1e-9)
  }

  // MARK: 가장 가까운 모션

  @Test func 마네킹을_본_그대로의_관절은_그_모션과_방향을_고른다() throws {
    // 모션이 늘어도 같은 시험이 돈다. 같은 자세가 둘이면 어느 쪽이든 차이가 0이어야 한다.
    for motion in Motion.allCases {
      for direction in [0.0, 30, 120, 210] {
        let joints = figureJoints(
          motion, direction: direction, aspect: aspect, center: CGPoint(x: 0.4, y: 0.55),
          height: 0.6)
        let matches = motionMatches(joints, aspect: aspect)
        let best = try #require(matches.first)
        #expect(best.distance < 1e-9)
        let own = try #require(matches.first { $0.motion == motion })
        #expect(own.distance < 1e-9)
        #expect(abs(own.direction - direction) < 1e-9)
      }
    }
  }

  @Test func 등신과_크기가_달라도_자세를_고른다() throws {
    // 4등신 마네킹으로 그린 달리기·앉기·점프를 7등신 마네킹과 견준다. 관절 자리를 조금씩 흔든다.
    for (motion, direction) in [(Motion.run, 60.0), (.sit, 300), (.jump, 20), (.point, 340)] {
      var joints = figureJoints(
        motion, direction: direction, aspect: aspect, height: 0.45,
        proportions: .defaults(heads: 4))
      for (i, joint) in PoseJoint.allCases.enumerated() {
        let wobble = Double((i * 37) % 7 - 3) * 0.002
        joints[joint] = CGPoint(x: joints[joint]!.x + wobble, y: joints[joint]!.y - wobble)
      }
      let best = try #require(motionMatches(joints, aspect: aspect).first)
      #expect(best.motion == motion)
      let off = abs(normalizedDegrees(best.direction - direction + 180) - 180)
      #expect(off <= 20)
    }
  }

  @Test func 기울여_찍은_그림은_기울기를_되돌려_견준다() throws {
    let joints = figureJoints(.run, direction: 60, aspect: 1, height: 0.5)
    // 시계 방향으로 15° 돌린 그림.
    let r = 15 * Double.pi / 180
    let turned = joints.mapValues { p -> CGPoint in
      let (dx, dy) = (p.x - 0.5, p.y - 0.5)
      return CGPoint(x: 0.5 + dx * cos(r) - dy * sin(r), y: 0.5 + dx * sin(r) + dy * cos(r))
    }
    let best = try #require(motionMatches(turned, aspect: 1, roll: 15).first)
    #expect(best.motion == .run && best.direction == 60 && best.distance < 1e-9)
  }

  @Test func 관절이_적으면_견주지_않는다() {
    let joints = figureJoints(.stand, direction: 0, aspect: aspect)
    let few = joints.filter { [.nose, .neck, .root, .leftKnee].contains($0.key) }
    #expect(motionMatches(few, aspect: aspect).isEmpty)
  }

  // MARK: 처음 깔 값 · 저장

  @Test func 사람을_못_찾으면_가운데에_선_자세와_표시_점을_깐다() throws {
    let reading = PoseReading(detected: [:], aspect: aspect)
    #expect(!reading.foundPerson)
    #expect(Set(reading.joints.keys) == Set(PoseJoint.allCases))
    #expect(Set(reading.marks.keys) == Set(HeightMark.allCases))
    // 처음 짐작한 점은 7등신 마네킹 그대로라 7등신으로 잰다.
    let m = try #require(reading.measurement)
    #expect(abs(m.heads - 7) < 0.01)
    let lines = HeightLines.defaults(heads: 7)
    #expect(abs(m.shoulder - lines.shoulder) < 0.05)
    #expect(abs(m.crotch - lines.crotch) < 0.05)
    #expect(abs(m.knee - lines.knee) < 0.05)
    #expect(!reading.isEdited)
  }

  @Test func 못_찾은_관절은_찾은_관절에_맞춘_가장_가까운_포즈로_채운다() throws {
    let full = figureJoints(
      .stand, direction: 0, aspect: aspect, center: CGPoint(x: 0.7, y: 0.4), height: 0.5)
    // 발이 그림 밖으로 잘려 발목을 못 찾았다(무릎은 찾았다).
    let found = full.filter { ![.leftAnkle, .rightAnkle].contains($0.key) }
    let reading = PoseReading(detected: found, aspect: aspect)
    #expect(reading.foundPerson)
    for joint in PoseJoint.allCases {
      let p = try #require(reading.joints[joint])
      #expect(abs(p.x - full[joint]!.x) < 0.02 && abs(p.y - full[joint]!.y) < 0.02)
    }
  }

  @Test func 고친_관절과_표시_점을_저장했다_읽으면_같다() throws {
    var reading = PoseReading(
      detected: figureJoints(.walk, direction: 40, aspect: aspect), aspect: aspect)
    reading.joints[.leftWrist] = CGPoint(x: 0.1, y: 0.2)
    reading.marks[.knee] = CGPoint(x: 0.2, y: 0.8)
    reading.hiddenOverlays = [.actionLine]
    #expect(reading.isEdited)
    let read = try JSONDecoder().decode(PoseReading.self, from: JSONEncoder().encode(reading))
    #expect(read == reading)
    var reset = read
    reset.reset()
    #expect(!reset.isEdited)
    #expect(!read.shows(.actionLine) && read.shows(.skeleton))
  }
}
