import CoreGraphics
import FolioCore
import Foundation
import Vision

/// 참고 그림 한 장을 읽는다(명세 6단계 「읽기」): 종류가 없으면 자동으로 나누고, 그 종류의 카드에 필요한 것만 읽는다 —
/// 캐릭터는 사람들, 세계관은 구도, 스토리는 둘 다. iPad 안에서 Vision과 FolioCore 계산으로만 읽는다(외부 서비스 없음).
nonisolated enum ReferenceReader {
  /// 이보다 믿음이 낮은 관절은 버린다(못 찾은 관절은 인물 읽기가 기본 자세로 채운다).
  static let minimumConfidence: Float = 0.3

  struct Result: Sendable {
    var kind: ReferenceKind
    /// 새로 읽은 것만 있다(이미 있던 것은 nil).
    var figures: PictureFigures?
    var reading: CompositionReading?
  }

  /// `kind`가 nil이면 사람과 그림 분류로 나눈다. 사람은 나눌 때 어차피 읽으므로 종류와 상관없이 함께 돌려준다.
  static func read(
    imageAt url: URL, kind: ReferenceKind?, hasFigures: Bool, hasReading: Bool
  ) -> Result? {
    // 구도 읽기와 같은 크기로 줄여 읽는다 — 시험한 그대로 읽히게.
    guard let image = ReferenceImageIO.image(url: url, maxPixel: CompositionReader.analysisSide)
    else { return nil }
    let aspect = Double(image.width) / Double(max(image.height, 1))
    let needsPeople =
      kind == nil || (!hasFigures && (kind == .character || kind == .story))
    var people: [[PoseJoint: CGPoint]] = []
    var labels: [String: Double] = [:]
    if needsPeople {
      let pose = VNDetectHumanBodyPoseRequest()
      let classify = VNClassifyImageRequest()
      let requests: [VNRequest] = kind == nil ? [pose, classify] : [pose]
      let handler = VNImageRequestHandler(cgImage: image, options: [:])
      // 하나가 실패해도(시뮬레이터에서 분류가 안 될 수 있다) 나머지로 읽는다.
      for request in requests { try? handler.perform([request]) }
      people = (pose.results ?? []).map(joints)
      for observation in classify.results ?? [] {
        labels[observation.identifier] = Double(observation.confidence)
      }
    }
    let sorted = kind ?? sortedKind(people: people, aspect: aspect, labels: labels)
    let figures = needsPeople ? PictureFigures(detected: people, aspect: aspect) : nil
    let reading =
      !hasReading && (sorted == .world || sorted == .story)
      ? CompositionReader.read(image) : nil
    return Result(kind: sorted, figures: figures, reading: reading)
  }

  /// Vision 관절 이름은 그림 속 사람 몸 기준의 왼쪽·오른쪽이라 우리 관절(마네킹의 왼쪽 = 캐릭터의 왼쪽)과 같다.
  private static let names: [(VNHumanBodyPoseObservation.JointName, PoseJoint)] = [
    (.nose, .nose), (.neck, .neck),
    (.leftShoulder, .leftShoulder), (.rightShoulder, .rightShoulder),
    (.leftElbow, .leftElbow), (.rightElbow, .rightElbow),
    (.leftWrist, .leftWrist), (.rightWrist, .rightWrist),
    (.root, .root), (.leftHip, .leftHip), (.rightHip, .rightHip),
    (.leftKnee, .leftKnee), (.rightKnee, .rightKnee),
    (.leftAnkle, .leftAnkle), (.rightAnkle, .rightAnkle),
  ]

  /// Vision 좌표(아래가 0, 비율)를 그림 비율(위가 0)로 바꾼다.
  private static func joints(of observation: VNHumanBodyPoseObservation) -> [PoseJoint: CGPoint] {
    guard let points = try? observation.recognizedPoints(.all) else { return [:] }
    var result: [PoseJoint: CGPoint] = [:]
    for (name, joint) in names {
      guard let p = points[name], p.confidence >= minimumConfidence else { continue }
      result[joint] = CGPoint(x: p.location.x, y: 1 - p.location.y)
    }
    return result
  }
}
