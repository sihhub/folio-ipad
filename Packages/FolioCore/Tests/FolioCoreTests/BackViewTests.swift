import CoreGraphics
import Foundation
import Testing
import simd

@testable import FolioCore

/// 명세 6단계 「캐릭터 그림 읽기」 — 가려서 못 찾은 관절과 뒷모습. 실제 그림 대신 마네킹을 투영한 합성 관절로 시험한다.
@Suite("뒷모습과 가려진 관절")
struct BackViewTests {
  let aspect = 1.5

  /// 마네킹을 그 방향에서 본 관절과 귀(그림 비율). 귀는 머리 가운데 옆, 코보다 조금 위·뒤에 둔다 — 사람 귀 자리.
  func figure(
    _ motion: Motion, direction: Double, heads: Double = 7,
    center: CGPoint = CGPoint(x: 0.5, y: 0.5),
    height: Double = 0.6
  ) -> (joints: [PoseJoint: CGPoint], leftEar: CGPoint, rightEar: CGPoint) {
    let body = Skeleton(proportions: .defaults(heads: heads)).pose(motion)
    let s = body.skeleton
    let projected = projectedJoints(body, direction: direction, pitch: 0)
    let turn = rotationY(-direction * .pi / 180)
    func screen(_ v: Vec3) -> CGPoint {
      let w = turn * v
      return CGPoint(x: w.x, y: -w.y)
    }
    let earY = s.lines.heads - s.headRadius * 1.15
    let left = screen(body.attached(Vec3(s.headRadius, earY, -0.1 * s.headRadius), to: .head))
    let right = screen(body.attached(Vec3(-s.headRadius, earY, -0.1 * s.headRadius), to: .head))
    let ys = projected.values.map(\.y)
    let xs = projected.values.map(\.x)
    let (top, bottom) = (ys.min()!, ys.max()!)
    let scale = height / (bottom - top)
    let (mx, my) = ((xs.min()! + xs.max()!) / 2, (top + bottom) / 2)
    func place(_ p: CGPoint) -> CGPoint {
      CGPoint(x: center.x + (p.x - mx) * scale / aspect, y: center.y + (p.y - my) * scale)
    }
    return (projected.mapValues(place), place(left), place(right))
  }

  /// 몸 가운데 축(목 → 골반)에서 화면 오른쪽이 +인 거리(그림 높이 단위).
  func side(_ p: CGPoint, _ joints: [PoseJoint: CGPoint]) -> Double {
    let (neck, root) = (joints[.neck]!, joints[.root]!)
    let axis = CGPoint(x: (root.x - neck.x) * aspect, y: root.y - neck.y)
    let v = CGPoint(x: (p.x - neck.x) * aspect, y: p.y - neck.y)
    return (axis.y * v.x - axis.x * v.y) / hypot(axis.x, axis.y)
  }

  func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
    hypot((a.x - b.x) * aspect, a.y - b.y)
  }

  // MARK: 빈 관절 채우기

  /// 맞춘 방향에서 본 차렷의 그 관절 자리를, 찾은 뿌리 관절(어깨·고관절 또는 목·골반)에 매단 것.
  func hanging(
    _ joint: PoseJoint, from anchor: PoseJoint, found: [PoseJoint: CGPoint], scale: Double,
    direction: Double
  ) -> CGPoint {
    let att = projectedJoints(
      Skeleton(proportions: .defaults(heads: Format.headsDefault)).pose(.attention),
      direction: direction, pitch: 0)
    let a = found[anchor]!
    return CGPoint(
      x: a.x + (att[joint]!.x - att[anchor]!.x) * scale / aspect,
      y: a.y + (att[joint]!.y - att[anchor]!.y) * scale)
  }

  /// `figure`가 마네킹(머리 배수)을 그림에 놓은 배율.
  func figureScale(_ motion: Motion, direction: Double, height: Double = 0.6) -> Double {
    let projected = projectedJoints(
      Skeleton(proportions: .defaults(heads: 7)).pose(motion), direction: direction, pitch: 0)
    let ys = projected.values.map(\.y)
    return height / (ys.max()! - ys.min()!)
  }

  @Test func 뒤에서_본_걷기에서_한쪽_팔을_지우면_채운_팔이_화면_같은_쪽에_온다() throws {
    let full = figure(.walk, direction: 180).joints
    // 뒤에서 보면 왼쪽 어깨가 화면 왼쪽이다.
    #expect(side(full[.leftShoulder]!, full) < 0)
    for hidden in [[PoseJoint.leftElbow, .leftWrist], [.rightElbow, .rightWrist]] {
      let found = full.filter { !hidden.contains($0.key) }
      let reading = PoseReading(detected: found, aspect: aspect)
      let shoulder = hidden[0].isLeft ? PoseJoint.leftShoulder : .rightShoulder
      let match = try #require(motionMatches(found, aspect: aspect).first)
      for joint in hidden {
        let filled = try #require(reading.joints[joint])
        #expect(side(filled, full) * side(full[shoulder]!, full) > 0)
        // 팔을 통째로 못 찾았으니 걷기의 흔든 팔이 아니라 같은 방향에서 본 차렷처럼 내려 둔다.
        let expected = hanging(
          joint, from: shoulder, found: found, scale: figureScale(.walk, direction: 180),
          direction: match.direction)
        #expect(distance(filled, expected) < 1e-6)
      }
    }
  }

  @Test func 끝_관절만_없으면_맞춘_포즈와_방향으로_채운다() throws {
    // 뒤 3/4에서 본 허리에 손: 왼손목만 가렸다. 찾은 팔꿈치가 포즈를 받쳐 손이 허리로 온다.
    let full = figure(.handsOnHips, direction: 150).joints
    let found = full.filter { $0.key != .leftWrist }
    let reading = PoseReading(detected: found, aspect: aspect)
    #expect(distance(try #require(reading.joints[.leftWrist]), full[.leftWrist]!) < 0.02)
    // 뒤에서 본 걷기의 손목 하나도 그렇다.
    let walk = figure(.walk, direction: 180).joints
    for wrist in [PoseJoint.leftWrist, .rightWrist] {
      let one = PoseReading(detected: walk.filter { $0.key != wrist }, aspect: aspect)
      #expect(distance(try #require(one.joints[wrist]), walk[wrist]!) < 0.02)
    }
  }

  @Test func 팔을_통째로_못_찾으면_맞춘_포즈의_팔을_가져오지_않고_내려_둔다() throws {
    // 정면 칼 팔상: 두 손이 오른 어깨 위에 있다. 왼 팔꿈치·손목을 못 찾았으면 왼손을 오른 어깨로 가져가지 않는다.
    let full = figure(.swordShoulder, direction: 0).joints
    // 정면이라 왼쪽 어깨는 화면 오른쪽이고, 칼 팔상의 왼손목은 몸을 가로질러 화면 왼쪽에 있다.
    #expect(side(full[.leftShoulder]!, full) > 0 && side(full[.leftWrist]!, full) < 0)
    let found = full.filter { ![.leftElbow, .leftWrist].contains($0.key) }
    let match = try #require(motionMatches(found, aspect: aspect).first)
    let reading = PoseReading(detected: found, aspect: aspect)
    let shoulder = full[.leftShoulder]!
    for joint in [PoseJoint.leftElbow, .leftWrist] {
      let filled = try #require(reading.joints[joint])
      #expect(side(filled, full) > 0)
      #expect(filled.y > shoulder.y)
      let expected = hanging(
        joint, from: .leftShoulder, found: found,
        scale: figureScale(.swordShoulder, direction: 0), direction: match.direction)
      #expect(distance(filled, expected) < 1e-6)
    }
    #expect(reading.joints[.leftWrist]!.y > reading.joints[.leftElbow]!.y)
  }

  @Test func 다리를_통째로_못_찾으면_꼰_다리를_가져오지_않고_내려_둔다() throws {
    // 정면 다리 꼬고 앉기: 오른 무릎·발목을 못 찾았다. 채운 오른다리는 오른 고관절 쪽(화면 왼쪽)에서 아래로 내려온다.
    let full = figure(.sit, direction: 0).joints
    let found = full.filter { ![.rightKnee, .rightAnkle].contains($0.key) }
    let reading = PoseReading(detected: found, aspect: aspect)
    let hip = full[.rightHip]!
    #expect(side(hip, full) < 0)
    for joint in [PoseJoint.rightKnee, .rightAnkle] {
      let filled = try #require(reading.joints[joint])
      #expect(side(filled, full) < 0)
      #expect(filled.y > hip.y)
    }
    #expect(reading.joints[.rightAnkle]!.y > reading.joints[.rightKnee]!.y)
  }

  @Test func 어깨까지_못_찾아도_차렷처럼_내려_둔다() throws {
    let full = figure(.joy, direction: 180).joints
    let found = full.filter { ![.leftShoulder, .leftElbow, .leftWrist].contains($0.key) }
    let match = try #require(motionMatches(found, aspect: aspect).first)
    let reading = PoseReading(detected: found, aspect: aspect)
    for joint in [PoseJoint.leftShoulder, .leftElbow, .leftWrist] {
      let filled = try #require(reading.joints[joint])
      // 뒷모습이라 왼팔은 화면 왼쪽, 목에 매달려 차렷처럼 내려와 있다(기쁨처럼 들지 않는다).
      #expect(side(filled, full) < 0)
      let expected = hanging(
        joint, from: .neck, found: found, scale: figureScale(.joy, direction: 180),
        direction: match.direction)
      #expect(distance(filled, expected) < 1e-6)
    }
    #expect(reading.joints[.leftWrist]!.y > full[.neck]!.y)
  }

  @Test func 찾은_관절이_적으면_차렷을_돌려_가장_잘_맞는_방향으로_채운다() throws {
    for direction in [0.0, 40, 180, 220] {
      let full = figure(.attention, direction: direction).joints
      // 몸통과 한쪽 어깨만(7개) 찾았다.
      let found = full.filter {
        [.nose, .neck, .leftShoulder, .rightShoulder, .root, .leftHip, .rightHip].contains($0.key)
      }
      let reading = PoseReading(detected: found, aspect: aspect)
      for joint in [PoseJoint.leftWrist, .rightWrist, .leftAnkle, .rightAnkle] {
        let filled = try #require(reading.joints[joint])
        #expect(distance(filled, full[joint]!) < 0.03)
      }
    }
  }

  @Test func 얼굴은_없고_귀만_찾았으면_뒤쪽_방향으로_채운다() throws {
    let full = figure(.attention, direction: 180).joints
    // 가운데 관절(머리 자리·목·골반)만으로는 앞뒤를 가를 수 없다.
    let found = full.filter { [.nose, .neck, .root].contains($0.key) }
    let back = PoseReading(detected: found, aspect: aspect, facingAway: true)
    #expect(side(try #require(back.joints[.leftShoulder]), full) < 0)
    #expect(side(try #require(back.joints[.leftWrist]), full) < 0)
    let front = PoseReading(detected: found, aspect: aspect)
    #expect(side(try #require(front.joints[.leftShoulder]), full) > 0)
  }

  @Test func 빈_관절은_가장_가까이_이어진_찾은_관절에_매단다() throws {
    // 찾은 오른쪽 어깨를 마네킹 자리에서 조금 비켜 놓아도 채운 팔꿈치는 그 어깨에서 위팔 길이만큼 아래에 달린다.
    var found = figure(.attention, direction: 180).joints
    let model = found
    found[.rightShoulder]!.x += 0.02
    found[.rightElbow] = nil
    found[.rightWrist] = nil
    let joints = completedJoints(found, aspect: aspect)
    let upper = CGPoint(
      x: model[.rightElbow]!.x - model[.rightShoulder]!.x,
      y: model[.rightElbow]!.y - model[.rightShoulder]!.y)
    let filled = CGPoint(
      x: joints[.rightElbow]!.x - found[.rightShoulder]!.x,
      y: joints[.rightElbow]!.y - found[.rightShoulder]!.y)
    #expect(abs(filled.x - upper.x) < 0.005 && abs(filled.y - upper.y) < 0.005)
  }

  @Test func 아무것도_못_찾으면_가운데에_선_차렷이다() {
    let none = completedJoints([:], aspect: aspect)
    #expect(none == figureJoints(.attention, direction: 0, aspect: aspect))
    let away = completedJoints([:], aspect: aspect, facingAway: true)
    #expect(away == figureJoints(.attention, direction: 180, aspect: aspect))
  }

  @Test func 찾은_관절은_그대로_둔다() {
    let full = figure(.run, direction: 200).joints
    let found = full.filter { ![.leftKnee, .leftAnkle, .rightWrist].contains($0.key) }
    let joints = completedJoints(found, aspect: aspect)
    for (joint, p) in found { #expect(joints[joint] == p) }
  }

  // MARK: 머리 자리

  @Test func 코가_없으면_두_귀_가운데에서_목_쪽으로_조금_내려_머리_자리를_잡는다() throws {
    let joints: [PoseJoint: CGPoint] = [
      .neck: CGPoint(x: 0.5, y: 0.4), .root: CGPoint(x: 0.5, y: 0.7),
    ]
    let face = FacePoints(leftEar: CGPoint(x: 0.48, y: 0.3), rightEar: CGPoint(x: 0.52, y: 0.3))
    let head = try #require(headPoint(joints, face: face, aspect: aspect))
    #expect(abs(head.x - 0.5) < 1e-12)
    #expect(abs(head.y - (0.3 - 0.1 * earToNoseRatio)) < 1e-12)
    // 코가 있으면 잡지 않는다.
    var withNose = joints
    withNose[.nose] = CGPoint(x: 0.5, y: 0.31)
    #expect(headPoint(withNose, face: face, aspect: aspect) == nil)
    // 얼굴 점이 없으면 잡지 않는다.
    #expect(headPoint(joints, face: FacePoints(), aspect: aspect) == nil)
  }

  @Test func 두_눈이_있으면_눈으로_잡는다() throws {
    let joints: [PoseJoint: CGPoint] = [.neck: CGPoint(x: 0.5, y: 0.4)]
    let face = FacePoints(
      leftEye: CGPoint(x: 0.49, y: 0.32), rightEye: CGPoint(x: 0.51, y: 0.32),
      leftEar: CGPoint(x: 0.47, y: 0.3), rightEar: CGPoint(x: 0.53, y: 0.3))
    let head = try #require(headPoint(joints, face: face, aspect: aspect))
    #expect(abs(head.y - (0.32 - 0.08 * eyeToNoseRatio)) < 1e-12)
  }

  @Test func 한쪽_귀만_있으면_몸_축으로_내려_잡는다() throws {
    // 몸이 기울었다: 목에서 골반으로 가는 축을 따라 귀 높이만 쓴다.
    let joints: [PoseJoint: CGPoint] = [
      .neck: CGPoint(x: 0.5, y: 0.4), .root: CGPoint(x: 0.5 - 0.1 / aspect, y: 0.7),
    ]
    let face = FacePoints(rightEar: CGPoint(x: 0.56, y: 0.3))
    let head = try #require(headPoint(joints, face: face, aspect: aspect))
    // 머리 자리는 몸 축 위에 있다.
    let axis = CGPoint(x: (joints[.neck]!.x - joints[.root]!.x) * aspect, y: 0.4 - 0.7)
    let v = CGPoint(x: (head.x - 0.5) * aspect, y: head.y - 0.4)
    #expect(abs(axis.x * v.y - axis.y * v.x) < 1e-12)
    #expect(head.y < 0.4)
    // 목이 없으면 두 어깨 가운데를 목으로 본다.
    let shoulders: [PoseJoint: CGPoint] = [
      .leftShoulder: CGPoint(x: 0.45, y: 0.4), .rightShoulder: CGPoint(x: 0.55, y: 0.4),
    ]
    let up = try #require(headPoint(shoulders, face: face, aspect: aspect))
    #expect(abs(up.x - 0.5) < 1e-12 && abs(up.y - (0.3 - 0.1 * earToNoseRatio)) < 1e-12)
  }

  @Test func 귀만_찾은_사람은_뒷모습이다() {
    let ears = FacePoints(leftEar: CGPoint(x: 0.4, y: 0.2))
    #expect(DetectedPerson(joints: [:], face: ears).facingAway)
    #expect(!DetectedPerson(joints: [.nose: CGPoint(x: 0.4, y: 0.2)], face: ears).facingAway)
    var eye = ears
    eye.rightEye = CGPoint(x: 0.41, y: 0.2)
    #expect(!DetectedPerson(joints: [:], face: eye).facingAway)
    #expect(!DetectedPerson(joints: [:]).facingAway)
  }

  @Test func 코를_지우고_귀만_남겨도_등신을_짐작한다() throws {
    for heads in [4.0, 5, 6, 7, 8] {
      for (motion, direction) in [(Motion.attention, 180.0), (.walk, 160), (.stand, 210)] {
        let f = figure(motion, direction: direction, heads: heads)
        var joints = f.joints
        joints[.nose] = nil
        #expect(estimatedHeads(joints, aspect: aspect) == nil)
        let person = DetectedPerson(
          joints: joints, face: FacePoints(leftEar: f.leftEar, rightEar: f.rightEar))
        let read = person.readJoints(aspect: aspect)
        let found = try #require(estimatedHeads(read, aspect: aspect))
        #expect(abs(found - heads) < 0.5)
        let figures = PictureFigures(people: [person], aspect: aspect)
        let reading = try #require(figures.people.first)
        #expect(abs((reading.heads ?? 0) - found) < 1e-6)
      }
    }
  }

  @Test func 귀로_잡은_머리_자리도_관절로_세어_카드를_만든다() throws {
    let f = figure(.walk, direction: 180)
    // 코·팔꿈치·손목·한쪽 발목을 못 찾아 Vision 관절은 7개다.
    let joints = f.joints.filter {
      ![.nose, .leftElbow, .rightElbow, .leftWrist, .rightWrist, .rightAnkle].contains($0.key)
    }
    #expect(joints.count == 9)
    var seven = joints
    seven[.leftAnkle] = nil
    seven[.leftKnee] = nil
    #expect(seven.count == 7)
    let ears = FacePoints(leftEar: f.leftEar, rightEar: f.rightEar)
    #expect(PictureFigures(detected: [seven], aspect: aspect).people.isEmpty)
    let figures = PictureFigures(
      people: [DetectedPerson(joints: seven, face: ears)], aspect: aspect)
    let reading = try #require(figures.people.first)
    #expect(reading.detected.count == 8 && reading.detected[.nose] != nil)
    // 뒷모습으로 채운다: 채운 왼손은 화면 왼쪽.
    #expect(side(try #require(reading.joints[.leftWrist]), f.joints) < 0)
  }

  // MARK: 방향 이름

  @Test func 방향은_정면에서_떨어진_각으로_이름을_붙인다() {
    let cases: [(Double, ViewDirection)] = [
      (0, .front), (22.5, .front), (23, .threeQuarter), (67.5, .threeQuarter), (90, .side),
      (112.5, .side), (113, .backThreeQuarter), (157.5, .backThreeQuarter), (160, .back),
      (180, .back), (200, .back), (210, .backThreeQuarter), (270, .side), (330, .threeQuarter),
      (340, .front), (-20, .front), (520, .back),
    ]
    for (degrees, name) in cases { #expect(ViewDirection(degrees: degrees) == name) }
    #expect(directionLabel(160) == "뒤 160°")
    #expect(directionLabel(210) == "뒤 3/4 210°")
    #expect(directionLabel(30) == "3/4 30°")
    #expect(directionLabel(-20) == "정면 340°")
    #expect(directionLabel(359.6) == "정면 0°")
    #expect(Motion.attention.label == "차렷")
  }

  // MARK: 다시 읽기

  @Test func 다시_읽으면_손으로_고친_관절과_눈금을_옮겨_온다() throws {
    let walker = figure(.walk, direction: 180, center: CGPoint(x: 0.3, y: 0.5)).joints
    let sitter = figure(.sit, direction: 30, center: CGPoint(x: 0.75, y: 0.6), height: 0.35).joints
    let hidden = walker.filter { ![.leftElbow, .leftWrist].contains($0.key) }
    // 옛 읽기: 버전 1 규칙으로 읽었다고 치고, 걷는 사람의 왼쪽 손목과 발바닥 눈금을 고쳤다.
    var old = PictureFigures(detected: [hidden, sitter], aspect: aspect)
    var walking = old.people[0]
    walking.joints[.leftWrist] = CGPoint(x: 0.21, y: 0.52)
    walking.marks[.sole] = CGPoint(x: walking.marks[.sole]!.x, y: walking.marks[.sole]!.y + 0.02)
    walking.hiddenOverlays = [.actionLine]
    old.update(0, to: walking)
    var sitting = old.people[1]
    sitting.hiddenOverlays = [.heights]
    old.update(1, to: sitting)

    var new = PictureFigures(detected: [sitter, hidden], aspect: aspect)
    let fresh = new
    new.adopt(outdated: old)
    #expect(new.people.count == 2)
    let merged = new.people[0]
    #expect(merged.version == PoseReading.currentVersion)
    #expect(merged.joints[.leftWrist] == CGPoint(x: 0.21, y: 0.52))
    // 손대지 않은 채운 관절은 새 규칙으로 채운 자리다.
    #expect(merged.joints[.leftElbow] == fresh.people[0].joints[.leftElbow])
    #expect(merged.marks == walking.marks)
    #expect(merged.hiddenOverlays == [.actionLine])
    #expect(merged.isEdited && new.figures[0].isEdited)
    // 고치지 않은 사람은 겹침만 옮긴다.
    #expect(new.people[1].joints == fresh.people[1].joints)
    #expect(new.people[1].hiddenOverlays == [.heights] && !new.figures[1].isEdited)
  }

  @Test func 다시_읽어_같은_사람이_없으면_고친_사람을_맨_앞에_둔다() {
    let walker = figure(.walk, direction: 180, center: CGPoint(x: 0.3, y: 0.5)).joints
    let sitter = figure(.sit, direction: 30, center: CGPoint(x: 0.75, y: 0.6), height: 0.35).joints
    var old = PictureFigures(detected: [walker], aspect: aspect)
    var edited = old.people[0]
    edited.joints[.leftWrist] = CGPoint(x: 0.2, y: 0.5)
    old.update(0, to: edited)
    var new = PictureFigures(detected: [sitter], aspect: aspect)
    new.adopt(outdated: old)
    #expect(new.people.count == 2 && new.people[0] == edited && new.figures[0].isEdited)
    // 고치지 않은 사람은 그냥 빠진다.
    var plain = PictureFigures(detected: [sitter], aspect: aspect)
    plain.adopt(outdated: PictureFigures(detected: [walker], aspect: aspect))
    #expect(plain == PictureFigures(detected: [sitter], aspect: aspect))
  }
}
