#if DEBUG
  import FolioCore
  import SwiftUI

  /// 편집 화면 자체 검사(`-demoUndo`·`-demoPencil`)는 시뮬레이터에 펜슬이 없어 실행 인자로 고른다. 책을 거치지 않고 서재 밖의
  /// 시연 그림으로 바로 들어간다.
  /// 화면 시연(`ScreenDemo`: 책·탭·참고 스케치·큰 그림)도 여기서 고른다. 가로로 세우기와 준비 신호는 둘 다에 쓴다.
  func runDemo(_ app: AppModel) async {
    let args = CommandLine.arguments
    if let i = args.firstIndex(of: "-demoClearReferences"), i + 1 < args.count {
      await clearReferences(app, args[i + 1])
    }
    let screen = ScreenDemo.current
    await screen?.rotateToLandscape()
    guard let editor = app.editor else { return }
    let editorDemos = ["-demoUndo", "-demoPencil"]
    guard args.contains(where: editorDemos.contains) else {
      await screen?.run(app)
      return
    }
    app.route = .editor(bookID: nil)
    let folder = URL.documentsDirectory.appending(path: "DemoExport")
    if args.contains("-demoUndo") {
      await editor.runUndoDemo(reportTo: folder)
    } else {
      await editor.runPencilDemo(reportTo: folder)
    }
    if let screen {
      await screen.settle()
      screen.signalReady(["화면: 편집 화면 시연"])
    }
  }

  /// `-demoClearReferences character,world,object,story`(쉼표로 탭 이름, 또는 `all`): 모든 책에서 그 탭들의 참고 그림을
  /// 「이 탭의 참고 그림 모두 지우기」와 같은 길로 지운다. 기기를 개발용 Mac에서 실행 인자로 띄워 정리할 때 쓴다 —
  /// 손으로 탭마다 누르지 않고. 옛 `mecha`·`prop`은 물건(`object`)과 같다. 지운 수는 `Documents/DemoExport/cleared.txt`에 적는다.
  private func clearReferences(_ app: AppModel, _ list: String) async {
    var kinds: [ReferenceKind] = []
    let named =
      list == "all"
      ? ReferenceKind.allCases
      : list.split(separator: ",").compactMap { ReferenceKind(stored: String($0)) }
    for kind in named where !kinds.contains(kind) { kinds.append(kind) }
    var lines: [String] = []
    for book in app.library.books {
      for kind in kinds {
        do {
          let count = try await app.references.store.deleteAll(bookID: book.id, kind: kind)
          lines.append("\(book.title) · \(kind.label) \(count)장")
        } catch {
          lines.append("\(book.title) · \(kind.label) 실패: \(error.localizedDescription)")
        }
      }
    }
    await app.references.refresh()
    let folder = URL.documentsDirectory.appending(path: "DemoExport")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try? (lines.joined(separator: "\n") + "\n").write(
      to: folder.appending(path: "cleared.txt"), atomically: true, encoding: .utf8)
  }

  extension AppModel {
    /// `-demoRemoveSketch`: 그 탭에서 이 이름의 그림을 지운다(지운 수). 시연이 만든 그림 정리.
    func removeSketchesForDemo(named name: String, kind: ReferenceKind) async -> Int {
      await refreshContents()
      let matches = contents.cards(kind).filter { $0.name == name }
      for card in matches { await delete(card) }
      return matches.count
    }

    /// 「이 그림 고치기」 시연(`-demoStudy`)이 앞서 만든 같은 이름의 그림 문서를 지운다(지운 수). 레이어 밖 원본이 있는
    /// 트레이싱·모작 시절 문서와 다른 그림은 건드리지 않는다.
    func removeStudiesForDemo(named name: String, kind: ReferenceKind) async -> Int {
      await refreshContents()
      var removed = 0
      for card in contents.cards(kind) where card.name == name {
        guard case .study(let id) = card.ref, await store.loadStudy(id)?.0.hasOriginal == false
        else { continue }
        await delete(card)
        removed += 1
      }
      return removed
    }
  }
#endif
