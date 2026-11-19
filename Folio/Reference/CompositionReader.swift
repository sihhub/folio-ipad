import CoreGraphics
import CoreVideo
import FolioCore
import Foundation
import ImageIO
import Vision

/// 참고 그림의 구도를 읽는다(명세 6단계 「구도 읽기」). iPad 안에서 Vision으로만 찾고(외부 서비스 없음),
/// 찾은 선분·점을 우리 가이드 말로 바꾸는 계산은 FolioCore(`readComposition`)가 한다.
nonisolated enum CompositionReader {
  /// 읽을 때 줄이는 긴 변(px). 구도는 큰 형태로 읽으므로 이 정도면 충분하고, 윤곽 찾기가 빨라진다.
  static let analysisSide = 1024
  /// 이보다 짧은 직선(긴 변에 대한 비율)은 버린다 — 곡선을 다각형으로 펴면 짧은 조각이 많이 생긴다.
  static let minimumSegment = 0.03
  /// 소실점 찾기에 넘기는 선분 수(긴 것부터).
  static let maximumSegments = 200

  static func read(imageAt url: URL) -> CompositionReading? {
    guard let image = ReferenceImageIO.image(url: url, maxPixel: analysisSide) else { return nil }
    return read(image)
  }

  static func read(_ image: CGImage) -> CompositionReading {
    let size = CGSize(width: image.width, height: image.height)
    let contours = VNDetectContoursRequest()
    contours.contrastAdjustment = 2
    contours.maximumImageDimension = analysisSide
    let horizon = VNDetectHorizonRequest()
    let saliency = VNGenerateAttentionBasedSaliencyImageRequest()
    let handler = VNImageRequestHandler(cgImage: image, options: [:])
    // 하나가 실패해도(시뮬레이터 등에서 돌출 영역이 안 될 수 있다) 나머지로 읽는다.
    for request in [contours, horizon, saliency] as [VNRequest] {
      try? handler.perform([request])
    }
    let segments = lineSegments(contours.results?.first, size: size)
    // Vision 지평선 각도는 오른쪽이 올라가면 음수다(맥에서 돌린 사진으로 확인). 우리 기울기(시계 방향 +)와 부호가 같다.
    let visionTilt = horizon.results?.first.map { Double($0.angle) * 180 / .pi }
    var subject: CGPoint?
    var box: CGRect?
    if let observation = saliency.results?.first {
      subject = salientPoint(observation.pixelBuffer)
      box = salientBox(observation.salientObjects ?? [])
      if subject == nil, let box { subject = CGPoint(x: box.midX, y: box.midY) }
    }
    return readComposition(
      CompositionEvidence(
        size: size, segments: segments, visionTilt: visionTilt, subject: subject, salientBox: box))
  }

  /// 윤곽을 다각형으로 펴서 곧은 변만 선분으로 쓴다. Vision 좌표(아래가 0, 비율)를 그림 px(위가 0)로 바꾼다.
  static func lineSegments(_ observation: VNContoursObservation?, size: CGSize) -> [LineSegment] {
    guard let observation else { return [] }
    let minimum = minimumSegment * max(size.width, size.height)
    var segments: [LineSegment] = []
    for i in 0..<observation.contourCount {
      guard let contour = try? observation.contour(at: i),
        let polygon = try? contour.polygonApproximation(epsilon: 0.003)
      else { continue }
      let points = polygon.normalizedPoints.map {
        CGPoint(x: Double($0.x) * size.width, y: (1 - Double($0.y)) * size.height)
      }
      guard points.count >= 2 else { continue }
      for k in 0..<points.count {
        let (a, b) = (points[k], points[(k + 1) % points.count])
        guard k + 1 < points.count || points.count > 2 else { continue }
        let segment = LineSegment(a, b)
        if segment.length >= minimum, !onBorder(segment, size: size) { segments.append(segment) }
      }
    }
    return Array(segments.sorted { $0.length > $1.length }.prefix(maximumSegments))
  }

  /// 그림 테두리를 따라가는 변(배경 전체를 감싼 윤곽)은 그림 속 선이 아니다.
  private static func onBorder(_ s: LineSegment, size: CGSize) -> Bool {
    let m = 2.0
    let (w, h) = (size.width, size.height)
    return (s.a.x < m && s.b.x < m) || (s.a.x > w - m && s.b.x > w - m)
      || (s.a.y < m && s.b.y < m) || (s.a.y > h - m && s.b.y > h - m)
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
