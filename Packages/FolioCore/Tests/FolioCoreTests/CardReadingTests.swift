import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

/// 명세 6단계 「캐릭터 그림 읽기」 — 카드의 방향·포즈 이름·등신이 틀리지 않게 하는 규칙. 마네킹을 투영한 합성 관절로 시험한다.
@Suite("카드 읽기")
struct CardReadingTests {
  let aspect = 1.5

  func person(
    _ motion: Motion, direction: Double, x: Double = 0.5, height: Double = 0.5
  ) -> [PoseJoint: CGPoint] {
    figureJoints(
      motion, direction: direction, aspect: aspect, center: CGPoint(x: x, y: 0.5), height: height)
  }

  // MARK: 얼굴과 방향

  @Test func 두_눈을_또렷이_찾았을_때만_얼굴이_보이는_사람이다() {
    let eyes = (CGPoint(x: 0.48, y: 0.2), CGPoint(x: 0.52, y: 0.2))
    func shows(_ left: Double, _ right: Double) -> Bool {
      DetectedPerson(
        joints: [:],
        face: FacePoints(
          leftEye: eyes.0, rightEye: eyes.1, leftEyeConfidence: left, rightEyeConfidence: right)
      ).showsFace
    }
    #expect(shows(0.78, 0.62))
    #expect(shows(0.5, 0.5))
    // 어깨 너머로 돌아보는 뒷모습은 한쪽 눈이 흐리다.
    #expect(!shows(0.51, 0.38))
    #expect(!DetectedPerson(joints: [:], face: FacePoints(leftEye: eyes.0)).showsFace)
    #expect(!DetectedPerson(joints: [:], face: FacePoints(leftEar: eyes.0)).showsFace)
  }

  @Test func 얼굴이_보이는_사람은_뒤쪽_방향으로_맞추지_않는다() throws {
    let back = person(.walk, direction: 160)
    let free = try #require(motionMatches(back, aspect: aspect).first)
    #expect(ViewDirection(degrees: free.direction).isAway)
    for match in motionMatches(back, aspect: aspect, showsFace: true) {
      #expect(!ViewDirection(degrees: match.direction).isAway)
    }
    // 카드도 같은 규칙으로 맞추고, 못 찾은 관절도 앞쪽 방향에서 본 자리로 채운다.
    let face = FacePoints(leftEye: back[.nose], rightEye: back[.nose])
    let figures = PictureFigures(people: [DetectedPerson(joints: back, face: face)], aspect: aspect)
    let figure = try #require(figures.figures.first)
    #expect(figures.people[0].showsFace == true)
    #expect(!ViewDirection(degrees: figure.direction).isAway)
    var armless = back
    armless[.leftElbow] = nil
    armless[.leftWrist] = nil
    let reading = PoseReading(detected: armless, aspect: aspect, showsFace: true)
    let match = try #require(reading.motionMatch())
    #expect(!ViewDirection(degrees: match.direction).isAway)
  }

  // MARK: 앉은 사람

  /// 옆에서 본 의자에 앉은 사람: 선 사람의 허벅지를 앞으로 눕히고 정강이를 아래로 내린다(무릎 약 90°).
  func seated(direction: Double = 90) -> [PoseJoint: CGPoint] {
    var joints = person(.attention, direction: direction)
    let thigh = 0.11
    for (hip, knee, ankle) in [
      (PoseJoint.leftHip, PoseJoint.leftKnee, PoseJoint.leftAnkle),
      (.rightHip, .rightKnee, .rightAnkle),
    ] {
      let h = joints[hip]!
      joints[knee] = CGPoint(x: h.x + thigh / aspect, y: h.y + 0.01)
      joints[ankle] = CGPoint(x: h.x + thigh / aspect, y: h.y + 0.01 + thigh)
    }
    return joints
  }

  @Test func 다리가_굽은_사람을_곧은_다리의_포즈와_견주면_다리가_굽었다고_단다() throws {
    let matches = motionMatches(seated(), aspect: aspect)
    let attention = try #require(matches.first { $0.motion == .attention })
    #expect(attention.legsBent && attention.isOther)
    // 앉는 포즈는 다리도 굽어 있어 달지 않는다.
    let sit = try #require(matches.first { $0.motion == .sit })
    #expect(!sit.legsBent)
  }

  @Test func 선_사람은_다리가_굽었다고_달지_않는다() throws {
    for (motion, direction) in [
      (Motion.attention, 0.0), (.stand, 60), (.handsOnHips, 30), (.walk, 90),
    ] {
      let match = try #require(
        motionMatches(person(motion, direction: direction), aspect: aspect).first)
      #expect(match.motion == motion && !match.legsBent && !match.isOther)
    }
  }

  @Test func 다리가_굽은_사람의_카드는_서기_포즈로_부르지_않는다() throws {
    let figure = try #require(DrawnFigure(reading: PoseReading(detected: seated(), aspect: aspect)))
    #expect(figure.isOther || [Motion.sit, .hugKnees, .squat, .despair].contains(figure.motion))
    var bent = DrawnFigure(
      joints: seated(), box: .zero, motion: .attention, direction: 90, distance: 0.01,
      legsBent: true)
    #expect(bent.isOther && bent.group == .other)
    #expect(
      DrawnPoseFilter.other.includes(bent) && !DrawnPoseFilter.motion(.attention).includes(bent))
    // 옛 읽기(표시 없음)는 차이로만 가른다.
    bent.legsBent = nil
    #expect(!bent.isOther)
  }

  // MARK: 합쳐진 뼈대

  @Test func 다른_사람과_어깨_자리를_나눠_가진_뼈대는_카드로_만들지_않는다() {
    let left = person(.attention, direction: 0, x: 0.3, height: 0.4)
    let right = person(.attention, direction: 0, x: 0.7, height: 0.4)
    #expect(PictureFigures(detected: [left, right], aspect: aspect).people.count == 2)
    // 두 사람 사이에 걸친 뼈대: 왼쪽 어깨가 오른쪽 사람의 오른쪽 어깨 자리에 있다.
    var straddling = person(.attention, direction: 0, x: 0.55, height: 0.4)
    straddling[.leftShoulder] = right[.rightShoulder]
    let people = [left, right, straddling]
    #expect(straddlesTwoPeople(2, in: people, aspect: aspect))
    #expect(!straddlesTwoPeople(0, in: people, aspect: aspect))
    let figures = PictureFigures(detected: people, aspect: aspect)
    // 한 관절을 두 뼈대가 나눠 가지면 어느 쪽이 맞는지 가릴 수 없어 둘 다 뺀다.
    #expect(figures.people.map(\.detected) == [left])
  }

  @Test func 손을_잡은_두_사람은_그대로_둔다() {
    let left = person(.attention, direction: 0, x: 0.4, height: 0.4)
    var right = person(.attention, direction: 0, x: 0.6, height: 0.4)
    right[.rightWrist] = left[.leftWrist]
    #expect(PictureFigures(detected: [left, right], aspect: aspect).people.count == 2)
  }

  // MARK: 카드의 등신

  @Test func 카드의_등신은_손으로_잰_값만이다() throws {
    var reading = PoseReading(detected: person(.attention, direction: 0), aspect: aspect)
    #expect(reading.heads != nil)
    #expect(reading.measuredHeads == nil)
    reading.marks[.sole] = CGPoint(x: reading.marks[.sole]!.x, y: reading.marks[.sole]!.y + 0.02)
    let measured = try #require(reading.measuredHeads)
    #expect(abs(measured - reading.measurement!.heads) < 1e-9)
  }

  // MARK: 다시 읽기

  @Test func 버전_4_전에_저장한_읽기도_연다() throws {
    var figures = PictureFigures(detected: [person(.walk, direction: 30)], aspect: aspect)
    var pose = figures.people[0]
    pose.joints[.leftWrist] = CGPoint(x: 0.6, y: 0.3)
    figures.update(0, to: pose)
    var json =
      try JSONSerialization.jsonObject(with: JSONEncoder().encode(figures)) as! [String: Any]
    json["version"] = 3
    json["people"] = (json["people"] as! [[String: Any]]).map {
      var p = $0
      p["showsFace"] = nil
      p["version"] = 3
      return p
    }
    json["figures"] = (json["figures"] as! [[String: Any]]).map {
      var f = $0
      f["legsBent"] = nil
      return f
    }
    let old = try JSONDecoder().decode(
      PictureFigures.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(old.version < PictureFigures.currentVersion)
    #expect(old.people[0].showsFace == nil && old.figures[0].legsBent == nil)
    // 다시 읽은 그림에 손으로 고친 관절을 옮겨 온다.
    var reread = PictureFigures(detected: [person(.walk, direction: 30)], aspect: aspect)
    reread.adopt(outdated: old)
    #expect(reread.people[0].joints[.leftWrist] == CGPoint(x: 0.6, y: 0.3))
    #expect(reread.people[0].showsFace == false)
  }
}
