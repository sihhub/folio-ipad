import CoreGraphics
import Foundation

// 명세 9단계 「그림 레이어와 세 가지 보기」의 계산: 원본을 놓인 곳만 잘라 두기, 펜슬 자리 쌓기, 보기마다 보이는 것과 추출.

/// 그림 레이어의 원본이 놓인 캔버스 px 사각형. 원본은 이 사각형만큼만 잘라 둔다 — 캔버스 전체(설정화 6000 × 2400)를 들고 있지 않게.
/// 펜슬 자리도 이 사각형만 담는다: 놓을 때 사각형 밖은 비어 있었으므로, 그 레이어에서 사각형 밖에 있는 것은 모두 펜슬이 놓은 것이다.
public struct PictureOriginal: Codable, Equatable, Hashable, Sendable {
  public var x: Int
  public var y: Int
  public var width: Int
  public var height: Int

  public init(x: Int, y: Int, width: Int, height: Int) {
    self.x = x
    self.y = y
    self.width = width
    self.height = height
  }

  public var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }

  public var pixelCount: Int { width * height }

  /// 캔버스 `canvasWidth`×`canvasHeight` 안에 넓이가 있게 들어오는지 — 문서에 적힌 값을 믿기 전에 본다.
  public func fits(canvasWidth: Int, canvasHeight: Int) -> Bool {
    width > 0 && height > 0 && x >= 0 && y >= 0 && x + width <= canvasWidth
      && y + height <= canvasHeight
  }

  /// 캔버스 px 사각형과 겹치는 곳을 이 사각형 안의 좌표(왼쪽 위 0)로. 겹치지 않으면 nil.
  public func local(_ canvasRect: CGRect) -> CGRect? {
    let overlap = canvasRect.integral.intersection(rect)
    guard !overlap.isNull, overlap.width >= 1, overlap.height >= 1 else { return nil }
    return overlap.offsetBy(dx: -CGFloat(x), dy: -CGFloat(y))
  }
}

/// 세 가지 보기(명세 9단계). 그림 레이어가 있는 문서에만 전환이 생긴다.
public enum PictureView: String, CaseIterable, Codable, Sendable {
  /// ① 그림 레이어(원본에 지우고 그린 결과) + 다른 레이어.
  case edited
  /// ② 그림 레이어에서 펜슬 자리만 + 다른 레이어(새로 만든 레이어는 모두 내 펜슬이다).
  case pencil
  /// ③ 원본을 30%로 옅게 깔고 그 위에 ②.
  case originalAndPencil

  public var label: String {
    switch self {
    case .edited: "고친 그림"
    case .pencil: "내 펜슬만"
    case .originalAndPencil: "원본+내 펜슬"
    }
  }

  /// ③의 옅은 원본 불투명도.
  public static let originalOpacity = 0.3

  /// 그림 레이어를 펜슬 자리만 보이는지(②·③).
  public var pencilOnly: Bool { self != .edited }

  /// 원본을 옅게 까는지(③). 보기 전용이라 추출·썸네일에는 들지 않는다.
  public var showsOriginal: Bool { self == .originalAndPencil }

  /// 추출: ①은 보이는 그대로, ②·③은 ②(옅은 원본은 넣지 않는다).
  public var export: PictureView { self == .edited ? .edited : .pencil }

  /// 화면에 보일 보기: 그림 레이어가 없는 문서는 늘 ①(전환이 없다). 있으면 문서에 저장한 마지막 보기, 처음은 ①.
  public static func resolved(_ saved: PictureView?, layers: [LayerInfo]) -> PictureView {
    layers.contains(where: \.isPicture) ? saved ?? .edited : .edited
  }
}

/// 세 가지 보기 전환이 놓이는 자리(명세 「전환 자리」).
public enum PictureViewSwitch: Equatable, Sendable {
  /// 상태 전환이 없는 문서(따라 그리기 문서 · 물건 설정): 위쪽 가운데에 「고친 그림 | 내 펜슬만 | 원본+내 펜슬」.
  case center
  /// 상태 전환이 있는 문서(설정화 · 구도가 있는 장면·미술): 상태 전환 오른쪽의 작은 「보기 ▾」.
  case menu

  /// 그림 레이어가 없으면 nil(전환이 없다).
  public static func placement(hasModeSwitch: Bool, layers: [LayerInfo]) -> PictureViewSwitch? {
    guard layers.contains(where: \.isPicture) else { return nil }
    return hasModeSwitch ? .menu : .center
  }
}

/// 펜슬 자리(명세 「그림 레이어」)의 한 픽셀 값: 원본 사각형 안에서 펜슬이 놓은 알파(0~1). 레이어 알파와 같은 식으로 쌓이고 준다 —
/// 칠하면(붓 획 · 모양 · 대칭 · 영역 안 획 · 옮기기·복제로 놓은 픽셀) over로 쌓이고, 지우개·올가미로 지우면 레이어와 같은 비율로 준다.
/// 셰이더(`ShaderSource.swift`)와 같은 식이다.
public enum PencilMarks {
  /// 알파 `alpha`로 칠했을 때.
  public static func painted(_ pencil: Double, by alpha: Double) -> Double {
    alpha + pencil * (1 - alpha)
  }

  /// `alpha`만큼 지웠을 때 — 레이어 알파와 같은 비율로 준다(쌓지는 않는다).
  public static func erased(_ pencil: Double, by alpha: Double) -> Double {
    pencil * (1 - alpha)
  }

  /// ②(내 펜슬만)에서 원본 사각형 안 한 픽셀(미리 곱한 RGBA, 0~1). 그림 레이어 픽셀은 늘 「펜슬이 놓은 것 + 원본 × 남은 비율」이다 —
  /// 처음에는 원본 그대로(남은 비율 1)이고, 칠하든 지우든 두 몫이 같은 비율로 줄기 때문이다. 펜슬 알파를 알면 남은 비율이 나오고,
  /// 원본을 그만큼 빼면 펜슬이 놓은 색만 남는다. 원본 사각형 밖은 모두 펜슬이라 레이어 그대로다.
  public static func pencilOnly(layer: SIMD4<Double>, original: SIMD4<Double>, pencil: Double)
    -> SIMD4<Double>
  {
    // 원본이 거의 투명한 곳은 원본 몫이 없다(8비트로 반올림한 값을 나누면 튀므로 아주 작은 알파는 0으로 본다).
    let remaining = original.w > 0.002 ? min(max((layer.w - pencil) / original.w, 0), 1) : 0
    var out = layer - original * remaining
    out = SIMD4(max(out.x, 0), max(out.y, 0), max(out.z, 0), max(out.w, 0))
    return SIMD4(min(out.x, out.w), min(out.y, out.w), min(out.z, out.w), out.w)
  }
}

/// 구운 그림(미리 곱한 RGBA, 위에서 아래 행 순서)에서 `within`(정수 px) 안의 비지 않은 픽셀을 모두 덮는 가장 작은 사각형.
/// 그림 둘레의 투명한 곳(돌린 그림의 귀퉁이, 배경 없는 PNG)을 원본에서 덜어 낸다. 다 비었으면 nil.
public func opaqueBounds(rgba: [UInt8], width: Int, height: Int, within: CGRect? = nil)
  -> PictureOriginal?
{
  guard width > 0, height > 0, rgba.count == width * height * 4 else { return nil }
  let canvas = CGRect(x: 0, y: 0, width: width, height: height)
  let area = (within ?? canvas).integral.intersection(canvas)
  guard !area.isNull, area.width >= 1, area.height >= 1 else { return nil }
  let (x0, y0, x1, y1) = (Int(area.minX), Int(area.minY), Int(area.maxX), Int(area.maxY))
  var (minX, minY, maxX, maxY) = (x1, y1, x0 - 1, y0 - 1)
  rgba.withUnsafeBufferPointer { p in
    for row in y0..<y1 {
      let base = row * width
      var first = -1
      for col in x0..<x1 where p[(base + col) * 4 + 3] != 0 {
        first = col
        break
      }
      guard first >= 0 else { continue }
      // 오른쪽 끝에서 안쪽으로 찾되, 이미 찾은 폭 안쪽은 다시 보지 않는다.
      var last = first
      var col = x1 - 1
      while col > max(first, maxX) {
        if p[(base + col) * 4 + 3] != 0 {
          last = col
          break
        }
        col -= 1
      }
      minX = min(minX, first)
      maxX = max(maxX, last)
      minY = min(minY, row)
      maxY = row
    }
  }
  guard maxX >= minX, maxY >= minY else { return nil }
  return PictureOriginal(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
}

/// 한 채널(펜슬 자리 등, 1바이트/픽셀, 위에서 아래 행 순서)에서 `rect`(정수 px)를 잘라 낸다.
public func cropGray(_ bytes: [UInt8], width: Int, rect: CGRect) -> [UInt8] {
  let (x0, y0, w, h) = (Int(rect.minX), Int(rect.minY), Int(rect.width), Int(rect.height))
  var out = [UInt8](repeating: 0, count: w * h)
  for row in 0..<h {
    let src = (y0 + row) * width + x0
    out.replaceSubrange(row * w..<(row + 1) * w, with: bytes[src..<src + w])
  }
  return out
}
