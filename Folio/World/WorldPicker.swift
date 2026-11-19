import CoreGraphics
import FolioCore
import SwiftUI
import UIKit

/// 「새로 만들기 › 세계관」 창의 기본 세계 고르기(명세 5단계 「기본 세계」). 세계마다 대표 구도(첫 추천 구도)의 선을
/// 작은 그림으로 보인다.
struct WorldPicker: View {
  @Binding var selection: String
  @State private var previews: [String: UIImage] = WorldPreviews.cached

  private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("기본 세계").font(.subheadline).foregroundStyle(Theme.secondaryText)
      LazyVGrid(columns: columns, spacing: 10) {
        ForEach(World.builtIn) { world in card(world) }
      }
      Text(Self.blocks[selection] ?? "")
        .font(.caption).foregroundStyle(Theme.tertiaryText)
        .lineLimit(2)
    }
    .task {
      for world in World.builtIn where previews[world.id] == nil {
        previews[world.id] = await WorldPreviews.image(for: world)
      }
    }
  }

  private func card(_ world: World) -> some View {
    let selected = selection == world.id
    return Button {
      selection = world.id
    } label: {
      VStack(spacing: 6) {
        Color.clear
          .aspectRatio(16 / 9, contentMode: .fit)
          .overlay {
            if let image = previews[world.id] {
              Image(uiImage: image).resizable().scaledToFill()
            } else {
              Color(white: 0.94)
            }
          }
          .clipShape(RoundedRectangle(cornerRadius: 6))
          .overlay(
            RoundedRectangle(cornerRadius: 6).strokeBorder(
              selected ? Color.white : Theme.hairline, lineWidth: selected ? 2 : 1))
        Text(world.name).font(.caption)
          .foregroundStyle(selected ? Theme.text : Theme.secondaryText)
          .lineLimit(1)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("기본 세계 \(world.name)")
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  /// 세계마다 들어 있는 덩어리(명세 「기본 세계」 표).
  static let blocks: [String: String] = [
    "mountainTemple": "긴 돌계단, 여러 층 탑, 석등, 겹겹의 산",
    "alley": "양옆 건물, 간판 자리, 바닥",
    "corridor": "긴 복도, 문, 기둥, 천장 조명 자리",
    "plaza": "넓은 광장, 높은 건물 몇 채",
    "forestPath": "나무(줄기·덩어리), 구불어진 길",
    "coastCliff": "절벽, 바다 수평선, 바위",
    "empty": "바닥 격자만",
  ]
}

/// 기본 세계의 대표 구도 그림. 한 번 그리면 앱이 켜져 있는 동안 둔다. 색연필 래스터는 3840 px 캔버스에 맞춘 굵기라
/// 작은 그림에서는 선이 1 px보다 가늘어져 사라지므로, 선 가이드의 획을 1 px 선으로 바로 긋는다.
enum WorldPreviews {
  static let size = CGSize(width: 320, height: 180)
  private(set) static var cached: [String: UIImage] = [:]

  static func image(for world: World) async -> UIImage? {
    if let image = cached[world.id] { return image }
    let camera = world.shots.first?.camera ?? world.start
    let size = size
    let guide = await Task.detached(priority: .userInitiated) {
      worldGuide(world, camera: camera, canvasSize: size)
    }.value
    guard let image = draw(guide) else { return nil }
    cached[world.id] = image
    return image
  }

  private static func draw(_ guide: WorldGuide) -> UIImage? {
    let scale: CGFloat = 2
    let (w, h) = (Int(size.width * scale), Int(size.height * scale))
    guard
      let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    let paper = WorldRenderer.paper
    ctx.setFillColor(
      CGColor(
        srgbRed: CGFloat(paper.x), green: CGFloat(paper.y), blue: CGFloat(paper.z), alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    // 획 좌표는 위가 0이라 뒤집어 맞춘다.
    ctx.translateBy(x: 0, y: CGFloat(h))
    ctx.scaleBy(x: scale, y: -scale)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    let ink = WorldGuideRaster.color
    for stroke in guide.strokes where stroke.points.count >= 2 {
      let (width, alpha): (CGFloat, Double) =
        switch stroke.kind {
        case .outline, .contact: (1.1, 0.95)
        case .edge: (0.8, 0.8)
        case .valley: (0.6, 0.6)
        case .horizon: (0.8, 0.7)
        case .grid: (0.5, 0.55)
        case .perspective: (0.5, 0.3)
        }
      let strength = stroke.strengths.reduce(0, +) / Double(stroke.strengths.count)
      let floor = stroke.kind == .grid ? 0 : 0.3
      ctx.setStrokeColor(
        CGColor(
          srgbRed: ink.r, green: ink.g, blue: ink.b,
          alpha: alpha * (floor + (1 - floor) * strength)))
      ctx.setLineWidth(width)
      ctx.addLines(between: stroke.points)
      ctx.strokePath()
    }
    return ctx.makeImage().map { UIImage(cgImage: $0, scale: scale, orientation: .up) }
  }
}
