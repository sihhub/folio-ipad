import CoreGraphics
import FolioCore
import Foundation
import ImageIO

/// 갤러리 카드의 썸네일 PNG를 만든다(명세 「서재와 책」). 저장하는 actor에서 부르므로 메인 스레드에 묶지 않는다.
nonisolated enum Thumbnailer {
  /// 보이는 그림 레이어를 합쳐 줄인 캔버스 전체(미리 곱한 RGBA). 설정화·물건 설정은 `Thumbnail.sheetScale`, 나머지는
  /// `Thumbnail.frameScale` 배율이다.
  struct Drawing: Sendable {
    var rgba: [UInt8]
    var width: Int
    var height: Int
  }

  /// 그림이 없을 때 옅게 깔 가이드.
  enum Guide: Sendable {
    case sheet(ProportionSet)
    case scene(SceneSettings, ProportionSet)
    /// 따라 그리기 장면(명세 9단계): 구도선만.
    case tracingScene(SceneSettings)
    case world(WorldDocument)
    case design(DesignDocument)
    /// 모작 문서(명세 11단계): 가이드 대신 원본 파일을 옅게 보인다. 원본을 찾지 못했으면 빈 종이다.
    case study(StudyDocument, original: URL?)

    /// 설정화 칸으로 나뉜 캔버스인지 — 그린 칸만 담는다. 물건 설정의 3면도 칸은 설정화 칸과 같은 자리다.
    var isSheet: Bool {
      switch self {
      case .sheet, .design: true
      case .scene, .tracingScene, .world, .study: false
      }
    }

    var canvasSize: (width: Int, height: Int) {
      switch self {
      case .sheet, .design: (Format.canvasWidth, Format.canvasHeight)
      case .scene(let settings, _), .tracingScene(let settings): settings.aspect.canvasSize
      case .world(let world): world.canvasSize
      case .study(let study, _): study.canvasSize
      }
    }

    /// 그림을 줄여 그릴 배율.
    var scale: Double {
      let (w, h) = canvasSize
      return isSheet ? Thumbnail.sheetScale : Thumbnail.frameScale(width: w, height: h)
    }
  }

  struct Input: Sendable {
    var drawing: Drawing?
    var guide: Guide
  }

  static func png(_ input: Input) -> Data? {
    let guide = input.guide
    let (cw, ch) = guide.canvasSize
    if let drawing = input.drawing, !Thumbnail.isBlank(drawing.rgba) {
      let toSmall = Double(drawing.width) / Double(cw)
      if guide.isSheet {
        let painted = Thumbnail.paintedPanels(
          rgba: drawing.rgba, width: drawing.width, height: drawing.height)
        let rect = Thumbnail.sheetRect(painted: painted)
        return encode(
          drawing.rgba, drawing.width, drawing.height, crop: scaled(rect, toSmall),
          size: Thumbnail.fittedSize(width: rect.width, height: rect.height), opacity: 1)
      }
      return encode(
        drawing.rgba, drawing.width, drawing.height, crop: nil,
        size: Thumbnail.fittedSize(width: Double(cw), height: Double(ch)), opacity: 1)
    }
    let scale = guide.scale
    let image: (rgba: [UInt8], width: Int, height: Int)
    switch guide {
    case .sheet(let proportions):
      image = GuideImage.render(proportions: proportions, scale: scale)
      let rect = Thumbnail.sheetRect(painted: [])
      return encode(
        image.rgba, image.width, image.height, crop: scaled(rect, scale),
        size: Thumbnail.fittedSize(width: rect.width, height: rect.height),
        opacity: Thumbnail.guideOpacity)
    case .tracingScene(let settings):
      image = SceneGuideImage.render(tracingSceneGuide(settings), scale: scale)
    case .scene(let settings, let proportions):
      var guideImage = SceneGuideImage.render(
        sceneGuide(settings, proportions: proportions), scale: scale)
      ReferenceGuideImage.overlay(
        settings.reference, canvas: settings.aspect.canvasSize, on: &guideImage)
      image = guideImage
    case .world(let world):
      var guideImage = WorldGuideImage.render(world, scale: scale)
      PerspectiveGridImage.overlay(
        world.resolvedPerspective, canvas: world.canvasSize, on: &guideImage)
      ReferenceGuideImage.overlay(world.reference, canvas: world.canvasSize, on: &guideImage)
      image = guideImage
    case .design(let design):
      image = DesignGuideImage.render(design, scale: scale)
      let rect = Thumbnail.sheetRect(painted: [])
      return encode(
        image.rgba, image.width, image.height, crop: scaled(rect, scale),
        size: Thumbnail.fittedSize(width: rect.width, height: rect.height),
        opacity: Thumbnail.guideOpacity)
    case .study(_, let original):
      let size = Thumbnail.fittedSize(width: Double(cw), height: Double(ch))
      image = studyOriginal(original, size: size)
    }
    return encode(
      image.rgba, image.width, image.height, crop: nil,
      size: Thumbnail.fittedSize(width: Double(cw), height: Double(ch)),
      opacity: Thumbnail.guideOpacity)
  }

  /// 원본을 썸네일 크기로 줄여 캔버스 자리에 늘려 깐 것(캔버스가 원본 비율이라 늘려도 모양이 같다). 읽지 못하면 비어 있다.
  private static func studyOriginal(_ url: URL?, size: (width: Int, height: Int)) -> (
    rgba: [UInt8], width: Int, height: Int
  ) {
    let (w, h) = size
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    guard let url, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: max(w, h),
        ] as CFDictionary)
    else { return (bytes, w, h) }
    bytes.withUnsafeMutableBytes { buffer in
      guard
        let ctx = CGContext(
          data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return }
      ctx.interpolationQuality = .high
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    return (bytes, w, h)
  }

  private static func scaled(_ rect: CGRect, _ s: Double) -> CGRect {
    CGRect(x: rect.minX * s, y: rect.minY * s, width: rect.width * s, height: rect.height * s)
      .integral
  }

  private static func encode(
    _ rgba: [UInt8], _ width: Int, _ height: Int, crop: CGRect?, size: (width: Int, height: Int),
    opacity: Double
  ) -> Data? {
    let out = Thumbnail.compose(
      rgba, width: width, height: height, crop: crop, opacity: opacity, into: size)
    return PNG.encode(rgba: out, width: size.width, height: size.height)
  }

  /// 저장된 레이어 PNG를 줄여 합친다 — 썸네일이 생기기 전에 저장한 문서를 갤러리에 처음 보일 때 한 번 쓴다.
  /// 화면 엔진(Metal)과 같은 순서·불투명도로 합친다.
  static func drawing(layers: [LayerInfo], in base: URL, guide: Guide) -> Drawing {
    let (cw, ch) = guide.canvasSize
    let scale = guide.scale
    let (w, h) = (Int((Double(cw) * scale).rounded()), Int((Double(ch) * scale).rounded()))
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    bytes.withUnsafeMutableBytes { buffer in
      guard
        let ctx = CGContext(
          data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return }
      ctx.interpolationQuality = .high
      for layer in layers where layer.isVisible {
        let url = base.appending(path: "layers/\(layer.id.uuidString).png")
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(
            source, 0,
            [
              kCGImageSourceCreateThumbnailFromImageAlways: true,
              kCGImageSourceThumbnailMaxPixelSize: max(w, h),
            ] as CFDictionary)
        else { continue }
        ctx.setAlpha(layer.opacity)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
      }
    }
    return Drawing(rgba: bytes, width: w, height: h)
  }
}
