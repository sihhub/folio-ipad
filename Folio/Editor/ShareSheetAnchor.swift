import SwiftUI
import UIKit

/// 공유 시트(UIActivityViewController)를 이 뷰 자리에 붙여 띄운다 — iPad에서는 팝오버라 기준 위치가 있어야 한다.
struct ShareSheetAnchor: UIViewRepresentable {
  @Binding var urls: [URL]?

  /// 파일 여러 개를 한 공유 시트로(메카·소품 설정의 칸별 PNG).
  init(urls: Binding<[URL]?>) {
    _urls = urls
  }

  init(url: Binding<URL?>) {
    _urls = Binding(get: { url.wrappedValue.map { [$0] } }, set: { url.wrappedValue = $0?.first })
  }

  final class Coordinator {
    var presented: [URL]?
  }

  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeUIView(context: Context) -> UIView {
    let view = UIView()
    view.isUserInteractionEnabled = false
    return view
  }

  func updateUIView(_ view: UIView, context: Context) {
    guard let urls, !urls.isEmpty, context.coordinator.presented != urls else { return }
    let coordinator = context.coordinator
    let binding = $urls
    coordinator.presented = urls
    // 화면을 고치는 도중에 다른 화면을 띄우지 않게 다음 차례로 미룬다.
    Task {
      guard var top = view.window?.rootViewController else {
        coordinator.presented = nil
        binding.wrappedValue = nil
        return
      }
      while let next = top.presentedViewController { top = next }
      let sheet = UIActivityViewController(activityItems: urls, applicationActivities: nil)
      sheet.popoverPresentationController?.sourceView = view
      sheet.popoverPresentationController?.sourceRect = view.bounds
      sheet.completionWithItemsHandler = { _, _, _, _ in
        coordinator.presented = nil
        binding.wrappedValue = nil
      }
      top.present(sheet, animated: true)
    }
  }
}
