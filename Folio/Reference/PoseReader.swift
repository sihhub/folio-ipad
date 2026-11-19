import CoreGraphics
import FolioCore
import Foundation
import Vision

/// 참고 그림 속 사람의 자세를 찾는다(명세 6단계 「캐릭터 그림 읽기」). iPad 안에서 Vision으로만 찾는다.
/// 사진에서는 잘 되지만 만화 그림에서는 자주 틀리거나 못 찾으므로, 결과는 손으로 고칠 출발점일 뿐이다.
nonisolated enum PoseReader {
  /// 이보다 믿음이 낮은 관절은 버리고 기본 자세로 채운다.
  static let minimumConfidence: Float = 0.3
  /// 이보다 적게 찾으면 사람을 못 찾은 것으로 본다.
  static let minimumJoints = 4

  static func read(imageAt url: URL) -> PoseReading? {
    guard let image = ReferenceImageIO.image(url: url, maxPixel: CompositionReader.analysisSide)
    else { return nil }
    let aspect = Double(image.width) / Double(max(image.height, 1))
    let request = VNDetectHumanBodyPoseRequest()
    try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
    // 여럿이면 가장 크게 찍힌 사람(찾은 관절이 차지한 넓이)을 주인공으로 본다.
    let people = (request.results ?? []).map { joints(of: $0) }
    let best = people.max { area($0, aspect: aspect) < area($1, aspect: aspect) } ?? [:]
    return PoseReading(detected: best.count >= minimumJoints ? best : [:], aspect: aspect)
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

  private static func area(_ joints: [PoseJoint: CGPoint], aspect: Double) -> Double {
    guard joints.count >= 2 else { return 0 }
    let xs = joints.values.map(\.x)
    let ys = joints.values.map(\.y)
    return ((xs.max() ?? 0) - (xs.min() ?? 0)) * aspect * ((ys.max() ?? 0) - (ys.min() ?? 0))
  }
}
