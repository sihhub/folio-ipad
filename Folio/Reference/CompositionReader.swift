import CoreGraphics
import CoreVideo
import FolioCore
import Foundation
import ImageIO
import Vision

/// 참고 그림의 구도를 읽는다(명세 6단계 「구도 읽기」). iPad 안에서 Vision으로만 찾고(외부 서비스 없음),
/// 찾은 선분·점을 우리 가이드 말로 바꾸는 계산은 FolioCore(`readComposition`)가 한다.
nonisolated enum CompositionReader {
  /// 읽을 때 줄이는 긴 변(px). FolioCore 시험 그림과 같은 크기라 시험한 그대로 읽힌다.
  static let analysisSide = compositionAnalysisSide

  static func read(imageAt url: URL) -> CompositionReading? {
    guard let image = ReferenceImageIO.image(url: url, maxPixel: analysisSide) else { return nil }
    return read(image, source: url)
  }

  /// 직선은 FolioCore의 선분 찾기(LSD식)로 찾는다 — Vision 윤곽을 다각형으로 펴는 방식은 명화에서 건물 선을 거의 못 주웠다.
  /// Vision은 지평선 기울기와 돌출 영역(주인공 자리)에만 쓴다.
  /// `source`는 시뮬레이터에서 실패한 Vision 결과를 Mac에서 읽어 둔 것으로 채울 때만 쓴다(`simulatorVision`).
  static func read(_ image: CGImage, source: URL? = nil) -> CompositionReading {
    let horizon = VNDetectHorizonRequest()
    let saliency = VNGenerateAttentionBasedSaliencyImageRequest()
    let handler = VNImageRequestHandler(cgImage: image, options: [:])
    // 하나가 실패해도(시뮬레이터 등에서 돌출 영역이 안 될 수 있다) 나머지로 읽는다.
    for request in [horizon, saliency] as [VNRequest] {
      try? handler.perform([request])
    }
    // Vision 지평선 각도는 오른쪽이 올라가면 음수다(맥에서 돌린 사진으로 확인). 우리 기울기(시계 방향 +)와 부호가 같다.
    let horizons = horizon.results ?? simulatorVision(VNHorizonObservation.self, for: source)
    let visionTilt = horizons?.first.map { Double($0.angle) * 180 / .pi }
    var subject: CGPoint?
    var box: CGRect?
    if let observation =
      (saliency.results ?? simulatorVision(VNSaliencyImageObservation.self, for: source))?.first
    {
      subject = salientPoint(observation.pixelBuffer)
      box = salientBox(observation.salientObjects ?? [])
      if subject == nil, let box { subject = CGPoint(x: box.midX, y: box.midY) }
    }
    guard let gray = GrayImage(image, maxSide: analysisSide) else {
      return readComposition(
        CompositionEvidence(
          size: CGSize(width: image.width, height: image.height), segments: [],
          visionTilt: visionTilt, subject: subject, salientBox: box))
    }
    return readComposition(gray, visionTilt: visionTilt, subject: subject, salientBox: box)
  }

  /// 돌출 지도(68 × 68 실수, 위 행부터)에서 가장 밝은 곳의 가운데.
  private static func salientPoint(_ buffer: CVPixelBuffer) -> CGPoint? {
    guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent32Float else {
      return nil
    }
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    let (w, h) = (CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer))
    let stride = CVPixelBufferGetBytesPerRow(buffer)
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
    var values = [Float](repeating: 0, count: w * h)
    for y in 0..<h {
      let row = base.advanced(by: y * stride).assumingMemoryBound(to: Float.self)
      for x in 0..<w { values[y * w + x] = row[x] }
    }
    return salientCenter(heatmap: values, width: w, height: h)
  }

  /// 돌출 물체 상자들을 합친 것(그림 비율, 위가 0).
  private static func salientBox(_ objects: [VNRectangleObservation]) -> CGRect? {
    guard let first = objects.first else { return nil }
    let union = objects.dropFirst().reduce(first.boundingBox) { $0.union($1.boundingBox) }
    return CGRect(x: union.minX, y: 1 - union.maxY, width: union.width, height: union.height)
  }
}
