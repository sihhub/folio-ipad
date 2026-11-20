import FolioCore
import Observation
import SwiftUI
import UIKit

/// 참고 스케치의 큰 그림 하나(명세 6단계 「참고 스케치」 표). 그 탭의 선을 겹치고 손으로 고친다. 고친 값은 그림 폴더에 저장하고,
/// 닫을 때 카드의 선을 다시 그린다.
/// - 캐릭터: 그림 속 사람 하나 — 그 사람 둘레를 크게 보이고 관절·등신 눈금을 고친다.
/// - 미술: 지평선·소실점을 고친다.
/// - 메카·소품: 크게 보기만 한다.
/// - 장면: 구도선 종류·지평선·주인공 자리를 고친다. 사람 뼈대는 보기만 한다(사람은 캐릭터 참고에서 고친다).
@Observable
final class ReferenceViewerModel: Identifiable {
  let image: ReferenceImage
  let bookID: String
  let kind: ReferenceKind
  /// 캐릭터: 고른 사람(`figures.json`의 순서).
  let person: Int?
  @ObservationIgnored let store: ReferenceStore
  /// 큰 그림을 읽으면 바꾼다.
  private(set) var display: UIImage?
  private(set) var reading: CompositionReading?
  private(set) var isReading = false
  private(set) var failure: String?
  @ObservationIgnored private var saveTask: Task<Void, Never>?
  private(set) var figures: PictureFigures?
  /// 캐릭터: 고른 사람의 인물 읽기(고치는 값).
  private(set) var pose: PoseReading?
  /// 지금 관절에 가장 가까운 포즈. 끌기를 마칠 때마다 다시 고른다 — 모션마다 마네킹을 세워 보므로 끄는 동안에는 쉰다.
  private(set) var motionMatch: MotionMatch?
  @ObservationIgnored private var poseSaveTask: Task<Void, Never>?
  /// 손으로 고친 적이 있는지 — 닫을 때 카드의 선을 다시 그린다.
  private(set) var edited = false
  /// 캐릭터: 크게 보일 자리(그림 비율). 여는 때의 사람 둘레로 정해 두고, 관절을 끌어도 움직이지 않는다.
  let focus: CGRect?

  /// 보기 화면에 띄울 그림의 긴 변(px). 13인치 화면을 채우고도 남는다.
  static let displaySide = 2732

  init(
    image: ReferenceImage, bookID: String, store: ReferenceStore, figures: PictureFigures?,
    person: Int? = nil
  ) {
    self.image = image
    self.bookID = bookID
    self.store = store
    kind = image.kind ?? .story
    self.figures = figures
    self.person = person
    if let person, let figures, figures.figures.indices.contains(person) {
      let box = figureCardBox(figures.figures[person].box, aspect: figures.aspect)
      // 카드보다 조금 넓게 — 그림 밖으로 잘린 팔다리를 짐작해 찍을 자리를 남긴다.
      focus = box.insetBy(dx: -box.width * 0.15, dy: -box.height * 0.1)
        .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
      pose = figures.people[person]
    } else {
      focus = nil
    }
  }

  var composition: ReadComposition? { reading?.current }

  func load() async {
    guard let url = await store.originalURL(bookID: bookID, id: image.id) else {
      failure = "그림 파일을 찾지 못했습니다"
      return
    }
    // 사람 둘레를 크게 보일 때는 그만큼 큰 그림이 있어야 흐리지 않다.
    let fraction = focus.map { max($0.width, $0.height) } ?? 1
    let side = min(Int(Double(Self.displaySide) / max(fraction, 0.25)), 4096)
    if let big = await Task.detached(
      priority: .userInitiated,
      operation: { () -> UIImage? in
        ReferenceImageIO.image(url: url, maxPixel: side).map { UIImage(cgImage: $0) }
      }
    ).value {
      display = big
    }
    rematch()
    guard kind == .world || kind == .story else { return }
    if figures == nil { figures = await store.figures(bookID: bookID, id: image.id) }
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

  // MARK: 구도 고치기(세계관 · 장면)

  /// 끄는 동안 — 화면만 바꾸고, 손을 떼면 `commit`으로 저장한다.
  func update(_ change: (inout ReadComposition) -> Void) {
    guard var current = reading?.current else { return }
    change(&current)
    guard current != reading?.current else { return }
    reading?.current = current
  }

  func commit() {
    edited = true
    saveSoon()
  }

  func setGrid(_ grid: CompositionGrid) {
    update { $0.grid = grid }
    if reading?.hiddenOverlays.contains(.grid) == true { reading?.hiddenOverlays.remove(.grid) }
    commit()
  }

  /// 겹침 켜고 끄기는 카드의 선과 상관없다(카드에는 늘 다 그린다).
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
    commit()
  }

  /// 「지평선 정하기」 — 찾지 못한 지평선을 가운데에 놓고 끌어 옮긴다.
  func addHorizon() {
    update { c in
      if c.horizon == nil { c.horizon = HorizonLine(height: 0.5) }
    }
    if reading?.hiddenOverlays.contains(.horizon) == true {
      reading?.hiddenOverlays.remove(.horizon)
    }
    commit()
  }

  /// 잘못 찾은 소실점을 모두 지운다. 건물 선은 남기되 소실점 쪽으로 늘이지 않는다.
  func clearVanishingPoints() {
    update { c in
      c.vanishingPoints = []
      c.buildingLines = c.buildingLines?.map { BuildingLine(a: $0.a, b: $0.b, vanishingPoint: nil) }
    }
    commit()
  }

  /// 「자동으로 되돌리기」 — 끌어 고친 값과 바꾼 구도선을 처음 읽은 값으로.
  func resetToDetected() {
    guard let detected = reading?.detected else { return }
    reading?.current = detected
    commit()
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

  // MARK: 사람 고치기(캐릭터)

  /// 끄는 동안 — 화면만 바꾸고, 손을 떼면 `commitPose`로 저장한다.
  func updatePose(_ change: (inout PoseReading) -> Void) {
    guard var current = pose else { return }
    change(&current)
    guard current != pose else { return }
    pose = current
  }

  func commitPose() {
    edited = true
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

  /// 카드와 같은 계산(`PoseReading.motionMatch`)으로 가장 가까운 포즈를 고른다.
  private func rematch() {
    motionMatch = pose?.motionMatch()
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
    poseSaveTask = nil
    guard let pose, let person, var figures else { return }
    figures.update(person, to: pose)
    self.figures = figures
    do {
      try await store.saveFigures(figures, bookID: bookID, id: image.id)
    } catch {
      failure = "고친 관절을 저장하지 못했습니다"
    }
  }

  // MARK: 이 구도로 시작하기

  /// 켜 둔 겹침만 새 스케치에 가져간다(구도선은 스케치 자신의 구도선으로 깔린다).
  var guide: ReferenceGuide? {
    guard let reading else { return nil }
    var shows = Set(ReferenceOverlay.allCases).subtracting(reading.hiddenOverlays)
    shows.subtract([.grid, .people])
    return ReferenceGuide(name: image.name, composition: reading.current, shows: shows)
  }

  /// 장면: 그림에 사람이 있으면 가장 큰 사람의 가장 가까운 포즈로 마네킹을 세운다(명세 「이 구도로 시작하기」).
  var startingPose: DrawnFigure? { kind == .story ? figures?.figures.first : nil }
}
