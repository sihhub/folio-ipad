import CoreGraphics
import Foundation

// 명세 10단계 「그리기 도우미」의 계산: 칠할 영역, 좌우 대칭 축, 골라서 옮기기·복제. 모양 그리기는 `ShapeRecognizer.swift`.

// MARK: 영역 안에만 칠하기

extension Lasso {
  /// 칠할 영역(명세 「영역 안에만 칠하기」): 올가미 안쪽 255, 바깥 0. 가장자리는 1 px쯤 부드럽다 — 안쪽 지우기와 같은 마스크라
  /// 픽셀 가운데로 가른 뒤 가로·세로 [1 2 1]로 흐려, 안팎이 갈리는 곳의 두 픽셀만 그 사이 값이 된다. 캔버스 밖에만 두르면 nil.
  public func regionMask(canvasWidth: Int, canvasHeight: Int) -> LassoMask? {
    eraseMask(canvasWidth: canvasWidth, canvasHeight: canvasHeight, side: .inside)
  }
}

// MARK: 좌우 대칭

/// 좌우 대칭의 세로 축(명세 「좌우 대칭」). x는 캔버스 px.
public enum MirrorAxis {
  /// 칸이 있는 문서(설정화 · 메카 · 소품)에 보이는 축: 정면 칸 가운데(x 1200)와 뒤 칸·위 칸 가운데(x 5040).
  /// 메카·소품의 정면·위 칸은 설정화의 정면·뒤 칸과 자리가 같다.
  public static var panelAxes: [Double] { [Format.panels[0].centerX, Format.panels[2].centerX] }

  /// 칸이 있는 문서에서 `x`에서 시작한 획의 축. 정면 칸은 x 1200, 뒤(위) 칸은 x 5040.
  /// 옆 칸과 선 이름 칸에서 시작한 획은 대칭하지 않는다(nil).
  public static func panelAxis(startX x: Double) -> Double? {
    for panel in [Format.panels[0], Format.panels[2]] {
      let rect = panel.rect
      if x >= Double(rect.minX), x <= Double(rect.maxX) { return panel.centerX }
    }
    return nil
  }

  /// 미술 · 장면: 문서에 저장한 축, 없던 문서는 캔버스 가운데. 캔버스 밖으로는 가지 않는다.
  public static func freeAxis(saved: Double?, canvasWidth: Double) -> Double {
    guard let saved, saved.isFinite else { return canvasWidth / 2 }
    return min(max(saved, 0), canvasWidth)
  }
}

extension CGPoint {
  /// 세로 축 x = `axis`의 거울에 비춘 점.
  public func mirrored(acrossX axis: Double) -> CGPoint {
    CGPoint(x: 2 * axis - Double(x), y: Double(y))
  }
}

extension CGRect {
  public func mirrored(acrossX axis: Double) -> CGRect {
    guard !isNull else { return self }
    return CGRect(x: 2 * axis - Double(maxX), y: Double(minY), width: width, height: height)
  }
}

extension Stamp {
  /// 반대쪽 점: 자리를 비추고 끝 모양도 좌우로 뒤집는다.
  public func mirrored(acrossX axis: Double) -> Stamp {
    Stamp(
      center: center.mirrored(acrossX: axis), diameter: diameter, alpha: alpha,
      flipped: !flipped)
  }
}

/// 한 획과 그 반대쪽 획이 바꾸는 사각형들. 둘이 겹치면 하나로 합친다 — 겹친 곳을 두 번 적지 않게.
/// 떨어져 있으면 따로 둔다 — 정면 칸 양 끝처럼 멀리 떨어진 두 획을 한 사각형으로 묶으면 되돌리기 기록이 사이의 빈 곳까지 든다.
public func mirroredRegions(_ rect: CGRect, axis: Double?) -> [CGRect] {
  guard let axis, !rect.isNull else { return [rect] }
  let other = rect.mirrored(acrossX: axis)
  return rect.intersects(other) ? [rect.union(other)] : [rect, other]
}

// MARK: 골라서 옮기기 · 복제

/// 떼어 낸 그림(명세 「골라서 옮기기·복제」): 레이어 픽셀에 올가미 마스크를 곱하고 빈 가장자리를 잘라 낸 것.
/// 미리 곱한 RGBA(위에서 아래 행 순서), 자리는 캔버스 px.
public struct LiftedPixels: Equatable, Sendable {
  public let x: Int
  public let y: Int
  public let width: Int
  public let height: Int
  public let rgba: [UInt8]

  /// `pixels`: 레이어의 `mask` 사각형 자리 픽셀(마스크와 같은 크기의 미리 곱한 RGBA). 마스크 안에 칠한 곳이 없으면 nil.
  /// 미리 곱한 값이라 네 값에 똑같이 곱한다 — 부드러운 가장자리에서 색이 어두워지지 않는다.
  public static func cut(_ pixels: [UInt8], mask: LassoMask) -> LiftedPixels? {
    let (w, h) = (mask.width, mask.height)
    guard w > 0, h > 0, pixels.count == w * h * 4, mask.alpha.count == w * h else { return nil }
    var out = [UInt8](repeating: 0, count: w * h * 4)
    var (minX, minY, maxX, maxY) = (w, h, -1, -1)
    out.withUnsafeMutableBufferPointer { o in
      pixels.withUnsafeBufferPointer { p in
        mask.alpha.withUnsafeBufferPointer { m in
          for row in 0..<h {
            for col in 0..<w {
              let i = row * w + col
              let k = Int(m[i])
              guard k > 0 else { continue }
              let a = (Int(p[i * 4 + 3]) * k + 127) / 255
              guard a > 0 else { continue }
              for c in 0..<3 { o[i * 4 + c] = UInt8((Int(p[i * 4 + c]) * k + 127) / 255) }
              o[i * 4 + 3] = UInt8(a)
              minX = min(minX, col)
              maxX = max(maxX, col)
              minY = min(minY, row)
              maxY = max(maxY, row)
            }
          }
        }
      }
    }
    guard maxX >= minX, maxY >= minY else { return nil }
    let rect = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    return LiftedPixels(
      x: mask.x + minX, y: mask.y + minY, width: Int(rect.width), height: Int(rect.height),
      rgba: cropRGBA(out, width: w, rect: rect))
  }

  /// 떼어 낸 자리 그대로 띄우는 처음 자리 — 배율 1, 돌리지 않음(「처음 자리로」가 여기로 돌아온다).
  public var startPlacement: PicturePlacement {
    PicturePlacement(
      pictureSize: CGSize(width: width, height: height),
      center: CGPoint(x: Double(x) + Double(width) / 2, y: Double(y) + Double(height) / 2),
      scale: 1)
  }
}

extension PicturePlacement {
  /// 키우거나 돌리지 않고 옮기기만 했으면 그림 픽셀이 캔버스 픽셀에 딱 맞게 가운데를 맞춘다 — 반 픽셀 어긋나 다시 찍으면
  /// 옮긴 선이 흐려지기 때문이다. 키우거나 돌렸으면 어차피 다시 찍으므로 그대로 둔다.
  public var pixelAligned: PicturePlacement {
    guard scale == 1, rotation == 0 else { return self }
    var p = self
    let (hw, hh) = (Double(pictureSize.width) / 2, Double(pictureSize.height) / 2)
    p.center = CGPoint(
      x: (Double(center.x) - hw).rounded() + hw, y: (Double(center.y) - hh).rounded() + hh)
    return p
  }

  /// 그림이 덮는 캔버스 px 사각형(정수로 넓힘). `canvas` 밖은 자른다 — 밖으로 다 나가면 빈 사각형.
  public func coveredRect(in canvas: CGRect) -> CGRect {
    let points = corners
    let xs = points.map(\.x)
    let ys = points.map(\.y)
    guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max()
    else { return .null }
    let rect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).integral
    return rect.intersection(canvas)
  }

  /// `rect` 크기의 CoreGraphics 비트맵(맨 위 줄이 캔버스 y `rect.minY`)에 그림을 그릴 때 걸 변환.
  public func bitmapTransform(into rect: CGRect) -> CGAffineTransform {
    bitmapTransform(canvasHeight: Double(rect.maxY))
      .concatenating(CGAffineTransform(translationX: -rect.minX, y: 0))
  }
}
