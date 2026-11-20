import CryptoKit
import Foundation
import Vision

/// 시뮬레이터는 Vision 모델 일부를 돌리지 못한다(사람 뼈대는 요청을 세우지 못하고, 그림 분류는 기본 장치에서 실패한다).
/// Debug 시뮬레이터에서만, 요청이 실패하면 Mac에서 같은 요청을 같은 크기로 돌려 둔 결과(`scripts/sim-vision.swift`가
/// `Documents/DemoExport/Vision/<그림 SHA-256>.vision`에 둔다)를 대신 쓴다. 결과를 우리 말로 바꾸는 계산은 그대로 앱이 한다.
/// 기기와 릴리스에서는 늘 nil이다.
nonisolated func simulatorVision<T: VNObservation>(_ type: T.Type, for url: URL?) -> [T]? {
  #if DEBUG && targetEnvironment(simulator)
    guard let url, let data = try? Data(contentsOf: url) else { return nil }
    let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    let file = URL.documentsDirectory.appending(path: "DemoExport/Vision/\(hash).vision")
    guard let archived = try? Data(contentsOf: file),
      let entry = try? NSKeyedUnarchiver.unarchivedObject(
        ofClasses: [
          NSDictionary.self, NSArray.self, NSString.self, VNHumanBodyPoseObservation.self,
          VNClassificationObservation.self, VNHorizonObservation.self,
          VNSaliencyImageObservation.self,
        ], from: archived) as? [String: [VNObservation]]
    else { return nil }
    return entry[NSStringFromClass(T.self)]?.compactMap { $0 as? T }
  #else
    return nil
  #endif
}
