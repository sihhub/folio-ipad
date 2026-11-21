import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

@Suite("그리기 도우미(영역 · 좌우 대칭 · 옮기기)")
struct DrawingHelpersTests {
  // MARK: 영역 안에만 칠하기

  @Test func 칠할_영역은_안쪽이_다_차고_가장자리_두_픽셀만_부드럽다() throws {
    let square = Lasso(points: [
      CGPoint(x: 10, y: 10), CGPoint(x: 30, y: 10), CGPoint(x: 30, y: 30), CGPoint(x: 10, y: 30),
    ])
    let mask = try #require(square.regionMask(canvasWidth: 64, canvasHeight: 64))
    #expect(mask == square.eraseMask(canvasWidth: 64, canvasHeight: 64, side: .inside))
    // 가운데 줄(y 20)을 가로로 읽는다: 왼쪽 변(x 10) 둘레의 두 픽셀만 0과 255 사이다.
    let row = (0..<40).map { Int(mask.value(x: $0, y: 20)) }
    #expect(row[7] == 0 && row[8] == 0)
    #expect(row[9] > 0 && row[9] < 128)
    #expect(row[10] > 128 && row[10] < 255)
    #expect(row[11] == 255 && row[20] == 255 && row[28] == 255)
    #expect(row[29] > 128 && row[29] < 255)
    #expect(row[30] > 0 && row[30] < 128)
    #expect(row[31] == 0 && row[35] == 0)
    // 마스크 사각형 밖은 칠하지 않는다.
    #expect(mask.value(x: 50, y: 50) == 0)
  }

  @Test func 캔버스_밖에만_두른_영역은_없다() {
    let outside = Lasso(points: [
      CGPoint(x: -50, y: -50), CGPoint(x: -20, y: -50), CGPoint(x: -20, y: -20),
    ])
    #expect(outside.regionMask(canvasWidth: 100, canvasHeight: 100) == nil)
  }

  // MARK: 좌우 대칭

  @Test func 설정화는_획을_시작한_칸의_축을_쓰고_옆_칸은_대칭하지_않는다() {
    #expect(MirrorAxis.panelAxis(startX: 300) == 1200)
    #expect(MirrorAxis.panelAxis(startX: 2100.5) == 1200)
    #expect(MirrorAxis.panelAxis(startX: 4500) == 5040)
    #expect(MirrorAxis.panelAxis(startX: 5999) == 5040)
    #expect(MirrorAxis.panelAxis(startX: 3000) == nil)
    // 선 이름 칸과 캔버스 밖도 대칭하지 않는다.
    #expect(MirrorAxis.panelAxis(startX: 100) == nil)
    #expect(MirrorAxis.panelAxis(startX: -10) == nil)
    #expect(MirrorAxis.panelAxes == [1200, 5040])
  }

  @Test func 메카_소품의_정면_위_칸_축은_그_칸_가운데다() {
    #expect(
      MirrorAxis.panelAxis(startX: Double(DesignView.front.rect.midX))
        == Double(DesignView.front.rect.midX))
    #expect(
      MirrorAxis.panelAxis(startX: Double(DesignView.top.rect.minX) + 10)
        == Double(DesignView.top.rect.midX))
    #expect(MirrorAxis.panelAxis(startX: Double(DesignView.side.rect.midX)) == nil)
  }

  @Test func 미술과_장면의_축은_저장한_값이고_없던_문서는_가운데다() {
    #expect(MirrorAxis.freeAxis(saved: nil, canvasWidth: 3840) == 1920)
    #expect(MirrorAxis.freeAxis(saved: 1000.25, canvasWidth: 3840) == 1000.25)
    #expect(MirrorAxis.freeAxis(saved: -40, canvasWidth: 3840) == 0)
    #expect(MirrorAxis.freeAxis(saved: 9000, canvasWidth: 3840) == 3840)
    #expect(MirrorAxis.freeAxis(saved: .nan, canvasWidth: 3840) == 1920)
  }

  @Test func 반대쪽_점은_축에_비추고_끝_모양을_뒤집는다() {
    let stamp = Stamp(center: CGPoint(x: 1000.25, y: 80.5), diameter: 12, alpha: 0.4)
    let other = stamp.mirrored(acrossX: 1200)
    #expect(other.center == CGPoint(x: 1399.75, y: 80.5))
    #expect(other.diameter == 12 && other.alpha == 0.4)
    #expect(other.flipped)
    #expect(other.mirrored(acrossX: 1200) == stamp)
    #expect(
      CGRect(x: 100, y: 10, width: 50, height: 20).mirrored(acrossX: 200)
        == CGRect(x: 250, y: 10, width: 50, height: 20))
  }

  @Test func 떨어진_두_획은_사각형을_따로_두고_겹치면_합친다() {
    let far = mirroredRegions(CGRect(x: 300, y: 100, width: 100, height: 50), axis: 1200)
    #expect(
      far == [
        CGRect(x: 300, y: 100, width: 100, height: 50),
        CGRect(x: 2000, y: 100, width: 100, height: 50),
      ])
    let crossing = mirroredRegions(CGRect(x: 1150, y: 0, width: 200, height: 40), axis: 1200)
    #expect(crossing == [CGRect(x: 1050, y: 0, width: 300, height: 40)])
    #expect(
      mirroredRegions(CGRect(x: 1, y: 2, width: 3, height: 4), axis: nil) == [
        CGRect(x: 1, y: 2, width: 3, height: 4)
      ])
  }

  @Test func 미술과_장면은_축을_선택_필드로_저장하고_없던_문서는_nil로_읽는다() throws {
    var world = WorldDocument.new(name: "미술 1")
    let old = try JSONEncoder().encode(world)
    #expect(try JSONDecoder().decode(WorldDocument.self, from: old).mirrorX == nil)
    world.mirrorX = 1234.5
    let saved = try JSONEncoder().encode(world)
    #expect(try JSONDecoder().decode(WorldDocument.self, from: saved).mirrorX == 1234.5)

    var scene = SceneDocument.new(name: "장면 1")
    let oldScene = try JSONEncoder().encode(scene)
    #expect(!String(decoding: oldScene, as: UTF8.self).contains("mirrorX"))
    #expect(try JSONDecoder().decode(SceneDocument.self, from: oldScene).mirrorX == nil)
    scene.mirrorX = 700
    let savedScene = try JSONEncoder().encode(scene)
    #expect(try JSONDecoder().decode(SceneDocument.self, from: savedScene).mirrorX == 700)
  }

  // MARK: 골라서 옮기기 · 복제

  @Test func 떼어_낸_그림은_마스크를_곱하고_빈_가장자리를_잘라_낸다() throws {
    // 4×3 마스크 사각형(캔버스 x 10, y 20). 레이어에는 (1,1)·(2,1)만 칠해져 있다.
    var pixels = [UInt8](repeating: 0, count: 4 * 3 * 4)
    func set(_ x: Int, _ y: Int, _ rgba: [UInt8]) {
      for c in 0..<4 { pixels[(y * 4 + x) * 4 + c] = rgba[c] }
    }
    set(1, 1, [200, 100, 50, 255])
    set(2, 1, [100, 40, 0, 200])
    set(3, 2, [90, 90, 90, 255])  // 마스크 밖(0)이라 떼지 않는다.
    var alpha = [UInt8](repeating: 255, count: 12)
    alpha[1 * 4 + 2] = 128
    alpha[2 * 4 + 3] = 0
    let mask = LassoMask(x: 10, y: 20, width: 4, height: 3, alpha: alpha)
    let lifted = try #require(LiftedPixels.cut(pixels, mask: mask))
    #expect(lifted.x == 11 && lifted.y == 21 && lifted.width == 2 && lifted.height == 1)
    #expect(Array(lifted.rgba[0..<4]) == [200, 100, 50, 255])
    // 미리 곱한 값이라 네 값에 똑같이 128/255를 곱한다.
    #expect(Array(lifted.rgba[4..<8]) == [50, 20, 0, 100])
    let start = lifted.startPlacement
    #expect(start.center == CGPoint(x: 12, y: 21.5))
    #expect(start.scale == 1 && start.rotation == 0)
    #expect(
      start.coveredRect(in: CGRect(x: 0, y: 0, width: 100, height: 100))
        == CGRect(x: 11, y: 21, width: 2, height: 1))
  }

  @Test func 칠한_곳이_없으면_떼지_않는다() {
    let mask = LassoMask(x: 0, y: 0, width: 2, height: 2, alpha: [255, 255, 255, 255])
    #expect(LiftedPixels.cut([UInt8](repeating: 0, count: 16), mask: mask) == nil)
    #expect(LiftedPixels.cut([UInt8](repeating: 9, count: 3), mask: mask) == nil)
  }

  @Test func 옮기기만_한_그림은_픽셀에_맞춰_놓는다() {
    var p = PicturePlacement(
      pictureSize: CGSize(width: 31, height: 10), center: CGPoint(x: 100.3, y: 50.6), scale: 1)
    p.flipHorizontally()
    let aligned = p.pixelAligned
    // 왼쪽 위 귀퉁이(가운데 − 크기/2)가 정수 px에 온다.
    #expect(aligned.center == CGPoint(x: 100.5, y: 51))
    let scaled = PicturePlacement(
      pictureSize: CGSize(width: 31, height: 10), center: CGPoint(x: 100.3, y: 50.6), scale: 1.5)
    #expect(scaled.pixelAligned == scaled)
  }

  @Test func 덮는_사각형만_구워도_캔버스_자리가_같다() throws {
    // 2×2 그림(빨강·초록 / 파랑·흰색)을 캔버스 (40, 30)에 배율 1로 놓고, 그 사각형만 한 비트맵에 굽는다.
    let source: [UInt8] = [255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255]
    let image = try #require(
      CGImage(
        width: 2, height: 2, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 8,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: CGDataProvider(data: Data(source) as CFData)!, decode: nil,
        shouldInterpolate: false, intent: .defaultIntent))
    let placement = PicturePlacement(
      pictureSize: CGSize(width: 2, height: 2), center: CGPoint(x: 41, y: 31), scale: 1)
    let rect = placement.coveredRect(in: CGRect(x: 0, y: 0, width: 200, height: 100))
    #expect(rect == CGRect(x: 40, y: 30, width: 2, height: 2))
    var out = [UInt8](repeating: 0, count: 16)
    out.withUnsafeMutableBytes { buffer in
      let ctx = CGContext(
        data: buffer.baseAddress, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 8,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      ctx.interpolationQuality = .none
      ctx.concatenate(placement.bitmapTransform(into: rect))
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: 2, height: 2))
    }
    #expect(out == source)
  }
}
