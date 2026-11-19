import FolioCore
import Foundation
import Observation
import QuartzCore

/// 세계관 스케치의 구도 상태(명세 5단계 「카메라」). 저장할 상태(`WorldSketchState`)를 들고, 화면(`WorldFramingView`)이
/// 손동작·조이스틱으로 바꾸는 카메라를 받는다. 아래 막대(걷기·돌기, 렌즈, 추천 구도, 구도 저장, 「이 구도로 그리기」)는
/// 이 모델의 함수를 부르면 된다.
@Observable
final class WorldFramingModel {
  /// 문서에 저장할 상태. 손동작 중에는 바뀌지 않고, 손을 떼거나 옮겨 가기가 끝날 때 한 번 바뀐다.
  private(set) var state: WorldSketchState
  private(set) var world: World
  /// 「이 구도로 그리기」로 굳힐 캔버스 크기(px). 세계관 스케치를 만들 때 고른 화면 비율의 크기다.
  let canvasSize: CGSize
  /// 상태가 바뀌어 저장해야 할 때(손을 뗐을 때, 옮겨 가기가 끝났을 때, 렌즈·구도 목록을 바꿨을 때).
  @ObservationIgnored var onCommit: ((WorldSketchState) -> Void)?
  /// 화면이 지금 그리는 카메라. 손동작 중에는 `state.camera`보다 앞선다.
  @ObservationIgnored private(set) var live: WorldCameraState
  @ObservationIgnored private var transition: (move: WorldCameraTransition, start: CFTimeInterval)?
  /// 그릴 것이 바뀌었을 때 화면에 알린다.
  @ObservationIgnored var onLiveChange: (() -> Void)?

  init(state: WorldSketchState, canvasSize: CGSize) {
    self.state = state
    world = state.resolvedWorld
    live = state.camera
    self.canvasSize = canvasSize
  }

  var control: WorldControl { WorldControl(world: world) }
  var navigation: WorldNavigation { state.navigation }
  var lens: Lens { state.camera.lens }
  var isMoving: Bool { transition != nil }

  // MARK: 막대에서 부르는 것

  func setNavigation(_ navigation: WorldNavigation) {
    guard state.navigation != navigation else { return }
    finishTransition()
    state.navigation = navigation
    onCommit?(state)
    onLiveChange?()
  }

  /// 렌즈를 바꾼다. 카메라는 제자리에서 화각만 바뀐다.
  func setLens(_ lens: Lens) {
    finishTransition()
    guard live.lens != lens else { return }
    setLive(control.changeLens(live, to: lens), commit: true)
  }

  /// 다른 기본 세계로 바꾼다. 저장한 구도는 그 세계 안에서 잡은 것이라 함께 비운다.
  func selectWorld(_ world: World) {
    guard world.id != self.world.id else { return }
    transition = nil
    self.world = world
    state = WorldSketchState(world: world.id, camera: world.start, navigation: state.navigation)
    live = state.camera
    onCommit?(state)
    onLiveChange?()
  }

  /// 추천 구도·저장한 구도로 부드럽게 옮겨 간다.
  func go(to shot: WorldShot) {
    finishTransition()
    transition = (
      WorldCameraTransition(from: live, to: shot.camera, ceiling: world.ceiling),
      CACurrentMediaTime()
    )
    onLiveChange?()
  }

  /// 「구도 저장」: 지금 카메라에 이름을 붙여 남긴다. 이름이 비면 「구도 N」.
  @discardableResult
  func saveShot(named name: String? = nil) -> WorldShot {
    finishTransition()
    state.camera = live
    let shot = state.saveShot(named: name)
    onCommit?(state)
    return shot
  }

  func removeShot(_ id: String) {
    state.removeShot(id)
    onCommit?(state)
  }

  func renameShot(_ id: String, to name: String) {
    state.renameShot(id, to: name)
    onCommit?(state)
  }

  /// 「이 구도로 그리기」: 지금 카메라를 굳히고 그 시점의 선을 캔버스 크기 가이드로 그린다.
  func fixGuide() async -> (rgba: [UInt8], width: Int, height: Int) {
    finishTransition()
    if state.camera != live {
      state.camera = live
      onCommit?(state)
    }
    let (world, camera, size) = (world, state.camera, canvasSize)
    return await Task.detached(priority: .userInitiated) {
      WorldGuideImage.render(world: world, camera: camera, canvasSize: size)
    }.value
  }

  // MARK: 화면에서 부르는 것

  /// 이 시각에 그릴 시점. 옮겨 가는 중이면 그 사이 값이고, 다 갔으면 그 구도를 상태에 넣는다.
  func viewpoint(at time: CFTimeInterval) -> WorldViewpoint {
    guard let (move, start) = transition else { return live.viewpoint }
    let t = time - start
    if move.isFinished(at: t) {
      transition = nil
      setLive(move.to, commit: true)
      return live.viewpoint
    }
    return move.viewpoint(at: t)
  }

  /// 손을 대면 옮겨 가기는 그 끝 구도로 바로 간다 — 중간 화각은 렌즈 셋 가운데 하나가 아니라 상태로 남길 수 없어서.
  func finishTransition() {
    guard let (move, _) = transition else { return }
    transition = nil
    setLive(move.to, commit: true)
  }

  func setLive(_ camera: WorldCameraState, commit: Bool) {
    live = camera
    if commit, state.camera != camera {
      state.camera = camera
      onCommit?(state)
    }
    onLiveChange?()
  }

  func commitLive() {
    guard state.camera != live else { return }
    state.camera = live
    onCommit?(state)
  }
}

extension WorldNavigation {
  /// 펜슬·손가락이 지금 하는 일(명세 「화면 구성」의 안내 한 줄).
  var hint: String {
    switch self {
    case .walk: "조이스틱으로 걷고, 끌어서 고개를 돌립니다 · 두 손가락 위아래로 눈높이"
    case .orbit: "끌어서 가운데 지점을 돕니다 · 두 손가락으로 가까이·옮기기·기울이기"
    }
  }
}
