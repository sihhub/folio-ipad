#if DEBUG
  import FolioCore
  import SwiftUI

  /// 편집 화면 자체 검사(`-demoUndo`·`-demoPencil`·`-demoProportions`·장면 인자 …)는 시뮬레이터에 펜슬이 없어
  /// 실행 인자로 고른다. 책을 거치지 않고 편집 화면으로 바로 들어간다.
  /// 화면 시연(`ScreenDemo`: 책·탭·참고 스케치·큰 그림)도 여기서 고른다. 가로로 세우기와 준비 신호는 둘 다에 쓴다.
  func runDemo(_ app: AppModel) async {
    let args = CommandLine.arguments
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
