import FolioCore
import Observation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 지금 책의 참고 그림(명세 6단계 「참고 스케치」 · 「담기」). 그림은 사용자가 직접 담는다 — 앱이 인터넷에서 모아 오지 않는다.
/// 그림은 분석하지 않고 그대로 카드로 쓴다. 탭을 모르는 그림(「가져오기」 맨 위 · 「Folio로 열기」 · 「참고」 탭 시절)만 뒤에서
/// 사람·장소를 찾아 탭으로 나눈다. 나누기는 이 모델이 쥐고 있어 다른 화면으로 가도 이어진다.
@Observable
final class ReferenceLibraryModel {
  @ObservationIgnored let store = ReferenceStore()
  private(set) var bookID: String?
  /// 모든 종류, 최근 담은 것이 먼저.
  private(set) var images: [ReferenceImage] = []
  private(set) var activeSorts = 0
  private(set) var isAdding = false
  /// 위쪽 「담기」 메뉴가 띄우는 고르기. 참고 스케치 화면이 이 값으로 사진·파일 고르기를 띄운다.
  var pickingPhotos = false
  var pickingFiles = false
  @ObservationIgnored private var queue: [String] = []
  /// 지금 나누는 그림 — 줄에 다시 넣지 않게.
  @ObservationIgnored private var inFlight: Set<String> = []
  /// 책을 바꾸면 늘린다 — 앞 책의 나누기 결과가 새 책에 섞이지 않게.
  @ObservationIgnored private var generation = 0

  /// 책을 열 때. 다른 책이면 비우고 다시 읽는다.
  func load(bookID: String) async {
    if self.bookID != bookID {
      self.bookID = bookID
      generation += 1
      images = []
      queue = []
    }
    await refresh()
  }

  /// 그림 목록을 다시 읽고, 탭을 모르는 그림을 나누기 시작한다.
  func refresh() async {
    guard let bookID else { return }
    let found = await store.references(bookID: bookID)
    guard self.bookID == bookID else { return }
    images = found
    let ids = Set(found.map(\.id))
    queue.removeAll { !ids.contains($0) }
    enqueue(found.filter { $0.kind == nil }.map(\.id))
  }

  // MARK: 자동으로 나누기

  /// 나누는 동안만: 그림 N장 중 M장 나눔.
  var progress: (sorted: Int, total: Int)? {
    activeSorts > 0 ? (images.filter { $0.kind != nil }.count, images.count) : nil
  }

  private func enqueue(_ ids: [String]) {
    let fresh = ids.filter { !queue.contains($0) && !inFlight.contains($0) }
    queue += fresh
    // Vision을 한 번에 한 장씩 돌린다 — 그리기를 막지 않게.
    guard activeSorts == 0, !queue.isEmpty else { return }
    activeSorts = 1
    Task { await drain() }
  }

  /// 책을 바꾸면 줄도 새 책의 것으로 바뀌므로, 일꾼은 책과 상관없이 줄이 빌 때까지 꺼내 나눈다.
  private func drain() async {
    while !queue.isEmpty {
      let id = queue.removeFirst()
      inFlight.insert(id)
      await sort(id)
      inFlight.remove(id)
    }
    activeSorts = 0
  }

  private func sort(_ id: String) async {
    let gen = generation
    guard let bookID, let image = images.first(where: { $0.id == id }), image.kind == nil,
      let url = await store.originalURL(bookID: bookID, id: id)
    else { return }
    let kind = await Task.detached(priority: .utility) { ReferenceReader.sort(imageAt: url) }
      .value
    guard gen == generation, let kind else { return }
    // 그림 파일은 그대로 두고 종류만 적는다.
    try? await store.setKind(kind, bookID: bookID, id: id)
    if let i = images.firstIndex(where: { $0.id == id }) { images[i].kind = kind }
  }

  // MARK: 카드

  /// 참고 스케치의 카드: 그림 한 장이 카드 하나, 담은 순서(최근 것이 먼저).
  func pictures(_ kind: ReferenceKind) -> [ReferenceImage] {
    images.filter { $0.kind == kind }
  }

  /// 카드 그림 파일 — 담을 때 만든 작은 그림. 그림 폴더 이름은 정해져 있어 저장소에 묻지 않고 바로 만든다.
  func cardURL(_ image: ReferenceImage) -> URL? {
    guard let bookID, let base = store.folder.referenceDir(bookID: bookID, id: image.id) else {
      return nil
    }
    return base.appending(path: ReferenceImage.thumbnailFileName)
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

  /// 담은 그림 가운데 탭을 모르는 것(「Folio로 열기」로 온 것)은 뒤에서 나눈다.
  func didAdd(_ ids: [String]) async {
    await refresh()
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
    guard let name = SketchName.cleanedName(name) else { return "이름을 적어 주세요" }
    do {
      try await store.rename(bookID: bookID, id: image.id, to: name)
    } catch {
      return "이름을 바꾸지 못했습니다: \(error.localizedDescription)"
    }
    await refresh()
    return nil
  }

  /// 「옮기기 › 캐릭터 · 미술 · 물건 · 장면」.
  func move(_ image: ReferenceImage, to kind: ReferenceKind) async -> String? {
    guard let bookID, image.kind != kind else { return nil }
    do {
      try await store.setKind(kind, bookID: bookID, id: image.id)
    } catch {
      return "옮기지 못했습니다: \(error.localizedDescription)"
    }
    if let i = images.firstIndex(where: { $0.id == image.id }) { images[i].kind = kind }
    return nil
  }

  /// 그 탭의 그림 수. 「모두 지우기」 확인에 보인다.
  func count(_ kind: ReferenceKind) -> Int {
    images.filter { $0.kind == kind }.count
  }

  /// 「이 탭의 참고 그림 모두 지우기」(명세 「담기」). 다른 탭의 그림은 그대로다. 알림에 띄울 한 줄을 돌려준다.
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

  /// 그림을 지우면 그 그림의 카드도 사라진다(예전에 읽어 둔 결과도 그림 폴더 안에 있어 함께 지워진다).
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

#if DEBUG
  extension ReferenceLibraryModel {
    /// 시연 화면(`ScreenDemo`)이 찍어도 되는지: 나눌 그림이 남지 않았다.
    var demoSettled: Bool { activeSorts == 0 && queue.isEmpty }
  }
#endif
