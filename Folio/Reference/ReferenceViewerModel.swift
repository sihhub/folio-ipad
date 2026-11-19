import FolioCore
import Observation
import SwiftUI
import UIKit

/// 참고 그림 보기 화면 하나(명세 6단계 「구도 읽기」). 처음 열 때 구도를 읽어 그림 옆에 저장하고, 끌어 고친 값도 저장한다.
@Observable
final class ReferenceViewerModel: Identifiable {
  let image: ReferenceImage
  let bookID: String
  @ObservationIgnored let store: ReferenceStore
  /// 처음에는 썸네일, 큰 그림을 읽으면 바꾼다.
  private(set) var display: UIImage?
  private(set) var reading: CompositionReading?
  private(set) var isReading = false
  private(set) var failure: String?
  @ObservationIgnored private var saveTask: Task<Void, Never>?
  /// 인물 읽기(명세 「캐릭터 그림 읽기」). 「인물」로 처음 바꿀 때 읽는다.
  private(set) var pose: PoseReading?
  private(set) var isReadingPose = false
  /// 지금 관절에 가장 가까운 모션. 끌기를 마칠 때마다 다시 고른다 — 모션마다 마네킹을 세워 보므로 끄는 동안에는 쉰다.
  private(set) var motionMatch: MotionMatch?
  @ObservationIgnored private var poseSaveTask: Task<Void, Never>?

  /// 보기 화면에 띄울 그림의 긴 변(px). 13인치 화면을 채우고도 남는다.
  static let displaySide = 2732

  init(image: ReferenceImage, bookID: String, store: ReferenceStore, placeholder: UIImage?) {
    self.image = image
    self.bookID = bookID
    self.store = store
    display = placeholder
  }

  var composition: ReadComposition? { reading?.current }

  func load() async {
    guard let url = await store.originalURL(bookID: bookID, id: image.id) else {
      failure = "그림 파일을 찾지 못했습니다"
      return
    }
    let side = Self.displaySide
    if let big = await Task.detached(
      priority: .userInitiated,
      operation: { () -> UIImage? in
        ReferenceImageIO.image(url: url, maxPixel: side).map { UIImage(cgImage: $0) }
      }
    ).value {
      display = big
    }
    if let saved = await store.reading(bookID: bookID, id: image.id) {
      reading = saved
      return
    }
    isReading = true
    let read = await Task.detached(priority: .userInitiated) {
      CompositionReader.read(imageAt: url)
    }.value
    isReading = false
    guard let read else {
      failure = "구도를 읽지 못했습니다"
      return
    }
    reading = read
    saveSoon(delay: .zero)
  }

  // MARK: 고치기

  /// 끄는 동안 — 화면만 바꾸고, 손을 떼면 `commit`으로 저장한다.
  func update(_ change: (inout ReadComposition) -> Void) {
    guard var current = reading?.current else { return }
    change(&current)
    guard current != reading?.current else { return }
    reading?.current = current
  }

  func commit() { saveSoon() }

  func setGrid(_ grid: CompositionGrid) {
    update { $0.grid = grid }
    if reading?.hiddenOverlays.contains(.grid) == true { reading?.hiddenOverlays.remove(.grid) }
    saveSoon()
  }

  func toggle(_ overlay: ReferenceOverlay) {
    guard reading != nil else { return }
    if reading!.hiddenOverlays.contains(overlay) {
      reading!.hiddenOverlays.remove(overlay)
    } else {
      reading!.hiddenOverlays.insert(overlay)
    }
    saveSoon()
  }

  /// 「소실점 더하기」 — 찾지 못했거나 빠진 소실점을 손으로 찍는다. 지평선 위(없으면 가운데)에 놓고 끌어 옮긴다.
  func addVanishingPoint() {
    update { c in
      let y = c.horizon?.height(at: 0.5, aspect: c.aspect) ?? 0.5
      // 이미 가운데에 점이 있으면 겹치지 않게 조금 옆에 둔다.
      let taken = c.vanishingPoints.contains {
        abs($0.position.x - 0.5) < 0.05 && abs($0.position.y - y) < 0.05
      }
      c.vanishingPoints.append(VanishingPoint(position: CGPoint(x: taken ? 0.62 : 0.5, y: y)))
    }
    if reading?.hiddenOverlays.contains(.perspective) == true {
      reading?.hiddenOverlays.remove(.perspective)
    }
    saveSoon()
  }

  /// 「지평선 정하기」 — 찾지 못한 지평선을 가운데에 놓고 끌어 옮긴다.
  func addHorizon() {
    update { c in
      if c.horizon == nil { c.horizon = HorizonLine(height: 0.5) }
    }
    if reading?.hiddenOverlays.contains(.horizon) == true {
      reading?.hiddenOverlays.remove(.horizon)
    }
    saveSoon()
  }

  /// 잘못 찾은 소실점을 모두 지운다. 건물 선은 남기되 소실점 쪽으로 늘이지 않는다.
  func clearVanishingPoints() {
    update { c in
      c.vanishingPoints = []
      c.buildingLines = c.buildingLines?.map { BuildingLine(a: $0.a, b: $0.b, vanishingPoint: nil) }
    }
    saveSoon()
  }

  /// 「자동으로 되돌리기」 — 끌어 고친 값과 바꾼 구도선을 처음 읽은 값으로.
  func resetToDetected() {
    guard let detected = reading?.detected else { return }
    reading?.current = detected
    saveSoon()
  }

  private func saveSoon(delay: Duration = .milliseconds(400)) {
    saveTask?.cancel()
    saveTask = Task {
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled else { return }
      await saveNow()
    }
  }

  /// 닫을 때도 부른다 — 끌던 값을 잃지 않게.
  func saveNow() async {
    saveTask?.cancel()
    if poseSaveTask != nil { await savePoseNow() }
    guard let reading else { return }
    do {
      try await store.saveReading(reading, bookID: bookID, id: image.id)
    } catch {
      failure = "읽은 구도를 저장하지 못했습니다"
    }
  }

  // MARK: 캐릭터 그림 읽기

  func loadPose() async {
    guard pose == nil, !isReadingPose else { return }
    if let saved = await store.pose(bookID: bookID, id: image.id) {
      pose = saved
      rematch()
      return
    }
    guard let url = await store.originalURL(bookID: bookID, id: image.id) else { return }
    isReadingPose = true
    let read = await Task.detached(priority: .userInitiated) { PoseReader.read(imageAt: url) }
      .value
    isReadingPose = false
    guard let read else {
      failure = "인물을 읽지 못했습니다"
      return
    }
    pose = read
    rematch()
    savePoseSoon(delay: .zero)
  }

  /// 끄는 동안 — 화면만 바꾸고, 손을 떼면 `commitPose`로 저장한다.
  func updatePose(_ change: (inout PoseReading) -> Void) {
    guard var current = pose else { return }
    change(&current)
    guard current != pose else { return }
    pose = current
  }

  func commitPose() {
    rematch()
    savePoseSoon()
  }

  func toggle(_ overlay: FigureOverlay) {
    guard pose != nil else { return }
    if pose!.hiddenOverlays.contains(overlay) {
      pose!.hiddenOverlays.remove(overlay)
    } else {
      pose!.hiddenOverlays.insert(overlay)
    }
    savePoseSoon()
  }

  func resetPose() {
    pose?.reset()
    commitPose()
  }

  /// 구도 읽기가 짐작한 카메라 높이각·기울기로 마네킹을 보고, 잰 등신의 마네킹과 견준다.
  private func rematch() {
    guard let pose else {
      motionMatch = nil
      return
    }
    let c = reading?.current
    let pitch = c.flatMap { c in c.horizon.map { cameraPitch(horizon: $0, lens: c.lens) } } ?? 0
    let proportions =
      pose.measurement.map { ProportionSet.measured($0).proportions }
      ?? .defaults(heads: Format.headsDefault)
    motionMatch =
      motionMatches(
        pose.joints, aspect: pose.aspect, pitch: pitch, roll: c?.horizon?.tilt ?? 0,
        proportions: proportions
      ).first
  }

  private func savePoseSoon(delay: Duration = .milliseconds(400)) {
    poseSaveTask?.cancel()
    poseSaveTask = Task {
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled else { return }
      await savePoseNow()
    }
  }

  private func savePoseNow() async {
    poseSaveTask?.cancel()
    guard let pose else { return }
    do {
      try await store.savePose(pose, bookID: bookID, id: image.id)
    } catch {
      failure = "읽은 인물을 저장하지 못했습니다"
    }
  }

  /// 「이 자세로 시작하기」의 참고 구도: 읽은 구도에서 주인공 자리만 그림 속 사람 자리(머리 끝과 골반의 가운데 —
  /// 마네킹을 바라보는 점과 같은 곳)로 바꾼다. 그래야 마네킹이 그림 속 사람이 선 자리에 선다.
  var poseGuide: ReferenceGuide? {
    guard var guide, let pose else { return nil }
    let top = pose.marks[.headTop] ?? pose.joints[.nose]
    if let top, let root = pose.joints[.root] {
      guide.composition.subject = CGPoint(x: (top.x + root.x) / 2, y: (top.y + root.y) / 2)
    }
    return guide
  }

  // MARK: 이 구도로 시작하기

  /// 켜 둔 겹침만 새 스케치에 가져간다(구도선은 스케치 자신의 구도선으로 깔린다).
  var guide: ReferenceGuide? {
    guard let reading else { return nil }
    var shows = Set(ReferenceOverlay.allCases).subtracting(reading.hiddenOverlays)
    shows.remove(.grid)
    return ReferenceGuide(name: image.name, composition: reading.current, shows: shows)
  }
}
