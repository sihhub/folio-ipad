import FolioCore
import Observation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 지금 책의 참고 보드(명세 6단계 「참고 보드」). 그림은 사용자가 직접 담는다 — 앱이 인터넷에서 모아 오지 않는다.
@Observable
final class ReferenceBoardModel {
  @ObservationIgnored let store = ReferenceStore()
  private(set) var bookID: String?
  /// 최근 담은 것이 먼저.
  private(set) var images: [ReferenceImage] = []
  private(set) var thumbnails: [String: UIImage] = [:]
  private(set) var isAdding = false
  /// 위쪽 「담기」 메뉴가 띄우는 고르기. 보드 화면이 이 값으로 사진·파일 고르기를 띄운다.
  var pickingPhotos = false
  var pickingFiles = false

  /// 책을 열 때. 다른 책이면 비우고 다시 읽는다.
  func load(bookID: String) async {
    if self.bookID != bookID {
      self.bookID = bookID
      images = []
      thumbnails = [:]
    }
    await refresh()
  }

  func refresh() async {
    guard let bookID else { return }
    let found = await store.references(bookID: bookID)
    guard self.bookID == bookID else { return }
    images = found
    await loadThumbnails()
  }

  /// 미리 만든 썸네일만 읽는다 — 원본 사진(수 MB)을 열지 않고 갤러리가 바로 뜨게.
  private func loadThumbnails() async {
    guard let bookID else { return }
    for image in images where thumbnails[image.id] == nil {
      guard let url = await store.thumbnailURL(bookID: bookID, id: image.id) else { continue }
      let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)?.preparingForDisplay()
      }.value
      guard self.bookID == bookID else { return }
      if let loaded { thumbnails[image.id] = loaded }
    }
  }

  func thumbnail(_ id: String) -> UIImage? { thumbnails[id] }

  // MARK: 담기

  /// 담은 결과를 한 줄로(알림에 띄운다). 아무것도 없으면 nil.
  private func describe(_ summary: ReferenceStore.ImportSummary) -> String? {
    guard !summary.isEmpty else { return nil }
    var parts: [String] = []
    if summary.added > 0 { parts.append("참고 그림 \(summary.added)장을 담았습니다") }
    if summary.duplicates > 0 { parts.append("이미 담긴 그림 \(summary.duplicates)장은 건너뛰었습니다") }
    if !summary.failed.isEmpty { parts.append("그림 \(summary.failed.count)장은 읽지 못했습니다") }
    return parts.joined(separator: " · ")
  }

  private func record(
    _ outcome: ReferenceStore.AddOutcome, into summary: inout ReferenceStore.ImportSummary,
    name: String
  ) {
    switch outcome {
    case .added: summary.added += 1
    case .duplicate: summary.duplicates += 1
    case .unreadable: summary.failed.append(name)
    }
  }

  private func adding(_ work: (String, inout ReferenceStore.ImportSummary) async -> Void) async
    -> String?
  {
    guard let bookID else { return nil }
    isAdding = true
    defer { isAdding = false }
    var summary = ReferenceStore.ImportSummary()
    await work(bookID, &summary)
    await refresh()
    return describe(summary)
  }

  /// 사진 앱에서 여러 장.
  func add(photos items: [PhotosPickerItem]) async -> String? {
    await adding { bookID, summary in
      for item in items {
        guard let data = try? await item.loadTransferable(type: Data.self) else {
          summary.failed.append("사진")
          continue
        }
        record(
          await store.add(data, suggestedName: nil, bookID: bookID), into: &summary, name: "사진")
      }
    }
  }

  /// 파일 앱에서 여러 장.
  func add(files urls: [URL]) async -> String? {
    await adding { bookID, summary in
      for url in urls {
        record(
          await store.importFile(at: url, into: bookID), into: &summary,
          name: url.lastPathComponent)
      }
    }
  }

  /// 붙여넣기·끌어다 놓기.
  func add(providers: [NSItemProvider]) async -> String? {
    await adding { bookID, summary in
      for provider in providers
      where provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
        let name = provider.suggestedName
        guard let data = await Self.imageData(provider) else {
          summary.failed.append(name ?? "그림")
          continue
        }
        record(
          await store.add(data, suggestedName: name, bookID: bookID), into: &summary,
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

  // MARK: 이름 · 삭제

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

  func delete(_ image: ReferenceImage) async -> String? {
    guard let bookID else { return nil }
    do {
      try await store.delete(bookID: bookID, id: image.id)
    } catch {
      return "지우지 못했습니다: \(error.localizedDescription)"
    }
    thumbnails[image.id] = nil
    await refresh()
    return nil
  }
}
