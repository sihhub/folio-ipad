// 시뮬레이터는 Vision 모델 일부(사람 뼈대 등)를 돌리지 못한다. 그래서 Mac에서 앱과 같은 요청을 같은 크기로 돌려, 결과를
// VNObservation 그대로 그림 바이트의 SHA-256 이름으로 저장한다. Debug 앱은 시뮬레이터에서 요청이 실패하면 이것을 쓴다
// (`Folio/Reference/SimulatorVision.swift`). `scripts/sim-shots.sh setup`이 부른다.
//
// 쓰는 법: xcrun swift scripts/sim-vision.swift <그림 폴더> <저장 폴더> [긴 변 px]
// 긴 변은 앱이 읽을 때 줄이는 크기(FolioCore `compositionAnalysisSide`)와 같아야 한다.
import CryptoKit
import Foundation
import ImageIO
import Vision

let args = CommandLine.arguments
guard args.count >= 3 else {
  FileHandle.standardError.write("쓰는 법: sim-vision.swift <그림 폴더> <저장 폴더> [긴 변 px]\n".data(using: .utf8)!)
  exit(64)
}
let input = URL(fileURLWithPath: args[1], isDirectory: true)
let output = URL(fileURLWithPath: args[2], isDirectory: true)
let maxPixel = args.count > 3 ? Int(args[3]) ?? 1024 : 1024
// 장소 표지는 믿음 0.3 이상만 쓰므로, 아주 낮은 것은 버려 파일을 줄인다.
let minimumLabelConfidence: Float = 0.01

try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
// 탭 폴더(「미술」 등)와 그 안의 하위 폴더에 든 그림도 앱이 담으므로 함께 읽는다.
let files = (FileManager.default.enumerator(atPath: input.path)?.allObjects as? [String] ?? [])
  .filter { !($0 as NSString).lastPathComponent.hasPrefix(".") }
  .sorted()

var written = 0
for name in files {
  let url = input.appendingPathComponent(name)
  guard let data = try? Data(contentsOf: url),
    let source = CGImageSourceCreateWithData(data as CFData, nil)
  else { continue }
  // `ReferenceImageIO.image(_:maxPixel:)`와 같은 줄이기.
  let options: [CFString: Any] = [
    kCGImageSourceCreateThumbnailFromImageAlways: true,
    kCGImageSourceCreateThumbnailWithTransform: true,
    kCGImageSourceThumbnailMaxPixelSize: maxPixel,
    kCGImageSourceShouldCacheImmediately: true,
  ]
  guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
    continue
  }
  let pose = VNDetectHumanBodyPoseRequest()
  let classify = VNClassifyImageRequest()
  let horizon = VNDetectHorizonRequest()
  let saliency = VNGenerateAttentionBasedSaliencyImageRequest()
  let handler = VNImageRequestHandler(cgImage: image, options: [:])
  for request in [pose, classify, horizon, saliency] as [VNRequest] {
    try? handler.perform([request])
  }
  var entry: [String: [VNObservation]] = [:]
  entry["VNHumanBodyPoseObservation"] = pose.results
  entry["VNClassificationObservation"] = classify.results?.filter {
    $0.confidence >= minimumLabelConfidence
  }
  entry["VNHorizonObservation"] = horizon.results
  entry["VNSaliencyImageObservation"] = saliency.results
  let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  let archived = try NSKeyedArchiver.archivedData(
    withRootObject: entry as NSDictionary, requiringSecureCoding: true)
  try archived.write(to: output.appendingPathComponent("\(hash).vision"), options: .atomic)
  written += 1
}
print("Vision 결과 \(written)장: \(output.path)")
