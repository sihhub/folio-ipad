import CoreGraphics
import Foundation
import Testing
import simd

@testable import FolioCore

@Suite("그림 포즈")
struct DrawnPosesTests {
  let aspect = 1.5

  /// 마네킹을 본 그대로의 관절을 그림 안 한 자리에 놓는다 — 실제 그림 대신 쓰는 합성 사람.
  func person(
    _ motion: Motion, direction: Double = 30, x: Double = 0.5, y: Double = 0.5,
    height: Double = 0.5, without: Set<PoseJoint> = []
  ) -> [PoseJoint: CGPoint] {
    figureJoints(
      motion, direction: direction, aspect: aspect, center: CGPoint(x: x, y: y), height: height
    ).filter { !without.contains($0.key) }
  }

  // MARK: 맞추기 속도를 고쳐도 결과는 같다

  /// 고치기 전의 맞추기(방향마다 마네킹 관절을 다시 구하던 것)를 그대로 옮겨 둔 것.
  func referenceMatches(
    _ joints: [PoseJoint: CGPoint], aspect: Double, pitch: Double, roll: Double,
    proportions: ProportionSet
  ) -> [MotionMatch] {
    func normalized(_ points: [CGPoint]) -> [CGPoint]? {
      guard !points.isEmpty else { return nil }
      let n = Double(points.count)
      let cx = points.reduce(0) { $0 + $1.x } / n
      let cy = points.reduce(0) { $0 + $1.y } / n
      let spread =
        (points.reduce(0) { $0 + ($1.x - cx) * ($1.x - cx) + ($1.y - cy) * ($1.y - cy) } / n)
        .squareRoot()
      guard spread > 1e-9 else { return nil }
      return points.map { CGPoint(x: ($0.x - cx) / spread, y: ($0.y - cy) / spread) }
    }
    let keys = PoseJoint.allCases.filter { joints[$0] != nil }
    guard keys.count >= 8 else { return [] }
    let read = keys.map { CGPoint(x: joints[$0]!.x * aspect, y: joints[$0]!.y) }
    let r = -roll * .pi / 180
    let level = read.map {
      CGPoint(x: $0.x * cos(r) - $0.y * sin(r), y: $0.x * sin(r) + $0.y * cos(r))
    }
    guard let target = normalized(level) else { return [] }
    let skeleton = Skeleton(proportions: proportions)
    var matches: [MotionMatch] = []
    for motion in Motion.allCases {
      let body = skeleton.pose(motion)
      var best: MotionMatch?
      for i in 0..<36 {
        let direction = Double(i) * 10
        let projected = projectedJoints(body, direction: direction, pitch: pitch)
        guard let shape = normalized(keys.map { projected[$0]! }) else { continue }
        var d = 0.0
        for (a, b) in zip(shape, target) {
          d += (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)
        }
        d /= Double(keys.count)
        if d < (best?.distance ?? .infinity) {
          best = MotionMatch(motion: motion, direction: direction, distance: d)
        }
      }
      if let best { matches.append(best) }
    }
    return matches.sorted { $0.distance < $1.distance }
  }

  @Test func 미리_구한_마네킹_관절로_맞춰도_결과가_같다() {
    let cases: [([PoseJoint: CGPoint], Double, Double, ProportionSet)] = [
      (person(.run, direction: 60), 0, 0, .defaults(heads: 7)),
      (
        person(.sit, direction: 300, without: [.leftWrist, .rightAnkle]), 15, 0, .defaults(heads: 5)
      ),
      (person(.straightPunch, direction: 120), -20, 8, .defaults(heads: 8)),
      // 맞지 않는 자세(관절을 섞었다)도 같은 차이와 순서로 나온다.
      (
        Dictionary(
          uniqueKeysWithValues: zip(
            PoseJoint.allCases,
            person(.wave).sorted { $0.key.rawValue < $1.key.rawValue }.map(\.value)
          )), 0, 0, .defaults(heads: 7)
      ),
    ]
    for (joints, pitch, roll, proportions) in cases {
      let fast = motionMatches(
        joints, aspect: aspect, pitch: pitch, roll: roll, proportions: proportions)
      let slow = referenceMatches(
        joints, aspect: aspect, pitch: pitch, roll: roll, proportions: proportions)
      // 다리가 굽었다는 표시(`legsBent`)는 고른 뒤에 다는 것이라 옛 맞추기와는 포즈·방향·차이만 견준다.
      #expect(
        fast.map { MotionMatch(motion: $0.motion, direction: $0.direction, distance: $0.distance) }
          == slow)
    }
  }

  // MARK: 보기 화면과 같은 맞추기

  @Test func 견줄_관절은_찾았거나_옮긴_관절이다() {
    let found = person(.walk, without: [.leftAnkle, .rightAnkle, .leftKnee])
    var reading = PoseReading(detected: found, aspect: aspect)
    #expect(Set(reading.matchingJoints.keys) == Set(found.keys))
    // 채워 둔 발목을 손으로 옮기면 견준다.
    reading.joints[.leftAnkle] = CGPoint(x: 0.4, y: 0.9)
    #expect(Set(reading.matchingJoints.keys) == Set(found.keys).union([.leftAnkle]))
    // 찾은 관절이 8개보다 적으면 채운 관절까지 모두 견준다.
    let few = PoseReading(detected: person(.walk).filter { $0.key.isLeft }, aspect: aspect)
    #expect(few.matchingJoints.count == PoseJoint.allCases.count)
    #expect(few.motionMatch() != nil)
  }

  // MARK: 사람 여럿

  @Test func 관절_8개_이상인_사람을_큰_사람부터_4명까지_고른다() {
    let small = person(.wave, x: 0.15, height: 0.2)
    let big = person(.run, x: 0.5, height: 0.8)
    let middle = person(.sit, x: 0.8, height: 0.4)
    let few = person(.stand, x: 0.3, height: 0.9).filter { $0.key.isLeft }  // 6개
    let tiny = person(.wave, x: 0.9, y: 0.2, height: 0.1)
    let tiny2 = person(.wave, x: 0.1, y: 0.2, height: 0.08)
    let picked = largestFigures([small, big, few, middle, tiny, tiny2], aspect: aspect)
    #expect(picked == [big, middle, small, tiny])
  }

  @Test func 사람마다_가장_가까운_포즈와_방향을_맞춘다() throws {
    let people = [
      person(.straightPunch, direction: 120, x: 0.3, height: 0.7),
      person(.sit, direction: 300, x: 0.75, height: 0.4),
    ]
    let figures = PictureFigures(detected: people, aspect: aspect)
    #expect(figures.version == PictureFigures.currentVersion)
    #expect(figures.people.count == 2 && figures.figures.count == 2)
    let first = figures.figures[0]
    #expect(first.motion == .straightPunch && first.direction == 120 && first.distance < 1e-9)
    #expect(figures.figures[1].motion == .sit && figures.figures[1].direction == 300)
    #expect(!first.isOther && first.group == .fight && figures.figures[1].group == .daily)
    #expect(!first.isEdited)
    #expect(first.box == jointBox(people[0]))
    #expect(figures.people[0].detected == people[0])
  }

  @Test func 맞춘_포즈가_설명하지_못하는_사람은_그_밖의_자세다() throws {
    // 누운 사람: 선 자세를 그림에서 90° 눕혔다(포즈 40개에 눕는 자세는 없다).
    let standing = person(.stand, direction: 0, height: 0.5)
    let lying = standing.mapValues { p in
      CGPoint(x: 0.5 + (p.y - 0.5) / aspect, y: 0.5 - (p.x - 0.5) * aspect)
    }
    let figure = try #require(PictureFigures(detected: [lying], aspect: aspect).figures.first)
    #expect(figure.distance > otherPoseDistance)
    #expect(figure.isOther && figure.group == .other)
    // 마네킹을 본 그대로에 관절을 조금 흔든 사람은 맞춘 포즈에 남는다.
    var wobbly = person(.run, direction: 60)
    for (i, joint) in PoseJoint.allCases.enumerated() {
      let w = Double((i * 37) % 7 - 3) * 0.003
      wobbly[joint] = CGPoint(x: wobbly[joint]!.x + w, y: wobbly[joint]!.y - w)
    }
    let near = try #require(PictureFigures(detected: [wobbly], aspect: aspect).figures.first)
    #expect(!near.isOther && near.motion == .run)
  }

  // MARK: 손으로 고친 사람

  @Test func 손으로_고친_사람은_저장하고_다시_맞춘다() throws {
    let vision = [person(.run, x: 0.3, height: 0.7), person(.sit, x: 0.78, height: 0.4)]
    var figures = PictureFigures(detected: vision, aspect: aspect)
    var pose = figures.people[1]
    // 앉은 사람을 손으로 「쪼그려 앉기」로 고쳤다.
    let squat = person(.squat, direction: 300, x: 0.78, height: 0.4)
    pose.joints = squat
    figures.update(1, to: pose)
    #expect(!figures.figures[0].isEdited && figures.figures[0].motion == .run)
    let edited = figures.figures[1]
    #expect(edited.isEdited && edited.motion == .squat && edited.joints == squat)
    #expect(figures.people[1] == pose)
    // 고친 것을 되돌리면 Vision이 찾은 사람으로 돌아간다.
    pose.reset()
    figures.update(1, to: pose)
    #expect(figures.figures == PictureFigures(detected: vision, aspect: aspect).figures)
  }

  @Test func 참고_탭_시절에_고친_인물은_그_사람_자리에_넣는다() throws {
    let vision = [person(.run, x: 0.3, height: 0.7), person(.sit, x: 0.78, height: 0.4)]
    var figures = PictureFigures(detected: vision, aspect: aspect)
    var pose = PoseReading(detected: vision[1], aspect: aspect)
    // 고치지 않은 옛 인물 읽기는 아무것도 바꾸지 않는다.
    figures.adopt(legacy: pose)
    #expect(figures == PictureFigures(detected: vision, aspect: aspect))
    pose.joints = person(.squat, direction: 300, x: 0.78, height: 0.4)
    figures.adopt(legacy: pose)
    #expect(figures.people.count == 2)
    #expect(figures.figures[1].isEdited && figures.figures[1].motion == .squat)
    #expect(!figures.figures[0].isEdited)
  }

  @Test func Vision이_놓친_사람을_손으로_찍었으면_맨_앞에_더한다() throws {
    let vision = (0..<4).map { person(.stand, x: 0.12 + Double($0) * 0.25, y: 0.3, height: 0.25) }
    var figures = PictureFigures(detected: vision, aspect: aspect)
    var pose = PoseReading(detected: [:], aspect: aspect)
    pose.joints = person(.wave, x: 0.5, y: 0.8, height: 0.3)
    figures.adopt(legacy: pose)
    #expect(figures.figures.count == drawnFiguresPerPicture)
    #expect(figures.figures[0].isEdited && figures.figures[0].motion == .wave)
    #expect(figures.figures.dropFirst().allSatisfy { !$0.isEdited })
  }

  @Test func 저장했다_읽으면_같다() throws {
    var figures = PictureFigures(
      detected: [person(.run, x: 0.3), person(.sit, x: 0.7, height: 0.4)], aspect: aspect)
    var pose = figures.people[1]
    pose.joints[.leftWrist] = CGPoint(x: 0.6, y: 0.3)
    pose.hiddenOverlays = [.heights]
    figures.update(1, to: pose)
    let read = try JSONDecoder().decode(
      PictureFigures.self, from: JSONEncoder().encode(figures))
    #expect(read == figures)
  }

  // MARK: 등신 짐작

  @Test func 마네킹_관절에서_그_등신을_짐작한다() throws {
    for heads in [3.0, 4, 5, 6.5, 7, 8, 9] {
      for (motion, direction) in [(Motion.attention, 0.0), (.stand, 45), (.walk, 90)] {
        let joints = figureJoints(
          motion, direction: direction, aspect: aspect, proportions: .defaults(heads: heads))
        let found = try #require(estimatedHeads(joints, aspect: aspect))
        #expect(abs(found - heads) < 0.5)
        // 처음 깐 눈금은 짐작한 등신을 그대로 잰다.
        let reading = PoseReading(detected: joints, aspect: aspect)
        #expect(abs((reading.heads ?? 0) - found) < 1e-6)
      }
    }
  }

  @Test func 다리나_목을_못_찾으면_등신을_짐작하지_않는다() {
    let upper = person(.wave).filter {
      ![.leftKnee, .rightKnee, .leftAnkle, .rightAnkle].contains($0.key)
    }
    #expect(estimatedHeads(upper, aspect: aspect) == nil)
    var reading = PoseReading(detected: upper, aspect: aspect)
    #expect(reading.heads == nil)
    // 눈금을 손으로 고치면 그 값을 쓴다.
    reading.marks[.sole] = CGPoint(x: reading.marks[.sole]!.x, y: reading.marks[.sole]!.y + 0.05)
    #expect(reading.heads != nil)
  }

  // MARK: 자동으로 나누기

  @Test func 큰_사람이_있으면_캐릭터_작은_사람과_장소면_세계관_나머지는_스토리() {
    let tall = person(.stand, height: 0.6)
    let small = person(.walk, height: 0.15)
    let middle = person(.walk, height: 0.3)
    let place = ["outdoor": 0.8, "sky": 0.5]
    #expect(sortedKind(people: [small, tall], aspect: aspect, labels: place) == .character)
    #expect(sortedKind(people: [small], aspect: aspect, labels: place) == .world)
    #expect(sortedKind(people: [], aspect: aspect, labels: ["interior_room": 0.4]) == .world)
    #expect(sortedKind(people: [middle], aspect: aspect, labels: place) == .story)
    #expect(sortedKind(people: [], aspect: aspect, labels: ["art": 0.9, "outdoor": 0.2]) == .story)
    // 관절이 8개보다 적은 큰 사람은 캐릭터로 치지 않는다.
    let few = tall.filter { $0.key.isLeft }
    #expect(sortedKind(people: [few], aspect: aspect, labels: place) == .world)
  }

  @Test func 카드_아래_한_줄() {
    var c = ReadComposition(aspect: aspect, grid: .thirds, horizon: HorizonLine(height: 0.85))
    c.vanishingPoints = [VanishingPoint(position: CGPoint(x: 0.5, y: 0.85), spread: 140)]
    let reading = CompositionReading(detected: c)
    #expect(reading.perspectiveSummary == "1점 투시 · \(c.angle.label)")
    #expect(c.sceneSummary(people: 2) == "3분할 · \(c.angle.label) · 인물 2")
    #expect(c.sceneSummary(people: 0) == "3분할 · \(c.angle.label)")
    #expect(
      CompositionReading(detected: ReadComposition(aspect: aspect)).perspectiveSummary.hasPrefix(
        "소실점 못 찾음"))
  }

  // MARK: 카드 상자

  @Test func 카드_상자는_관절_범위에_여백을_두고_그림_안에_있다() {
    let box = CGRect(x: 0.4, y: 0.3, width: 0.12, height: 0.4)
    let card = figureCardBox(box, aspect: aspect)
    #expect(card.contains(box))
    // 여백은 몸 크기(긴 변)의 20%, 머리 위는 더.
    #expect(abs((box.minY - card.minY) - box.height * 0.28) < 1e-9)
    #expect(abs((card.maxY - box.maxY) - box.height * 0.2) < 1e-9)
    #expect(CGRect(x: 0, y: 0, width: 1, height: 1).contains(card))
  }

  @Test func 너무_가늘거나_납작한_카드는_넓힌다() {
    for box in [
      CGRect(x: 0.5, y: 0.2, width: 0.01, height: 0.6),  // 한 줄로 선 관절
      CGRect(x: 0.2, y: 0.5, width: 0.5, height: 0.04),  // 누운 사람
    ] {
      let card = figureCardBox(box, aspect: aspect)
      let ratio = card.width * aspect / card.height
      #expect(ratio >= 0.5 - 1e-9 && ratio <= 1.5 + 1e-9)
      #expect(card.contains(box))
    }
  }

  @Test func 그림_끝의_사람은_카드를_안으로_밀고_그림보다_크게_자르지_않는다() {
    let edge = figureCardBox(CGRect(x: 0.9, y: 0.6, width: 0.08, height: 0.38), aspect: aspect)
    #expect(edge.maxX <= 1 + 1e-9 && edge.maxY <= 1 + 1e-9)
    #expect(edge.minX >= 0 && edge.minY >= 0)
    let whole = figureCardBox(CGRect(x: 0.02, y: 0.02, width: 0.96, height: 0.96), aspect: aspect)
    #expect(abs(whole.minX) < 1e-9 && abs(whole.minY) < 1e-9)
    #expect(abs(whole.width - 1) < 1e-9 && abs(whole.height - 1) < 1e-9)
  }

  // MARK: 갤러리 순서

  func figure(_ motion: Motion, _ distance: Double) -> DrawnFigure {
    DrawnFigure(
      joints: [:], box: .zero, motion: motion, direction: 0, distance: distance)
  }

  @Test func 분류는_표_순서_분류_안은_포즈_순서_같은_포즈는_가까운_것부터() {
    let items: [(String, DrawnFigure)] = [
      ("앉기", figure(.sit, 0.02)),
      ("먼 펀치", figure(.straightPunch, 0.05)),
      ("기쁨", figure(.joy, 0.01)),
      ("가까운 펀치", figure(.straightPunch, 0.01)),
      ("못 맞춘 달리기", figure(.run, 0.5)),
      ("파이팅", figure(.fightingStance, 0.03)),
      ("못 맞춘 차렷", figure(.attention, 0.3)),
      ("달리기", figure(.run, 0.04)),
    ]
    let gallery = drawnPoseGallery(items) { $0.1 }
    #expect(gallery.map(\.group) == [.basic, .fight, .daily, .emotion, .other])
    #expect(
      gallery.map { $0.items.map(\.0) } == [
        ["달리기"], ["파이팅", "가까운 펀치", "먼 펀치"], ["앉기"], ["기쁨"], ["못 맞춘 차렷", "못 맞춘 달리기"],
      ])
  }

  @Test func 포즈_하나만_거른다() {
    let run = figure(.run, 0.03)
    let farRun = figure(.run, 0.4)
    let sit = figure(.sit, 0.02)
    #expect([run, farRun, sit].filter(DrawnPoseFilter.motion(.run).includes) == [run])
    #expect([run, farRun, sit].filter(DrawnPoseFilter.other.includes) == [farRun])
    #expect([run, farRun, sit].filter(DrawnPoseFilter.all.includes).count == 3)
  }
}
