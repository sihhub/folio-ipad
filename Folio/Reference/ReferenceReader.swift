import CoreGraphics
import FolioCore
import Foundation
import Vision

/// 탭을 모르는 참고 그림 한 장을 나눈다(명세 6단계 「담기」의 자동으로 나누기) — 앱이 그림에서 사람·장소를 찾는 것은 이때뿐이다.
/// iPad 안에서 Vision과 FolioCore 계산으로만 읽는다(외부 서비스 없음). 읽은 사람·장소는 저장하지 않는다.
nonisolated enum ReferenceReader {
  /// 이보다 믿음이 낮은 관절은 버린다.
  static let minimumConfidence: Float = 0.3
  /// 이 크기로 줄여 읽는다 — 나누는 규칙을 맞춘 그림과 같은 크기.
  static let analysisSide = 1024

  /// 사람 자세와 그림 분류로 캐릭터·미술·장면 가운데 하나. 그림을 열지 못하면 nil.
  static func sort(imageAt url: URL) -> ReferenceKind? {
    guard let image = ReferenceImageIO.image(url: url, maxPixel: analysisSide) else { return nil }
    let aspect = Double(image.width) / Double(max(image.height, 1))
    let pose = VNDetectHumanBodyPoseRequest()
    let classify = VNClassifyImageRequest()
    let handler = VNImageRequestHandler(cgImage: image, options: [:])
    // 하나가 실패해도(시뮬레이터에서 분류가 안 될 수 있다) 나머지로 나눈다.
    for request in [pose, classify] as [VNRequest] { try? handler.perform([request]) }
    let people = (pose.results ?? simulatorVision(VNHumanBodyPoseObservation.self, for: url) ?? [])
      .map(person)
    var labels: [String: Double] = [:]
    for observation in classify.results
      ?? simulatorVision(VNClassificationObservation.self, for: url) ?? []
    {
      labels[observation.identifier] = Double(observation.confidence)
    }
    return sortedKind(
      people: people.map { $0.readJoints(aspect: aspect) }, aspect: aspect, labels: labels)
  }

  /// Vision 관절 이름은 그림 속 사람 몸 기준의 왼쪽·오른쪽이라 우리 관절과 같다.
  private static let names: [(VNHumanBodyPoseObservation.JointName, PoseJoint)] = [
    (.nose, .nose), (.neck, .neck),
    (.leftShoulder, .leftShoulder), (.rightShoulder, .rightShoulder),
    (.leftElbow, .leftElbow), (.rightElbow, .rightElbow),
    (.leftWrist, .leftWrist), (.rightWrist, .rightWrist),
    (.root, .root), (.leftHip, .leftHip), (.rightHip, .rightHip),
    (.leftKnee, .leftKnee), (.rightKnee, .rightKnee),
    (.leftAnkle, .leftAnkle), (.rightAnkle, .rightAnkle),
  ]

  /// 관절과 얼굴 점(눈·귀). 얼굴 점은 코를 못 찾은 뒷모습에서 머리 자리를 잡는다.
  /// Vision 좌표(아래가 0, 비율)를 그림 비율(위가 0)로 바꾼다.
  private static func person(of observation: VNHumanBodyPoseObservation) -> DetectedPerson {
    guard let points = try? observation.recognizedPoints(.all) else {
      return DetectedPerson(joints: [:])
    }
    func point(_ name: VNHumanBodyPoseObservation.JointName) -> CGPoint? {
      guard let p = points[name], p.confidence >= minimumConfidence else { return nil }
      return CGPoint(x: p.location.x, y: 1 - p.location.y)
    }
    var joints: [PoseJoint: CGPoint] = [:]
    for (name, joint) in names { joints[joint] = point(name) }
    let face = FacePoints(
      leftEye: point(.leftEye), rightEye: point(.rightEye), leftEar: point(.leftEar),
      rightEar: point(.rightEar))
    return DetectedPerson(joints: joints, face: face)
  }
}
