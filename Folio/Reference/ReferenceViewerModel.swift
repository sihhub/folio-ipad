import FolioCore
import Observation
import SwiftUI
import UIKit

/// 참고 스케치의 큰 그림 하나(명세 6단계 「참고 스케치」). 그림을 분석하지 않고 그대로 크게 본다.
@Observable
final class ReferenceViewerModel: Identifiable {
  let image: ReferenceImage
  let bookID: String
  let kind: ReferenceKind
  @ObservationIgnored let store: ReferenceStore
  private(set) var display: UIImage?
  private(set) var failure: String?

  /// 보기 화면에 띄울 그림의 긴 변(px). 13인치 화면을 채우고, 키워 봐도 흐리지 않게 넉넉히.
  static let displaySide = 4096

  init(image: ReferenceImage, bookID: String, store: ReferenceStore) {
    self.image = image
    self.bookID = bookID
    self.store = store
    kind = image.kind ?? .story
  }

  func load() async {
    guard let url = await store.originalURL(bookID: bookID, id: image.id) else {
      failure = "그림 파일을 찾지 못했습니다"
      return
    }
    let side = Self.displaySide
    display = await Task.detached(priority: .userInitiated) { () -> UIImage? in
      ReferenceImageIO.image(url: url, maxPixel: side).map { UIImage(cgImage: $0) }
    }.value
    if display == nil { failure = "그림을 읽지 못했습니다" }
  }
}
