import CoreGraphics
import FolioCore

/// 세계관 스케치의 2D 원근 격자 고치기(명세 5단계 「원근 격자」). 3D 세계로 구도를 잡지 않은 문서(빈 캔버스, 참고 그림에서 시작한 것)에
/// 깔린다. 고치는 동안에는 캔버스 위 손동작이 지평선·소실점을 끌고 그림은 그려지지 않는다.
extension EditorModel {
  /// 원근 격자를 깔 수 있는 문서인지.
  var canEditPerspective: Bool { world?.resolvedPerspective != nil && !isFramingWorld }

  /// 지금 격자 — 끄는 중이면 끄는 값.
  var perspectiveGrid: PerspectiveGrid? { livePerspective ?? world?.resolvedPerspective }

  func setEditingPerspective(_ on: Bool) {
    guard !on || canEditPerspective, on != isEditingPerspective else { return }
    settleStroke()
    if livePerspective != nil { commitPerspective() }
    isEditingPerspective = on
    // 고치는 동안 화면 위 겹침이 캔버스와 같은 자리에 오도록, 들어갈 때 캔버스를 화면에 맞춘다(겹침은 확대·이동을 따라가지 않는다).
    if on { canvasView?.fit() }
    refreshGuide()
  }

  /// 끄는 동안 — 화면 위 겹침만 바뀐다.
  func dragPerspective(_ grid: PerspectiveGrid) {
    livePerspective = grid
  }

  /// 손을 뗐을 때나 막대에서 바꿨을 때 — 문서에 넣고 저장한다. 고치는 중이 아니면 가이드도 다시 그린다.
  func commitPerspective(_ grid: PerspectiveGrid? = nil) {
    guard var document = world, let grid = grid ?? livePerspective else { return }
    livePerspective = nil
    guard document.perspective != grid else { return }
    document.perspective = grid
    page = document
    documentChanged()
    if !isEditingPerspective { refreshGuide() }
  }

  func changePerspective(_ change: (inout PerspectiveGrid) -> Void) {
    guard var grid = perspectiveGrid else { return }
    change(&grid)
    commitPerspective(grid)
  }
}
