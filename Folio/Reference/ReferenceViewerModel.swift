import FolioCore
import Observation
import SwiftUI
import UIKit

/// 참고 스케치의 큰 그림 하나(명세 6단계 「참고 스케치」 표). 고친 값은 그림 폴더에 저장하고, 닫을 때 카드의 선을 다시 그린다.
/// - 캐릭터: 그림 전체를 크게 본다(읽지 않는다). 「트레이싱」 · 「모작하기」로 모작 문서를 만든다(11단계).
/// - 미술 · 물건: 크게 보기만 한다.
/// - 장면: 구도선 종류·지평선·주인공 자리를 고친다. 사람 뼈대는 보기만 한다.
@Observable
final class ReferenceViewerModel: Identifiable {
  let image: ReferenceImage
  let bookID: String
  let kind: ReferenceKind
  @ObservationIgnored let store: ReferenceStore
  /// 큰 그림을 읽으면 바꾼다.
  private(set) var display: UIImage?
  private(set) var reading: CompositionReading?
  private(set) var isReading = false
  private(set) var failure: String?
  @ObservationIgnored private var saveTask: Task<Void, Never>?
  private(set) var figures: PictureFigures?
  /// 손으로 고친 적이 있는지 — 닫을 때 카드의 선을 다시 그린다.
  private(set) var edited = false

  /// 보기 화면에 띄울 그림의 긴 변(px). 13인치 화면을 채우고도 남는다.
  static let displaySide = 2732

  init(image: ReferenceImage, bookID: String, store: ReferenceStore, figures: PictureFigures?) {
    self.image = image
    self.bookID = bookID
    self.store = store
    kind = image.kind ?? .story
    self.figures = figures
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
    guard kind == .story else { return }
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
    guard let reading else { return }
    do {
      try await store.saveReading(reading, bookID: bookID, id: image.id)
    } catch {
      failure = "읽은 구도를 저장하지 못했습니다"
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
