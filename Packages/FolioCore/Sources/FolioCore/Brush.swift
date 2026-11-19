import Foundation

/// 명세 「1단계 — 그리기」의 브러시 값.
public struct Brush: Codable, Identifiable, Equatable, Sendable {
  public enum Tip: Codable, Equatable, Sendable {
    case round
    case image(fileName: String)
  }

  public var id: UUID
  public var name: String
  public var size: Double
  public var minSize: Double
  public var opacity: Double
  public var flow: Double
  public var pressureFlow: Double
  public var spacing: Double
  public var hardness: Double
  public var smoothing: Double
  public var tip: Tip

  public init(
    id: UUID = UUID(), name: String, size: Double, minSize: Double, opacity: Double,
    flow: Double, pressureFlow: Double, spacing: Double, hardness: Double, smoothing: Double,
    tip: Tip = .round
  ) {
    self.id = id
    self.name = name
    self.size = size
    self.minSize = minSize
    self.opacity = opacity
    self.flow = flow
    self.pressureFlow = pressureFlow
    self.spacing = spacing
    self.hardness = hardness
    self.smoothing = smoothing
    self.tip = tip
  }

  public static let sizeRange: ClosedRange<Double> = 1...500
  public static let spacingRange: ClosedRange<Double> = 0.02...1

  public func diameter(pressure: Double) -> Double {
    let p = min(max(pressure, 0), 1)
    return size * (minSize + (1 - minSize) * p)
  }

  public func stampAlpha(pressure: Double) -> Double {
    let p = min(max(pressure, 0), 1)
    return flow * (1 - pressureFlow + pressureFlow * p)
  }

  // id를 고정해 두어야 저장된 「마지막으로 쓴 브러시」가 다시 열어도 같은 것을 가리킨다.
  public static let presets: [Brush] = [
    Brush(
      id: UUID(uuidString: "6E1D2C1A-0000-4000-8000-000000000001")!, name: "연필", size: 6,
      minSize: 0.3, opacity: 0.9, flow: 0.5, pressureFlow: 0.8, spacing: 0.08, hardness: 0.7,
      smoothing: 0.1),
    Brush(
      id: UUID(uuidString: "6E1D2C1A-0000-4000-8000-000000000002")!, name: "펜", size: 8,
      minSize: 0.15, opacity: 1, flow: 1, pressureFlow: 0, spacing: 0.05, hardness: 0.95,
      smoothing: 0.3),
    Brush(
      id: UUID(uuidString: "6E1D2C1A-0000-4000-8000-000000000003")!, name: "마커", size: 30,
      minSize: 0.9, opacity: 0.7, flow: 1, pressureFlow: 0, spacing: 0.06, hardness: 0.6,
      smoothing: 0.15),
    Brush(
      id: UUID(uuidString: "6E1D2C1A-0000-4000-8000-000000000004")!, name: "부드러운 브러시",
      size: 80, minSize: 0.6, opacity: 0.6, flow: 0.15, pressureFlow: 0.7, spacing: 0.1,
      hardness: 0, smoothing: 0.2),
  ]
}

/// 둥근 끝의 알파(0~255), 한 변 `size` px. `hardness`가 1에 가까울수록 가장자리가 단단하다.
public func roundTipAlpha(size: Int, hardness: Double) -> [UInt8] {
  let inner = min(max(hardness, 0), 1) * 0.95
  let half = Double(size) / 2
  var out = [UInt8](repeating: 0, count: size * size)
  for y in 0..<size {
    for x in 0..<size {
      let dx = (Double(x) + 0.5 - half) / half
      let dy = (Double(y) + 0.5 - half) / half
      let r = (dx * dx + dy * dy).squareRoot()
      let a: Double
      if r >= 1 {
        a = 0
      } else if r <= inner {
        a = 1
      } else {
        let t = (r - inner) / (1 - inner)
        a = 1 - t * t * (3 - 2 * t)
      }
      out[y * size + x] = UInt8((a * 255).rounded())
    }
  }
  return out
}
