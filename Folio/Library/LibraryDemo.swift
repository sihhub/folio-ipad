#if DEBUG
  import FolioCore
  import SwiftUI

  /// 편집 화면 자체 검사(`-demoUndo`·`-demoPencil`·`-demoProportions`·장면 인자 …)는 시뮬레이터에 펜슬이 없어
  /// 실행 인자로 고른다. 책을 거치지 않고 편집 화면으로 바로 들어간다.
  /// 화면 시연(`ScreenDemo`: 책·탭·참고 스케치·큰 그림)도 여기서 고른다. 가로로 세우기와 준비 신호는 둘 다에 쓴다.
  func runDemo(_ app: AppModel) async {
    let args = CommandLine.arguments
    if let i = args.firstIndex(of: "-demoClearReferences"), i + 1 < args.count {
      await clearReferences(app, args[i + 1])
    }
    let screen = ScreenDemo.current
    await screen?.rotateToLandscape()
    guard let editor = app.editor else { return }
    let editorDemos = [
      "-demoProportions", "-demoProportionsHandles", "-demoProportionsDrag",
      "-demoProportionsScene", "-demoSceneFraming", "-demoEmptyScenes", "-demoSceneSetup",
      "-demoScene", "-demoUndo", "-demoPencil", "-demo",
    ]
    guard args.contains(where: editorDemos.contains) else {
      await screen?.run(app)
      return
    }
    // 이전처럼 캐릭터 하나를 열어 둔 채로 시작한다(`-demo`·`-demoScene`은 지금 캐릭터에 그린다).
    await editor.open(.character("캐릭터1"))
    app.route = .editor(bookID: nil)
    await runEditorDemo(editor, args)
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
    /// 따라 그리기 시연(`-demoDraw`)이 앞서 만든 같은 이름의 스케치를 지운다(지운 수). 캐릭터 id는 앱 전체에서 하나라,
    /// 서재 밖에 남은 같은 이름의 캐릭터 폴더도 지운다 — 남아 있으면 이름이 겹쳐 새로 만들지 못한다.
    func removeSketchesForDemo(named name: String, kind: ReferenceKind) async -> Int {
      await refreshContents()
      let cards: [SketchCard] =
        switch kind {
        case .character: contents.characters
        case .world: contents.worlds
        case .object: contents.objects
        case .story: contents.scenes
        }
      let matches = cards.filter { $0.name == name }
      for card in matches { await delete(card) }
      if kind == .character { try? await store.deleteCharacter(name) }
      return matches.count
    }

    /// 모작 시연(`-demoStudy`)이 앞서 만든 같은 이름의 모작 문서를 지운다(지운 수). 다른 스케치는 건드리지 않는다.
    func removeStudiesForDemo(named name: String, kind: ReferenceKind) async -> Int {
      await refreshContents()
      let cards: [SketchCard] =
        switch kind {
        case .character: contents.characters
        case .world: contents.worlds
        case .object: contents.objects
        case .story: contents.scenes
        }
      let matches = cards.filter { $0.isStudy && $0.name == name }
      for card in matches { await delete(card) }
      return matches.count
    }
  }

  private func runEditorDemo(_ m: EditorModel, _ args: [String]) async {
    let demoFolder = URL.documentsDirectory.appending(path: "DemoExport")
    if args.contains("-demoProportions") {
      await m.runProportionsDemo(reportTo: demoFolder)
    } else if args.contains("-demoProportionsHandles") {
      await m.showProportionHandlesForDemo()
    } else if args.contains("-demoProportionsDrag") {
      await m.holdProportionDragForDemo()
    } else if args.contains("-demoProportionsScene") {
      await m.showProportionSceneForDemo(edited: !args.contains("-demoDefaultCharacter"))
    } else if args.contains("-demoSceneFraming") {
      await m.runSceneFramingDemo(
        reportTo: demoFolder, pose: args.contains("-demoJumpReady"),
        draw: args.contains("-demoSceneDraw"))
    } else if args.contains("-demoEmptyScenes") {
      await m.openFreshDemoCharacter("시연-빈목록")
    } else if let i = args.firstIndex(of: "-demoSceneSetup"), i + 1 < args.count {
      await m.runSceneSetupDemo(args[i + 1])
    } else if args.contains("-demoScene") {
      await m.runSceneDemo(exportTo: args.contains("-demoSceneExport") ? demoFolder : nil)
      if args.contains("-demoSceneShare") { await m.export() }
    } else if args.contains("-demoUndo") {
      await m.runUndoDemo(reportTo: demoFolder)
    } else if args.contains("-demoPencil") {
      await m.runPencilDemo(reportTo: demoFolder)
    } else if args.contains("-demo") {
      await m.runDemo(exportTo: args.contains("-demoExport") ? demoFolder : nil)
    }
  }
#endif
