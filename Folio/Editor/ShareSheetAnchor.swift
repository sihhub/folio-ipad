import SwiftUI
import UIKit

/// 공유 시트(UIActivityViewController)를 이 뷰 자리에 붙여 띄운다 — iPad에서는 팝오버라 기준 위치가 있어야 한다.
struct ShareSheetAnchor: UIViewRepresentable {
  @Binding var url: URL?

  final class Coordinator {
    var presented: URL?
  }

  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeUIView(context: Context) -> UIView {
    let view = UIView()
    view.isUserInteractionEnabled = false
    return view
  }

  func updateUIView(_ view: UIView, context: Context) {
    guard let url, context.coordinator.presented != url else { return }
    let coordinator = context.coordinator
    let binding = $url
    coordinator.presented = url
    // 화면을 고치는 도중에 다른 화면을 띄우지 않게 다음 차례로 미룬다.
    Task {
      guard var top = view.window?.rootViewController else {
        coordinator.presented = nil
        binding.wrappedValue = nil
        return
      }
      while let next = top.presentedViewController { top = next }
      let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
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
