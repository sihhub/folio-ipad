import CoreGraphics
import FolioCore

/// 펜슬 입력 점 하나. 필압이 추정값이면 펜슬이 나중에 확정값을 보낼 때 맞춰 볼 번호(`estimationUpdateIndex`)를 단다.
struct StrokeSample {
  var input: StrokeInput
  var estimationIndex: Int?
}

/// 나중에 온 필압 확정값.
struct ForceUpdate {
  var estimationIndex: Int
  var pressure: Double
  /// 이 값으로 끝인지(더 올 값이 없는지).
  var isFinal: Bool
}

/// 그리는 중인 획 하나의 입력 기록.
///
/// 필압 확정값이 오면 그 입력부터가 아니라 획 처음부터 다시 찍는다 — 점 간격이 필압(지름)을 따라
/// 정해지고 손떨림 보정이 앞 점에 기대므로, 입력 하나가 바뀌면 그 뒤의 점 자리가 모두 바뀐다.
/// 획 버퍼는 점을 1 - Π(1 - a)로 쌓아 뺄 수 없으니, 버퍼를 비우고 저장해 둔 입력으로 다시 찍는 것이 정확하다.
struct LiveStroke {
  let brush: Brush
  private(set) var inputs: [StrokeInput] = []
  private var sampler: StrokeSampler
  /// 필압 확정값을 기다리는 입력: `estimationUpdateIndex` → `inputs`의 자리.
  private var awaiting: [Int: Int] = [:]
  /// 펜을 뗐는지.
  private(set) var ended = false

  init(brush: Brush) {
    self.brush = brush
    sampler = StrokeSampler(brush: brush)
  }

  var bounds: CGRect { sampler.bounds }
  /// 기다리는 확정값이 없는지.
  var isSettled: Bool { awaiting.isEmpty }

  mutating func add(_ sample: StrokeSample) -> [Stamp] {
    if let index = sample.estimationIndex { awaiting[index] = inputs.count }
    inputs.append(sample.input)
    return sampler.add(sample.input)
  }

  /// 예측 터치를 이어 그린 점. 복사본에서 계산해, 손떨림 보정·간격 상태는 진짜 입력만 따라가게 둔다.
  func predict(_ predicted: [StrokeInput]) -> [Stamp] {
    var copy = sampler
    var stamps: [Stamp] = []
    for input in predicted { stamps += copy.add(input) }
    return stamps
  }

  /// 펜을 뗐을 때 — 손떨림 보정으로 뒤처진 끝을 마지막 입력까지 잇는다.
  mutating func end() -> [Stamp] {
    ended = true
    return sampler.finish(at: inputs.last)
  }

  /// 필압이 실제로 바뀌었으면 true(그때만 다시 찍으면 된다).
  mutating func apply(_ update: ForceUpdate) -> Bool {
    guard let i = awaiting[update.estimationIndex] else { return false }
    if update.isFinal { awaiting[update.estimationIndex] = nil }
    guard inputs[i].pressure != update.pressure else { return false }
    inputs[i].pressure = update.pressure
    return true
  }

  /// 저장해 둔 입력으로 처음부터 다시 찍은 점 전부.
  mutating func replay() -> [Stamp] {
    sampler = StrokeSampler(brush: brush)
    var stamps: [Stamp] = []
    for input in inputs { stamps += sampler.add(input) }
    if ended { stamps += sampler.finish(at: inputs.last) }
    return stamps
  }
}
