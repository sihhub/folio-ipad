import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

@Suite("따라 그리기(놓기 · 올가미 지우기)")
struct TracingTests {
  private func near(_ a: CGPoint, _ b: CGPoint, _ tolerance: Double = 1e-6) -> Bool {
    abs(a.x - b.x) <= tolerance && abs(a.y - b.y) <= tolerance
  }

  // MARK: 처음 자리

  @Test func 설정화는_정면_칸_안에_다_들어오는_가장_큰_크기로_가운데() {
    let area = PicturePlacement.startArea(
      canvas: CGSize(width: Format.canvasWidth, height: Format.canvasHeight), panelled: true)
    #expect(area == CGRect(x: 240, y: 0, width: 1920, height: 2400))
    // 세로로 긴 그림은 칸 높이에 맞는다.
    let tall = PicturePlacement.fitting(pictureSize: CGSize(width: 1000, height: 2000), in: area)
    #expect(tall.scale == 1.2)
    #expect(tall.center == CGPoint(x: 1200, y: 1200))
    for p in tall.corners {
      #expect(p.x >= 240 - 1e-9 && p.x <= 2160 + 1e-9 && p.y >= -1e-9 && p.y <= 2400 + 1e-9)
    }
    // 가로로 긴 그림은 칸 폭에 맞는다.
    let wide = PicturePlacement.fitting(pictureSize: CGSize(width: 4000, height: 1000), in: area)
    #expect(wide.scale == 1920.0 / 4000)
    let xs = wide.corners.map(\.x)
    #expect(abs(xs.min()! - 240) < 1e-9 && abs(xs.max()! - 2160) < 1e-9)
  }

  @Test func 미술과_장면은_캔버스_전체에_맞춘다() {
    let (w, h) = FrameAspect.wide.canvasSize
    let area = PicturePlacement.startArea(canvas: CGSize(width: w, height: h), panelled: false)
    #expect(area == CGRect(x: 0, y: 0, width: 3840, height: 2160))
    let p = PicturePlacement.fitting(pictureSize: CGSize(width: 2048, height: 1868), in: area)
    #expect(abs(p.scale - 2160.0 / 1868) < 1e-12)
    #expect(p.center == CGPoint(x: 1920, y: 1080))
    let ys = p.corners.map(\.y)
    #expect(abs(ys.min()!) < 1e-9 && abs(ys.max()! - 2160) < 1e-9)
  }

  @Test func 메카_소품도_정면_칸이다() {
    #expect(
      PicturePlacement.startArea(canvas: CGSize(width: 6000, height: 2400), panelled: true)
        == DesignView.front.rect)
  }

  // MARK: 변환

  @Test func 돌리지_않은_그림은_가운데를_기준으로_키운다() {
    let p = PicturePlacement(
      pictureSize: CGSize(width: 200, height: 100), center: CGPoint(x: 500, y: 400), scale: 2)
    #expect(near(CGPoint(x: 0, y: 0).applying(p.transform), CGPoint(x: 300, y: 300)))
    #expect(near(CGPoint(x: 200, y: 100).applying(p.transform), CGPoint(x: 700, y: 500)))
    #expect(near(CGPoint(x: 100, y: 50).applying(p.transform), CGPoint(x: 500, y: 400)))
  }

  @Test func 시계_방향으로_돌린다() {
    // 화면은 y가 아래로 +라 +90°면 그림의 오른쪽(+x)이 화면 아래(+y)로 간다.
    let p = PicturePlacement(
      pictureSize: CGSize(width: 100, height: 100), center: CGPoint(x: 0, y: 0), scale: 1,
      rotation: .pi / 2)
    #expect(near(CGPoint(x: 100, y: 50).applying(p.transform), CGPoint(x: 0, y: 50)))
  }

  @Test func 좌우_뒤집기는_가운데_세로선의_거울이다() {
    var p = PicturePlacement(
      pictureSize: CGSize(width: 300, height: 200), center: CGPoint(x: 1000, y: 800), scale: 1.5,
      rotation: 0.4)
    let before = p
    p.flipHorizontally()
    #expect(p.flipped)
    #expect(abs(p.rotation + 0.4) < 1e-12)
    for u in [CGPoint(x: 0, y: 0), CGPoint(x: 300, y: 0), CGPoint(x: 120, y: 170)] {
      let a = u.applying(before.transform)
      let mirrored = CGPoint(x: 2 * 1000 - a.x, y: a.y)
      #expect(near(u.applying(p.transform), mirrored))
    }
    // 두 번 뒤집으면 처음 그대로.
    p.flipHorizontally()
    #expect(p.flipped == false)
    #expect(abs(p.rotation - 0.4) < 1e-12)
  }

  @Test func 두_손가락_아래의_그림_점이_손가락을_따라온다() {
    var p = PicturePlacement(
      pictureSize: CGSize(width: 400, height: 300), center: CGPoint(x: 600, y: 500), scale: 0.8,
      rotation: 0.2)
    let a0 = CGPoint(x: 520, y: 430)
    let b0 = CGPoint(x: 700, y: 610)
    let inverse = p.transform.inverted()
    let (ua, ub) = (a0.applying(inverse), b0.applying(inverse))
    let a1 = CGPoint(x: 480, y: 470.25)
    let b1 = CGPoint(x: 760.5, y: 690)
    p.follow(from: (a0, b0), to: (a1, b1))
    #expect(near(ua.applying(p.transform), a1, 1e-6))
    #expect(near(ub.applying(p.transform), b1, 1e-6))
  }

  @Test func 뒤집은_그림도_손가락을_따라온다() {
    var p = PicturePlacement(
      pictureSize: CGSize(width: 400, height: 300), center: CGPoint(x: 600, y: 500), scale: 1.1)
    p.flipHorizontally()
    let a0 = CGPoint(x: 500, y: 500)
    let b0 = CGPoint(x: 650, y: 520)
    let inverse = p.transform.inverted()
    let (ua, ub) = (a0.applying(inverse), b0.applying(inverse))
    let a1 = CGPoint(x: 540, y: 430)
    let b1 = CGPoint(x: 600, y: 610)
    p.follow(from: (a0, b0), to: (a1, b1))
    #expect(near(ua.applying(p.transform), a1, 1e-6))
    #expect(near(ub.applying(p.transform), b1, 1e-6))
  }

  @Test func 크기는_정한_범위에서_멈춘다() {
    var p = PicturePlacement(
      pictureSize: CGSize(width: 1000, height: 500), center: CGPoint(x: 0, y: 0), scale: 1)
    // 손가락 사이를 100분의 1로 오므려도 긴 변은 16 px 아래로 가지 않는다.
    p.follow(
      from: (CGPoint(x: -500, y: 0), CGPoint(x: 500, y: 0)),
      to: (CGPoint(x: -5, y: 0), CGPoint(x: 5, y: 0)))
    #expect(abs(1000 * p.scale - PicturePlacement.longSideRange.lowerBound) < 1e-9)
    p.follow(
      from: (CGPoint(x: -1, y: 0), CGPoint(x: 1, y: 0)),
      to: (CGPoint(x: -100_000, y: 0), CGPoint(x: 100_000, y: 0)))
    #expect(abs(1000 * p.scale - PicturePlacement.longSideRange.upperBound) < 1e-6)
  }

  @Test func 한_점에_겹친_두_손가락은_옮기기만_한다() {
    var p = PicturePlacement(
      pictureSize: CGSize(width: 100, height: 100), center: CGPoint(x: 10, y: 10), scale: 2,
      rotation: 0.3)
    p.follow(
      from: (CGPoint(x: 5, y: 5), CGPoint(x: 5, y: 5)),
      to: (CGPoint(x: 8, y: 9), CGPoint(x: 8, y: 9)))
    #expect(near(p.center, CGPoint(x: 13, y: 14)))
    #expect(p.scale == 2)
    #expect(p.rotation == 0.3)
  }

  @Test func 돌림은_한_바퀴_안으로_적는다() {
    var p = PicturePlacement(
      pictureSize: CGSize(width: 10, height: 10), center: .zero, scale: 1, rotation: 3)
    // 시계 방향으로 0.5 라디안 더 → π를 넘으니 음수 쪽으로 적는다.
    p.follow(
      from: (CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)),
      to: (CGPoint(x: 0, y: 0), CGPoint(x: 10 * cos(0.5), y: 10 * sin(0.5))))
    #expect(abs(p.rotation - (3.5 - 2 * .pi)) < 1e-9)
  }

  /// 실제로 CoreGraphics 비트맵에 구워 본다 — 그림의 왼쪽 위 빨간 점이 변환이 가리키는 캔버스 픽셀에 와야 한다.
  @Test func 비트맵에_구운_그림은_변환이_가리키는_자리에_놓인다() throws {
    // 4 × 2 그림: 왼쪽 위 한 칸만 빨강, 나머지는 파랑.
    var picture = [UInt8](repeating: 0, count: 4 * 2 * 4)
    for i in 0..<8 {
      picture[i * 4 + (i == 0 ? 0 : 2)] = 255
      picture[i * 4 + 3] = 255
    }
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let provider = try #require(CGDataProvider(data: Data(picture) as CFData))
    let image = try #require(
      CGImage(
        width: 4, height: 2, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 16, space: space,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    for (flipped, rotation) in [(false, 0.0), (true, 0.0), (false, Double.pi / 2)] {
      var p = PicturePlacement(
        pictureSize: CGSize(width: 4, height: 2), center: CGPoint(x: 20, y: 12), scale: 3,
        rotation: rotation)
      if flipped { p.flipHorizontally() }
      let (w, h) = (40, 24)
      var canvas = [UInt8](repeating: 0, count: w * h * 4)
      canvas.withUnsafeMutableBytes { buffer in
        let ctx = CGContext(
          data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .none
        ctx.concatenate(p.bitmapTransform(canvasHeight: Double(h)))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 4, height: 2))
      }
      // 그림의 왼쪽 위 칸 가운데(0.5, 0.5)가 놓이는 캔버스 픽셀.
      let spot = CGPoint(x: 0.5, y: 0.5).applying(p.transform)
      let i = (Int(spot.y) * w + Int(spot.x)) * 4
      #expect(canvas[i] == 255 && canvas[i + 2] == 0, "뒤집기 \(flipped) 돌림 \(rotation)")
      // 그림 오른쪽 아래 칸은 파랑.
      let far = CGPoint(x: 3.5, y: 1.5).applying(p.transform)
      let j = (Int(far.y) * w + Int(far.x)) * 4
      #expect(canvas[j] == 0 && canvas[j + 2] == 255, "뒤집기 \(flipped) 돌림 \(rotation)")
    }
  }

  // MARK: 올가미

  private func square(_ x: Double, _ y: Double, _ size: Double) -> Lasso {
    Lasso(points: [
      CGPoint(x: x, y: y), CGPoint(x: x + size, y: y), CGPoint(x: x + size, y: y + size),
      CGPoint(x: x, y: y + size),
    ])
  }

  @Test func 점은_반올림하지_않고_그대로_담는다() {
    var lasso = Lasso()
    lasso.add(CGPoint(x: 10.25, y: 3.125))
    lasso.add(CGPoint(x: 10.25, y: 3.125))
    lasso.add(CGPoint(x: 10.2501, y: 3.125))
    #expect(lasso.points == [CGPoint(x: 10.25, y: 3.125), CGPoint(x: 10.2501, y: 3.125)])
  }

  @Test func 손을_떼면_처음_점과_이어_닫는다() {
    // 세 변만 그린 ㄷ자 — 마지막 점에서 처음 점으로 잇는 변이 있어야 안쪽이 생긴다.
    let lasso = Lasso(points: [
      CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100),
    ])
    #expect(lasso.canClose)
    #expect(lasso.area == 10_000)
    #expect(lasso.contains(CGPoint(x: 50, y: 50)))
    #expect(lasso.contains(CGPoint(x: 2, y: 50)))
    #expect(!lasso.contains(CGPoint(x: -2, y: 50)))
    #expect(!lasso.contains(CGPoint(x: 150, y: 50)))
  }

  @Test func 넓이가_없으면_닫지_않는다() {
    #expect(!Lasso(points: [CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 50)]).canClose)
    #expect(
      !Lasso(points: [CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 50), CGPoint(x: 100, y: 100)])
        .canClose)
    #expect(
      Lasso(points: [CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 50), CGPoint(x: 100, y: 0)]).canClose)
  }

  @Test func 처음_점을_지나쳐_겹친_자리도_안쪽이다() {
    // 한 바퀴 돌고 처음 점을 지나 조금 더 그었다 — 겹친 띠는 감김 수 2.
    let lasso = Lasso(points: [
      CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100),
      CGPoint(x: 0, y: 0), CGPoint(x: 60, y: 0), CGPoint(x: 60, y: 20), CGPoint(x: 0, y: 20),
    ])
    #expect(lasso.contains(CGPoint(x: 30, y: 10)))
    #expect(lasso.contains(CGPoint(x: 30, y: 60)))
    let mask = lasso.eraseMask(canvasWidth: 200, canvasHeight: 200, side: .inside)!
    #expect(mask.value(x: 30, y: 10) == 255)
    // 겹친 띠의 경계(y 20)에도 덜 지운 줄이 남지 않는다.
    #expect(mask.value(x: 30, y: 19) == 255)
    #expect(mask.value(x: 30, y: 20) == 255)
  }

  @Test func 안쪽_지우기는_올가미_안만_다_지운다() {
    let lasso = square(40.5, 30.5, 100)
    let mask = lasso.eraseMask(canvasWidth: 400, canvasHeight: 300, side: .inside)!
    #expect(mask.value(x: 90, y: 80) == 255)
    #expect(mask.value(x: 10, y: 10) == 0)
    #expect(mask.value(x: 200, y: 80) == 0)
    // 둘레만 담는다(가장자리 몫을 더해).
    #expect(mask.x <= 40 && mask.x >= 36 && mask.width < 120)
  }

  @Test func 가장자리는_1에서_2_px에_걸쳐_부드럽다() {
    let lasso = square(50, 50, 100)
    let mask = lasso.eraseMask(canvasWidth: 300, canvasHeight: 300, side: .inside)!
    // 가로로 한 줄: 왼쪽 변(x 50)을 지나며 0 → 255.
    let row = (40..<62).map { mask.value(x: $0, y: 100) }
    let partial = row.filter { $0 > 0 && $0 < 255 }
    #expect(partial.count >= 1 && partial.count <= 2, "\(row)")
    #expect(row.first == 0 && row.last == 255)
    // 줄어들지 않고 늘어나기만 한다.
    #expect(zip(row, row.dropFirst()).allSatisfy { $0 <= $1 })
    // 변에서 2 px 넘게 떨어지면 다 지우거나 그대로다.
    #expect(mask.value(x: 47, y: 100) == 0)
    #expect(mask.value(x: 52, y: 100) == 255)
  }

  @Test func 바깥_지우기는_캔버스_전체에서_안쪽의_반대다() {
    let lasso = square(40, 30, 100)
    let inside = lasso.eraseMask(canvasWidth: 400, canvasHeight: 300, side: .inside)!
    let outside = lasso.eraseMask(canvasWidth: 400, canvasHeight: 300, side: .outside)!
    #expect(outside.x == 0 && outside.y == 0 && outside.width == 400 && outside.height == 300)
    #expect(outside.value(x: 90, y: 80) == 0)
    #expect(outside.value(x: 5, y: 5) == 255)
    #expect(outside.value(x: 399, y: 299) == 255)
    for (x, y) in [(40, 80), (39, 80), (41, 80), (90, 30), (139, 129), (200, 200)] {
      #expect(Int(outside.value(x: x, y: y)) == 255 - Int(inside.value(x: x, y: y)), "(\(x), \(y))")
    }
  }

  @Test func 캔버스_끝에_걸친_올가미는_끝까지_다_지운다() {
    // 왼쪽 위 귀퉁이를 덮게 둘렀다 — 캔버스 끝에서 옅어지면 끝에 한 줄이 남는다.
    let lasso = square(-50, -50, 100)
    let mask = lasso.eraseMask(canvasWidth: 200, canvasHeight: 200, side: .inside)!
    #expect(mask.x == 0 && mask.y == 0)
    #expect(mask.value(x: 0, y: 0) == 255)
    #expect(mask.value(x: 0, y: 30) == 255)
    #expect(mask.value(x: 80, y: 0) == 0)
  }

  @Test func 캔버스_밖에만_있는_올가미() {
    let lasso = square(500, 500, 50)
    #expect(lasso.eraseMask(canvasWidth: 200, canvasHeight: 200, side: .inside) == nil)
    // 바깥을 지우면 캔버스 전체가 바깥이다.
    let outside = lasso.eraseMask(canvasWidth: 200, canvasHeight: 200, side: .outside)!
    #expect(outside.alpha.allSatisfy { $0 == 255 })
  }

  @Test func 둥근_올가미의_지운_넓이는_모양의_넓이와_같다() {
    // 반지름 80 원(점 360개). 지운 양을 다 더하면(255가 1 px) 원 넓이에 가깝다 — 가장자리를 부드럽게 해도 넓이는 그대로다.
    let points = (0..<360).map { i -> CGPoint in
      let t = Double(i) / 360 * 2 * .pi
      return CGPoint(x: 150.3 + 80 * cos(t), y: 120.7 + 80 * sin(t))
    }
    let lasso = Lasso(points: points)
    let mask = lasso.eraseMask(canvasWidth: 300, canvasHeight: 260, side: .inside)!
    let erased = mask.alpha.reduce(0.0) { $0 + Double($1) / 255 }
    #expect(abs(erased - lasso.area) / lasso.area < 0.01, "\(erased) vs \(lasso.area)")
  }
}
