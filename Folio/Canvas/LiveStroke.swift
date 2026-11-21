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
///
/// 모양 그리기(명세 10단계): 펜슬을 멈춰 반듯한 모양으로 바뀐 뒤에는 그은 길 대신 그 모양을 찍는다.
/// 그 뒤의 펜슬 움직임은 모양의 끝점·크기만 고치고 입력에 쌓지 않는다.
struct LiveStroke {
  let brush: Brush
  private(set) var inputs: [StrokeInput] = []
  private var sampler: StrokeSampler
  /// 필압 확정값을 기다리는 입력: `estimationUpdateIndex` → `inputs`의 자리.
  private var awaiting: [Int: Int] = [:]
  /// 펜을 뗐는지.
  private(set) var ended = false
  /// 바뀐 모양(펜슬을 움직여 고친 것). nil이면 그은 그대로다.
  private(set) var shape: DrawnShape?
  /// 바뀐 순간의 모양과 펜슬 자리 — 고치는 양은 늘 여기서 잰다.
  private var snapped: (shape: DrawnShape, grab: CGPoint)?
  private var shapeBounds: CGRect = .null

  init(brush: Brush) {
    self.brush = brush
    sampler = StrokeSampler(brush: brush)
  }

  var bounds: CGRect { shape == nil ? sampler.bounds : shapeBounds }
  /// 기다리는 확정값이 없는지.
  var isSettled: Bool { awaiting.isEmpty }
  var isShaped: Bool { shape != nil }

  mutating func add(_ sample: StrokeSample) -> [Stamp] {
    guard shape == nil else { return [] }
    if let index = sample.estimationIndex { awaiting[index] = inputs.count }
    inputs.append(sample.input)
    return sampler.add(sample.input)
  }

  /// 예측 터치를 이어 그린 점. 복사본에서 계산해, 손떨림 보정·간격 상태는 진짜 입력만 따라가게 둔다.
  func predict(_ predicted: [StrokeInput]) -> [Stamp] {
    guard shape == nil else { return [] }
    var copy = sampler
    var stamps: [Stamp] = []
    for input in predicted { stamps += copy.add(input) }
    return stamps
  }

  /// 펜을 뗐을 때 — 손떨림 보정으로 뒤처진 끝을 마지막 입력까지 잇는다. 모양으로 바뀐 획은 이을 것이 없다.
  mutating func end() -> [Stamp] {
    ended = true
    guard shape == nil else { return [] }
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

  /// 저장해 둔 입력으로 처음부터 다시 찍은 점 전부. 모양으로 바뀐 획은 확정된 필압의 평균으로 그 모양을 다시 찍는다.
  mutating func replay() -> [Stamp] {
    if shape != nil { return shapeStamps() }
    sampler = StrokeSampler(brush: brush)
    var stamps: [Stamp] = []
    for input in inputs { stamps += sampler.add(input) }
    if ended { stamps += sampler.finish(at: inputs.last) }
    return stamps
  }

  /// 펜슬을 멈췄을 때 — 그은 길이 모양으로 알아보이면 바꾸고 그 모양의 점 전부를 돌려준다. 아니면 nil(그대로 둔다).
  mutating func snap() -> [Stamp]? {
    guard shape == nil, !ended, let grab = inputs.last?.location,
      let recognized = ShapeRecognizer.recognize(inputs.map(\.location))
    else { return nil }
    snapped = (recognized, grab)
    shape = recognized
    return shapeStamps()
  }

  /// 바뀐 뒤 펜슬을 떼지 않고 움직였을 때 — 끝점(직선·꺾은선)이나 크기(사각형·타원)를 고친 모양의 점 전부.
  mutating func adjustShape(to point: CGPoint) -> [Stamp] {
    guard let snapped else { return [] }
    shape = snapped.shape.adjusted(grab: snapped.grab, to: point)
    return shapeStamps()
  }

  /// 굵기는 그 획의 평균 필압으로 고르게(명세). 손떨림 보정은 끈다 — 따라가다 늦으면 모서리가 둥글어진다.
  private mutating func shapeStamps() -> [Stamp] {
    guard let shape else { return [] }
    var even = brush
    even.smoothing = 0
    var s = StrokeSampler(brush: even)
    let pressure = averagePressure(inputs)
    var stamps: [Stamp] = []
    for point in shape.path() {
      stamps += s.add(StrokeInput(location: point, pressure: pressure))
    }
    shapeBounds = s.bounds
    return stamps
  }
}
