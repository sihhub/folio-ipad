import FolioCore
import Observation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 지금 책의 참고 그림(명세 6단계 「참고 스케치」 · 「담기」 · 「읽기」). 그림은 사용자가 직접 담는다 — 앱이 인터넷에서 모아 오지 않는다.
/// 카드에 선을 그으려고 그림마다 뒤에서 읽는다. 읽기는 이 모델이 쥐고 있어 다른 화면으로 가도 이어진다.
@Observable
final class ReferenceLibraryModel {
  @ObservationIgnored let store = ReferenceStore()
  private(set) var bookID: String?
  /// 모든 종류, 최근 담은 것이 먼저.
  private(set) var images: [ReferenceImage] = []
  private(set) var figures: [String: PictureFigures] = [:]
  private(set) var readings: [String: CompositionReading] = [:]
  /// 종류를 알고 그 종류의 카드까지 그린 그림.
  private(set) var readIDs: Set<String> = []
  /// 카드 그림을 다시 그린 횟수 — 카드 화면이 새 그림을 읽게.
  private(set) var cardStamps: [String: Int] = [:]
  private(set) var activeReads = 0
  private(set) var isAdding = false
  /// 위쪽 「담기」 메뉴가 띄우는 고르기. 참고 스케치 화면이 이 값으로 사진·파일 고르기를 띄운다.
  var pickingPhotos = false
  var pickingFiles = false
  @ObservationIgnored private var queue: [String] = []
  /// 손으로 고쳐 카드를 다시 그릴 그림.
  @ObservationIgnored private var redraw: Set<String> = []
  /// 이미 있는 결과를 읽어 본 그림.
  @ObservationIgnored private var examined: Set<String> = []
  /// 책을 바꾸면 늘린다 — 앞 책의 읽기 결과가 새 책에 섞이지 않게.
  @ObservationIgnored private var generation = 0
  /// 이 책의 참고 스케치를 연 적이 있는지와 그 탭 — 저장된 결과를 다 본 뒤에도 안 읽은 그림을 읽기 시작하려고.
  @ObservationIgnored private var readingKind: ReferenceKind?
  /// 지금 읽고 있는 그림 — 줄에 다시 넣지 않게.
  @ObservationIgnored private var inFlight: Set<String> = []

  /// 한 번에 읽는 그림 수. 구도 읽기(직선 찾기)가 CPU를 쓰므로 둘이면 iPad에서 거의 두 배 빠르고, 그리기를 막지 않는다.
  static let concurrentReads = 2

  /// 책을 열 때. 다른 책이면 비우고 다시 읽는다.
  func load(bookID: String) async {
    if self.bookID != bookID {
      self.bookID = bookID
      generation += 1
      images = []
      figures = [:]
      readings = [:]
      readIDs = []
      cardStamps = [:]
      queue = []
      redraw = []
      examined = []
      readingKind = nil
    }
    await refresh()
  }

  func refresh() async {
    guard let bookID else { return }
    let found = await store.references(bookID: bookID)
    guard self.bookID == bookID else { return }
    images = found
    let ids = Set(found.map(\.id))
    figures = figures.filter { ids.contains($0.key) }
    readings = readings.filter { ids.contains($0.key) }
    readIDs.formIntersection(ids)
    examined.formIntersection(ids)
    queue.removeAll { !ids.contains($0) }
    await examine(found.filter { !examined.contains($0.id) })
  }

  /// 이미 읽어 둔 결과를 불러온다(읽지는 않는다).
  private func examine(_ list: [ReferenceImage]) async {
    guard let bookID else { return }
    let gen = generation
    for image in list {
      let saved = await store.saved(image, bookID: bookID)
      guard gen == generation else { return }
      examined.insert(image.id)
      if let f = saved.figures { figures[image.id] = f }
      if let r = saved.reading { readings[image.id] = r }
      if saved.cardsReady { readIDs.insert(image.id) }
    }
    if let readingKind { startReading(prioritizing: readingKind) }
  }

  // MARK: 읽기

  /// 참고 스케치를 열 때 — 아직 안 읽은 그림을 모두 읽기 시작한다. 지금 탭의 그림, 아직 나누지 않은 그림, 나머지 순서다.
  func startReading(prioritizing kind: ReferenceKind) {
    readingKind = kind
    // 저장된 결과를 아직 보지 않은 그림은 다 본 뒤에(`examine`) 고른다.
    let unread = images.filter { examined.contains($0.id) && !readIDs.contains($0.id) }
    let order =
      unread.filter { $0.kind == kind } + unread.filter { $0.kind == nil }
      + unread.filter { $0.kind != nil && $0.kind != kind }
    // 다른 탭에서 열었던 줄은 이 탭의 그림이 먼저 오게 다시 짠다(고친 카드 다시 그리기는 맨 앞에 둔다).
    let ids = Set(order.map(\.id))
    queue = queue.filter { redraw.contains($0) || !ids.contains($0) }
    enqueue(order.map(\.id))
  }

  /// 그림 N장 중 M장 — 읽는 동안만.
  var progress: (read: Int, total: Int)? {
    activeReads > 0 ? (readIDs.count, images.count) : nil
  }

  private func enqueue(_ ids: [String], first: Bool = false) {
    let fresh = ids.filter {
      !queue.contains($0) && (!inFlight.contains($0) || redraw.contains($0))
    }
    queue = first ? fresh + queue : queue + fresh
    while activeReads < Self.concurrentReads, !queue.isEmpty {
      activeReads += 1
      Task { await drain() }
    }
  }

  /// 책을 바꾸면 줄도 새 책의 것으로 바뀌므로, 일꾼은 책과 상관없이 줄이 빌 때까지 꺼내 읽는다.
  private func drain() async {
    while !queue.isEmpty {
      let id = queue.removeFirst()
      inFlight.insert(id)
      await read(id)
      inFlight.remove(id)
    }
    activeReads -= 1
  }

  private func read(_ id: String) async {
    let gen = generation
    guard let bookID, let image = images.first(where: { $0.id == id }) else { return }
    let force = redraw.remove(id) != nil
    let prepared = await ReferencePreparer.prepare(
      image, bookID: bookID, store: store, redraw: force)
    guard gen == generation, let prepared else { return }
    if let i = images.firstIndex(where: { $0.id == id }) { images[i].kind = prepared.kind }
    figures[id] = prepared.figures
    readings[id] = prepared.reading
    readIDs.insert(id)
    cardStamps[id, default: 0] += 1
  }

  /// 큰 그림에서 손으로 고친 뒤 — 고친 값으로 카드의 선을 다시 그린다. 다시 그리는 동안에도 옛 카드는 그대로 둔다.
  func didEdit(_ id: String) {
    redraw.insert(id)
    enqueue([id], first: true)
  }

  // MARK: 카드

  /// 캐릭터 참고 스케치의 카드: 그림 속 사람 하나.
  struct FigureCard: Identifiable {
    let image: ReferenceImage
    let index: Int
    let figure: DrawnFigure
    /// 「약 N등신」 — 손으로 눈금을 끌어 잰 사람만(`PoseReading.measuredHeads`).
    let heads: Double?
    /// 카드 그림의 가로 ÷ 세로.
    let aspect: Double

    var id: String { "\(image.id)/\(index)" }
  }

  var figureCards: [FigureCard] {
    images.filter { $0.kind == .character && readIDs.contains($0.id) }.flatMap {
      image -> [FigureCard] in
      guard let f = figures[image.id] else { return [] }
      return zip(f.figures, f.people).enumerated().map { index, pair in
        let box = figureCardBox(pair.0.box, aspect: f.aspect)
        return FigureCard(
          image: image, index: index, figure: pair.0, heads: pair.1.measuredHeads,
          aspect: box.height > 0 ? box.width * f.aspect / box.height : 1)
      }
    }
  }

  /// 미술·메카·소품·장면 참고 스케치의 카드: 담은 순서(최근 것이 먼저).
  func pictures(_ kind: ReferenceKind) -> [ReferenceImage] {
    images.filter { $0.kind == kind && readIDs.contains($0.id) }
  }

  /// 카드 그림 파일. 그림 폴더 이름은 정해져 있어 저장소에 묻지 않고 바로 만든다. 메카·소품은 선을 긋지 않아 담을 때 만든
  /// 작은 그림을 그대로 쓴다.
  func cardURL(_ image: ReferenceImage, figure index: Int? = nil) -> URL? {
    guard let bookID, let kind = image.kind,
      let base = store.folder.referenceDir(bookID: bookID, id: image.id)
    else { return nil }
    guard kind.isRead else { return base.appending(path: ReferenceImage.thumbnailFileName) }
    let name =
      index.map(ReferenceImage.figureCardFileName) ?? ReferenceImage.cardFileName(kind)
    return base.appending(path: name)
  }

  // MARK: 담기

  /// 담은 결과를 한 줄로(알림에 띄운다). 아무것도 없으면 nil.
  private func describe(_ summary: ReferenceStore.ImportSummary) -> String? {
    guard !summary.isEmpty else { return nil }
    var parts: [String] = []
    if !summary.added.isEmpty { parts.append("참고 그림 \(summary.added.count)장을 담았습니다") }
    if summary.duplicates > 0 { parts.append("이미 담긴 그림 \(summary.duplicates)장은 건너뛰었습니다") }
    if !summary.failed.isEmpty { parts.append("그림 \(summary.failed.count)장은 읽지 못했습니다") }
    return parts.joined(separator: " · ")
  }

  private func record(
    _ outcome: ReferenceStore.AddOutcome, into summary: inout ReferenceStore.ImportSummary,
    name: String
  ) {
    switch outcome {
    case .added(let image): summary.added.append(image.id)
    case .duplicate: summary.duplicates += 1
    case .unreadable: summary.failed.append(name)
    }
  }

  private func adding(
    _ work: (String, inout ReferenceStore.ImportSummary) async -> Void
  ) async -> String? {
    guard let bookID else { return nil }
    isAdding = true
    defer { isAdding = false }
    var summary = ReferenceStore.ImportSummary()
    await work(bookID, &summary)
    await didAdd(summary.added)
    return describe(summary)
  }

  /// 담은 그림은 뒤에서 한 장씩 읽는다(명세 「읽기」). 참고 스케치를 연 적이 없어도.
  func didAdd(_ ids: [String]) async {
    await refresh()
    enqueue(ids, first: true)
  }

  /// 사진 앱에서 여러 장.
  func add(photos items: [PhotosPickerItem], kind: ReferenceKind) async -> String? {
    await adding { bookID, summary in
      for item in items {
        guard let data = try? await item.loadTransferable(type: Data.self) else {
          summary.failed.append("사진")
          continue
        }
        record(
          await store.add(data, suggestedName: nil, bookID: bookID, kind: kind), into: &summary,
          name: "사진")
      }
    }
  }

  /// 파일 앱에서 여러 장.
  func add(files urls: [URL], kind: ReferenceKind) async -> String? {
    await adding { bookID, summary in
      for url in urls {
        record(
          await store.importFile(at: url, into: bookID, kind: kind), into: &summary,
          name: url.lastPathComponent)
      }
    }
  }

  /// 붙여넣기·끌어다 놓기.
  func add(providers: [NSItemProvider], kind: ReferenceKind) async -> String? {
    await adding { bookID, summary in
      for provider in providers
      where provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
        let name = provider.suggestedName
        guard let data = await Self.imageData(provider) else {
          summary.failed.append(name ?? "그림")
          continue
        }
        record(
          await store.add(data, suggestedName: name, bookID: bookID, kind: kind), into: &summary,
          name: name ?? "그림")
      }
    }
  }

  private static func imageData(_ provider: NSItemProvider) async -> Data? {
    await withCheckedContinuation { continuation in
      _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
        continuation.resume(returning: data)
      }
    }
  }

  // MARK: 이름 · 옮기기 · 삭제

  func rename(_ image: ReferenceImage, to name: String) async -> String? {
    guard let bookID else { return nil }
    guard let name = SceneDocument.cleanedName(name) else { return "이름을 적어 주세요" }
    do {
      try await store.rename(bookID: bookID, id: image.id, to: name)
    } catch {
      return "이름을 바꾸지 못했습니다: \(error.localizedDescription)"
    }
    await refresh()
    return nil
  }

  /// 「옮기기」 — 그 탭의 카드에 필요한 것을 읽고 선을 그린다.
  func move(_ image: ReferenceImage, to kind: ReferenceKind) async -> String? {
    guard let bookID, image.kind != kind else { return nil }
    do {
      try await store.setKind(kind, bookID: bookID, id: image.id)
    } catch {
      return "옮기지 못했습니다: \(error.localizedDescription)"
    }
    if let i = images.firstIndex(where: { $0.id == image.id }) { images[i].kind = kind }
    readIDs.remove(image.id)
    enqueue([image.id], first: true)
    return nil
  }

  /// 그 탭의 그림 수(카드 수가 아니라 담은 그림 수, 아직 읽는 중인 것도 센다). 「모두 지우기」 확인에 보인다.
  func count(_ kind: ReferenceKind) -> Int {
    images.filter { $0.kind == kind }.count
  }

  /// 「이 탭의 참고 그림 모두 지우기」(명세 「담기」). 다른 탭의 그림은 그대로다. 읽는 중인 그림은 쓰기 전에 폴더가 있는지 보므로
  /// (`ReferenceStore.write`) 지운 그림의 결과가 다시 생기지 않는다.
  /// 알림에 띄울 한 줄을 돌려준다.
  func deleteAll(_ kind: ReferenceKind) async -> String? {
    guard let bookID else { return nil }
    let line: String
    do {
      let count = try await store.deleteAll(bookID: bookID, kind: kind)
      line = count > 0 ? "\(kind.label) 참고 그림 \(count)장을 지웠습니다" : "지울 그림이 없습니다"
    } catch {
      line = "다 지우지 못했습니다: \(error.localizedDescription)"
    }
    await refresh()
    return line
  }

  /// 그림을 지우면 그 그림의 카드도 사라진다(카드 그림과 읽기 결과는 그림 폴더 안에 있다).
  func delete(_ image: ReferenceImage) async -> String? {
    guard let bookID else { return nil }
    do {
      try await store.delete(bookID: bookID, id: image.id)
    } catch {
      return "지우지 못했습니다: \(error.localizedDescription)"
    }
    await refresh()
    return nil
  }
}

/// 그림 한 장의 카드를 준비한다: 이미 있는 결과는 그대로 쓰고, 모자란 것만 읽고, 카드 그림을 그려 저장한다.
/// 무거운 일(Vision·직선 찾기·그리기)은 메인 스레드 밖에서 한다.
nonisolated enum ReferencePreparer {
  struct Prepared: Sendable {
    var kind: ReferenceKind
    var figures: PictureFigures?
    var reading: CompositionReading?
  }

  static func prepare(
    _ image: ReferenceImage, bookID: String, store: ReferenceStore, redraw: Bool
  ) async -> Prepared? {
    let id = image.id
    guard let url = await store.originalURL(bookID: bookID, id: id) else { return nil }
    let saved = await store.saved(image, bookID: bookID)
    if let kind = image.kind, saved.cardsReady, !redraw || !kind.isRead {
      return Prepared(kind: kind, figures: saved.figures, reading: saved.reading)
    }
    var kind = image.kind
    var figures = saved.figures
    var reading = saved.reading
    let needsReading =
      kind == nil || (figures == nil && kind != .world) || (reading == nil && kind != .character)
    if needsReading {
      let (hasFigures, hasReading, known) = (figures != nil, reading != nil, kind)
      // 옛 규칙으로 읽은 사람들은 이미 「참고」 탭 시절의 인물을 옮겨 둔 것이라 그쪽을 쓴다.
      let outdated = figures == nil ? await store.outdatedFigures(bookID: bookID, id: id) : nil
      let legacy =
        figures == nil && outdated == nil ? await store.legacyPose(bookID: bookID, id: id) : nil
      guard
        let result = await Task.detached(
          priority: .utility,
          operation: {
            ReferenceReader.read(
              imageAt: url, kind: known, hasFigures: hasFigures, hasReading: hasReading)
          }
        ).value
      else { return nil }
      if kind == nil {
        // 「참고」 탭 시절의 그림과 자동으로 나눌 그림 — 그림 파일과 읽기 결과는 그대로 두고 종류만 적는다.
        try? await store.setKind(result.kind, bookID: bookID, id: id)
        kind = result.kind
      }
      if var new = result.figures, figures == nil {
        if let legacy { new.adopt(legacy: legacy) }
        if let outdated { new.adopt(outdated: outdated) }
        try? await store.saveFigures(new, bookID: bookID, id: id)
        figures = new
      }
      if let new = result.reading, reading == nil {
        try? await store.saveReading(new, bookID: bookID, id: id)
        reading = new
      }
    }
    guard let kind else { return nil }
    let (f, r) = (figures, reading)
    let cards = await Task.detached(priority: .utility) {
      drawCards(kind: kind, url: url, figures: f, reading: r)
    }.value
    for (name, data) in cards {
      try? await store.writeCard(data, named: name, bookID: bookID, id: id)
    }
    return Prepared(kind: kind, figures: figures, reading: reading)
  }

  private static func drawCards(
    kind: ReferenceKind, url: URL, figures: PictureFigures?, reading: CompositionReading?
  ) -> [(String, Data)] {
    switch kind {
    case .character:
      guard let figures else { return [] }
      return ReferenceCards.figureCards(url: url, figures: figures).enumerated().compactMap {
        index, data in data.map { (ReferenceImage.figureCardFileName(index), $0) }
      }
    case .world, .story:
      guard let reading,
        let data = ReferenceCards.pictureCard(
          url: url, kind: kind, reading: reading, figures: figures)
      else { return [] }
      return [(ReferenceImage.cardFileName(kind), data)]
    case .mecha, .prop:
      return []
    }
  }
}

#if DEBUG
  extension ReferenceLibraryModel {
    /// 시연 화면(`ScreenDemo`)이 찍어도 되는지: 참고 스케치를 열었고, 저장된 결과를 다 봤고, 읽을 그림이 남지 않았다.
    var demoSettled: Bool {
      readingKind != nil && activeReads == 0 && queue.isEmpty && examined.count == images.count
    }
  }
#endif
