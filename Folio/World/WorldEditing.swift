import CoreGraphics
import FolioCore

/// 세계관 스케치의 「구도 | 그리기」(명세 5단계). 장면(4단계)과 같은 흐름이다 — 구도 상태에서는 캔버스 대신 3D 세계를 걷거나 돌며
/// 카메라를 잡고, 「이 구도로 그리기」로 그 시점의 선을 가이드 레이어로 고정한 뒤 그린다.
extension EditorModel {
  /// 구도 잡기 상태의 세계관 스케치가 열려 있는지. 이때 캔버스 위에는 3D 보기(`WorldFramingView`)가 덮인다.
  var isFramingWorld: Bool { world?.isFraming == true }

  /// 문서의 3D 상태로 구도 상태 모델을 만든다. 손을 떼거나 막대에서 바꾼 카메라·구도 목록은 바로 문서에 넣어 저장한다.
  func makeWorldFraming(for document: WorldDocument) -> WorldFramingModel {
    let (w, h) = document.canvasSize
    let framing = WorldFramingModel(
      state: document.resolvedBlockWorld, canvasSize: CGSize(width: w, height: h))
    framing.onCommit = { [weak self] state in self?.blockWorldChanged(state) }
    return framing
  }

  // `world`는 밖에서 바꿀 수 없어서 열린 문서(`page`)로 바꿔 넣는다.
  private func blockWorldChanged(_ state: WorldSketchState) {
    guard var document = world, document.blockWorld != state else { return }
    document.blockWorld = state
    page = document
    documentChanged()
  }

  /// 「이 구도로 그리기」 — 지금 카메라를 고정하고, 그 시점의 선을 캔버스 크기 가이드로 다시 그린 뒤 펜슬로 그린다.
  func startDrawingWorld() {
    guard isFramingWorld else { return }
    // 옮겨 가는 중이거나 손동작이 막 끝난 카메라를 먼저 문서에 넣는다.
    worldFraming?.finishTransition()
    worldFraming?.commitLive()
    guard var document = world else { return }
    if let framing = worldFraming { document.blockWorld = framing.state }
    document.mode = .drawing
    page = document
    documentChanged()
    refreshGuide()
    // 구도 상태의 프레임과 같은 자리에 캔버스를 둔다.
    canvasView?.fit()
  }

  /// 그리기 → 구도(상태 전환의 「구도」). 그린 그림이 있으면 화면이 먼저 묻는다(`sceneHasDrawing()`).
  /// 3D로 구도를 잡은 적 없는 문서(옛 문서·참고 그림에서 시작한 문서)는 빈 땅에서 시작한다.
  func reframeWorld() {
    guard var document = world, !document.isFraming else { return }
    settleStroke()
    document.blockWorld = document.resolvedBlockWorld
    document.mode = .framing
    page = document
    worldFraming = makeWorldFraming(for: document)
    documentChanged()
  }
}
