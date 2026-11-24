import CoreML
import FolioCore
import SwiftUI
import UIKit
import Vision

#if DEBUG
  /// 시뮬레이터에는 펜슬도 손가락도 없어, 띄울 화면을 실행 인자로 고른다(`scripts/sim-shots.sh`).
  /// 고른 화면이 다 뜨고 나누기·그림 불러오기가 끝나면 `Documents/DemoExport/ready.txt`를 써서 찍어도 된다고 알린다.
  /// 인자가 하나도 없으면 아무것도 하지 않는다 — Debug로 깐 앱도 평소대로 연다.
  struct ScreenDemo {
    var landscape = false
    var bookTitle: String?
    var tab: BookTab?
    var references = false
    var scrollTo: Int?
    var reference: String?
    var sketch: String?
    var visionCheck = false
    /// 스토리 탭(명세 7단계): `example`이면 예시 파일을, `empty`면 빈 스토리로 바꾼다(확인 없이).
    var storyExample = false
    var storyEmpty = false
    /// 앱 Documents 안의 이 글 파일을 가져온다(실제 「글 파일 가져오기」 길을 시험한다).
    var storyLink: String?
    var storyView: StoryViewKind?
    /// 이 제목의 포인트 상세를 연다.
    var storySelect: String?
    /// 빈 그림(명세 11단계)을 지금 탭에 만들어 연다. 값은 화면 비율(없으면 그 탭의 처음 값).
    var newPicture: PictureAspect?
    /// 원본이 있는 그림: 이 참고 그림으로 「트레이싱」·「모작하기」를 누른 것처럼 만들어 연다.
    var study: String?
    /// 만들 때 고른 상태(`trace` · `copy`). 주지 않으면 트레이싱. -demoSketch로 연 그림이면 그 상태로 바꾼다.
    var studyMode: StudyMode?
    /// 만든 장면 그림을 이 제목의 포인트로 옮긴다(장면 참고에서 만든 것은 「포인트 없는 장면」에 들어간다).
    var studyPoint: String?
    /// 연 그림에 정해 둔 획 몇 개를 긋고 저장한다.
    var strokes = false
    /// 트레이싱의 「원본」을 끄거나(`off`) 켠다(`on`).
    var studyOriginal: Bool?
    /// 따라 그리기(명세 9단계): 연 그림에 이 참고 그림을 「그림 넣기 ▾ › 참고 스케치에서」로 넣는다.
    var insertReference: String?
    /// 놓기에서 두 손가락으로 줄이고 돌린 것처럼 옮긴 뒤 좌우로 뒤집는다.
    var placeAdjust = false
    /// 「놓기」를 누른다.
    var place = false
    /// 놓은 뒤 정해 둔 모양으로 올가미를 두른다: `open`(막대만) · `inside` · `outside`(지운 뒤).
    var lasso: String?
    /// 되돌리기 한 번에 올가미, 한 번 더에 그림 넣기가 돌아가고 다시 하기로 돌아오는지 확인한다.
    var tracingCheck = false
    /// 그리기 도우미(명세 10단계) 시연: region · region:live · shapes · shapesRaw · mirror · move · moved · duplicate · duplicated.
    var helper: String?
    /// 그리기 도우미가 되돌리기 한 번에 맞게 돌아가는지 확인한다.
    var helperCheck = false
    /// 지금 탭에서 이 이름의 그림을 지운다(시연이 만든 그림 정리).
    var removeSketch: String?
    /// 그림 레이어와 세 가지 보기(명세 9단계): 골라진 그림 레이어를 고치고 새 레이어에도 긋는다.
    var pictureMarks = false
    /// 보기를 바꾼다: edited · pencil · original.
    var pictureView: PictureView?
    /// 되돌리기 · ② 내보내기 · 저장하고 다시 열기를 확인한다.
    var pictureCheck = false
    /// 읽지 못한 인자 — 준비 신호에 적어 스크립트가 알린다.
    var problems: [String] = []

    static let flags: Set<String> = [
      "-demoReady", "-demoLandscape", "-demoBook", "-demoTab", "-demoReferences",
      "-demoScrollTo", "-demoReference", "-demoSketch", "-demoVisionCheck", "-demoStory",
      "-demoStoryLink", "-demoStoryView", "-demoStorySelect", "-demoNew", "-demoStudy",
      "-demoStudyMode", "-demoStudyPoint", "-demoStrokes", "-demoStudyOriginal",
      "-demoInsertReference", "-demoPlaceAdjust", "-demoPlace", "-demoLasso", "-demoTracingCheck",
      "-demoHelper", "-demoHelperCheck", "-demoRemoveSketch", "-demoNewSheet",
      "-demoPictureMarks", "-demoPictureView", "-demoPictureCheck",
    ]

    static let current = ScreenDemo(CommandLine.arguments)

    static var readyFile: URL {
      URL.documentsDirectory.appending(path: "DemoExport").appending(path: "ready.txt")
    }

    /// 책을 열고 나면 켠다 — 참고 스케치 쪽이 책을 다 읽기 전에 다 나눴다고 여기지 않게.
    static var bookOpened = false
    /// 참고 스케치 쪽 시연은 한 번만 한다(탭을 바꾸면 그 화면을 다시 만든다).
    static var referencesShown = false

    init?(_ args: [String]) {
      guard args.contains(where: Self.flags.contains) else { return nil }
      func value(_ flag: String) -> String? {
        guard let i = args.firstIndex(of: flag) else { return nil }
        guard i + 1 < args.count, !args[i + 1].hasPrefix("-demo") else {
          problems.append("\(flag) 값이 없음")
          return nil
        }
        return args[i + 1]
      }
      func number(_ flag: String) -> Int? {
        guard let text = value(flag) else { return nil }
        guard let n = Int(text), n >= 0 else {
          problems.append("\(flag) 값을 읽지 못함: \(text)")
          return nil
        }
        return n
      }
      landscape = args.contains("-demoLandscape")
      bookTitle = value("-demoBook")
      if let text = value("-demoTab") {
        tab = Self.tab(text)
        if tab == nil { problems.append("-demoTab 값을 읽지 못함: \(text)") }
      }
      scrollTo = number("-demoScrollTo")
      reference = value("-demoReference")
      sketch = value("-demoSketch")
      visionCheck = args.contains("-demoVisionCheck")
      if let text = value("-demoStory") {
        switch text {
        case "example": storyExample = true
        case "empty": storyEmpty = true
        default: problems.append("-demoStory 값을 읽지 못함: \(text)")
        }
      }
      storyLink = value("-demoStoryLink")
      if let text = value("-demoStoryView") {
        storyView =
          ["flow", "흐름", "스토리 흐름"].contains(text)
          ? .flow : ["scenes", "장면", "장면 모음"].contains(text) ? .scenes : .mindMap
      }
      storySelect = value("-demoStorySelect")
      if let i = args.firstIndex(of: "-demoNew") {
        let next = i + 1 < args.count ? args[i + 1] : ""
        let aspect = PictureAspect.allCases.first { $0.label == next || $0.rawValue == next }
        newPicture = aspect ?? PictureAspect.preferred(for: tab?.kind ?? .character)
      }
      study = value("-demoStudy")
      if let text = value("-demoStudyMode") {
        studyMode =
          switch text {
          case "trace", "트레이싱": .trace
          case "copy", "모작", "모작하기": .copy
          default: nil
          }
        if studyMode == nil { problems.append("-demoStudyMode 값을 읽지 못함: \(text)") }
      }
      studyPoint = value("-demoStudyPoint")
      strokes = args.contains("-demoStrokes")
      if let text = value("-demoStudyOriginal") {
        studyOriginal =
          ["on", "켬"].contains(text) ? true : ["off", "끔"].contains(text) ? false : nil
        if studyOriginal == nil { problems.append("-demoStudyOriginal 값을 읽지 못함: \(text)") }
      }
      insertReference = value("-demoInsertReference")
      placeAdjust = args.contains("-demoPlaceAdjust")
      place = args.contains("-demoPlace")
      lasso = value("-demoLasso")
      tracingCheck = args.contains("-demoTracingCheck")
      helper = value("-demoHelper")
      helperCheck = args.contains("-demoHelperCheck")
      removeSketch = value("-demoRemoveSketch")
      pictureMarks = args.contains("-demoPictureMarks")
      if let text = value("-demoPictureView") {
        pictureView =
          switch text {
          case "edited", "고친 그림", "1": .edited
          case "pencil", "내 펜슬만", "2": .pencil
          case "original", "originalAndPencil", "원본+내 펜슬", "3": .originalAndPencil
          default: nil
          }
        if pictureView == nil { problems.append("-demoPictureView 값을 읽지 못함: \(text)") }
      }
      pictureCheck = args.contains("-demoPictureCheck")
      if storyExample || storyEmpty || storyLink != nil || storyView != nil || storySelect != nil,
        tab == nil
      {
        tab = .story
      }
      // 장면은 스토리 탭의 「장면 모음」에 있다.
      if let text = value("-demoTab"), ["scene", "scenes", "stories", "장면"].contains(text),
        storyView == nil
      {
        storyView = .scenes
      }
      references = args.contains("-demoReferences") || reference != nil || scrollTo != nil
    }

    /// 옛 메카·소품·세계관 탭 이름도 받는다.
    private static func tab(_ text: String) -> BookTab? {
      switch text {
      case "character", "characters", "캐릭터": .characters
      case "world", "worlds", "art", "세계관", "미술": .worlds
      case "object", "objects", "물건", "mecha", "메카", "prop", "props", "소품": .objects
      case "story", "스토리", "scene", "scenes", "stories", "장면": .story
      default: nil
      }
    }

    /// 책·탭·참고 스케치 중 무엇이든 골랐으면 책을 연다. 아니면 서재에 머문다.
    private var opensBook: Bool {
      bookTitle != nil || tab != nil || references || sketch != nil || study != nil
        || newPicture != nil || removeSketch != nil
    }

    // MARK: 띄우기

    /// `app.start()`(가져오기 포함)를 마친 뒤에 부른다.
    func run(_ app: AppModel) async {
      let started = Date()
      guard opensBook else {
        await settle()
        signalReady(["화면: 서재"], since: started)
        return
      }
      let books = app.library.books
      guard let book = books.first(where: { $0.title == bookTitle }) ?? books.first else {
        signalReady(["화면: 서재", "책이 없음"], since: started)
        return
      }
      var lines: [String] = []
      if let bookTitle, book.title != bookTitle { lines.append("책 「\(bookTitle)」이 없어 첫 책을 엶") }
      // 큰 그림 하나만 골랐으면 그 그림이 놓인 탭으로 간다.
      if let tab {
        app.tab = tab
      } else if let name = reference ?? study,
        let kind = await app.references.store.references(bookID: book.id)
          .first(where: { $0.name == name })?.kind
      {
        app.tab = BookTab(kind)
      }
      await app.openBook(book.id)
      Self.bookOpened = true
      if let removeSketch {
        let removed = await app.removeSketchesForDemo(named: removeSketch, kind: app.tab.kind)
        await settle()
        signalReady(
          lines + [
            "지움: \(app.tab.kind.label) 「\(removeSketch)」 \(removed)개",
            "카드 \(app.contents.cards(app.tab.kind).count)장",
          ],
          since: started)
        return
      }
      if let study {
        lines += await makeStudy(app, study, book: book)
      } else if let newPicture {
        lines += await makeBlank(app, newPicture)
      } else if let sketch {
        if app.tab == .story, let storySelect,
          let point = app.story.story.points.first(where: { $0.title == storySelect })
        {
          // 그 포인트 상세에서 연 것처럼 — 「‹ 포인트 제목」으로 돌아온다.
          app.story.openDetail(point.id)
        }
        let cards = app.contents.cards(app.tab.kind)
        if let card = cards.first(where: { $0.name == sketch }) {
          await app.open(card.ref)
        } else {
          lines.append("그림 「\(sketch)」이 없음")
        }
      }
      if let editor = app.editor, app.isEditing {
        await settle(seconds: 0.8)
        lines += await editing(editor, app: app, book: book)
        lines.append(
          "화면: 편집 「\(editor.pageName)」 · \(editor.studyMode?.label ?? "그리기") · \(editor.page.canvasSize.width)×\(editor.page.canvasSize.height) · 돌아가기 「‹ \(app.editorBackTitle)」"
        )
        await settle(seconds: 1)
        signalReady(lines, since: started)
        return
      }
      if app.tab == .story {
        await showStory(app, lines: lines, book: book, started: started)
        return
      }
      // 참고 스케치는 그 화면이 다 나누고 내린 뒤에 알린다(`ReferenceScreenDemo`).
      guard !references else { return }
      await settle()
      let cards = app.cards(app.tab)
      lines.append("화면: 책 「\(book.title)」 · \(app.tab.title)")
      lines.append(
        "카드 \(cards.count)장 · 모작 \(cards.filter(\.isStudy).count)장 · 예전 문서 \(cards.filter { $0.ref.legacy != nil }.count)장"
      )
      signalReady(lines, since: started)
    }

    /// 「트레이싱」·「모작하기」와 같은 길로 원본이 있는 그림을 만들어 연다. 같은 이름의 앞 시연 그림은 먼저 지운다 — 시연을 늘
    /// 같은 상태에서 시작하고, 이름에 번호가 붙지 않게.
    private func makeStudy(_ app: AppModel, _ name: String, book: Book) async -> [String] {
      let images = await app.references.store.references(bookID: book.id)
      guard let image = images.first(where: { $0.name == name }), let kind = image.kind else {
        return ["참고 그림 「\(name)」이 없음"]
      }
      let removed = await app.removeStudiesForDemo(named: name, kind: kind)
      let mode = studyMode ?? .trace
      let request = StudyRequest(
        bookID: book.id, referenceID: image.id, kind: kind, name: image.name,
        aspect: image.aspect, mode: mode)
      var lines = [
        "\(mode == .trace ? "트레이싱" : "모작하기"): 「\(name)」 → \(kind.label)"
          + (removed > 0 ? " (앞 시연 \(removed)개 지움)" : "")
      ]
      if let error = await app.createStudy(request) { lines.append("실패: \(error)") }
      if let studyPoint, kind == .story, let id = app.editor?.study?.id {
        if let point = app.story.story.points.first(where: { $0.title == studyPoint }) {
          app.story.moveScene(id, to: point.id)
          await app.story.flush()
          lines.append("포인트 「\(studyPoint)」로 옮김")
        } else {
          lines.append("포인트 「\(studyPoint)」이 없음")
        }
      }
      return lines
    }

    /// 「새로 만들기」(스토리면 그 포인트의 「＋ 장면 그리기」)와 같은 길로 빈 그림을 만들어 연다.
    private func makeBlank(_ app: AppModel, _ aspect: PictureAspect) async -> [String] {
      let kind = app.tab.kind
      var point: String?
      if kind == .story, let storySelect {
        point = app.story.story.points.first(where: { $0.title == storySelect })?.id
        if let point { app.story.openDetail(point) }
      }
      var lines = ["빈 그림: \(kind.label) \(aspect.label)" + (point != nil ? " · 포인트에" : "")]
      if let error = await app.createBlank(kind: kind, aspect: aspect, point: point) {
        lines.append("실패: \(error)")
      }
      return lines
    }

    /// 연 그림에서 하는 시연: 그림 넣기 → 놓기·올가미 → 그리기 도우미 → 그림 레이어 → 트레이싱·모작 → 획.
    /// 사람이 누르는 것과 같은 함수를 부른다.
    private func editing(_ editor: EditorModel, app: AppModel, book: Book) async -> [String] {
      var lines: [String] = []
      if let insertReference {
        if let image = app.references.images.first(where: { $0.name == insertReference }),
          let url = await app.references.store.originalURL(bookID: book.id, id: image.id)
        {
          await editor.insertPicture(fileAt: url, name: image.name)
          await settle(seconds: 0.8)
        } else {
          lines.append("참고 그림 「\(insertReference)」이 없음")
        }
      }
      if editor.isPlacing || place || lasso != nil || tracingCheck {
        lines += await editor.runTracingDemo(
          adjust: placeAdjust, place: place, lasso: lasso, check: tracingCheck)
      }
      if let helper {
        lines += await editor.runHelperDemo(helper, check: helperCheck)
        await settle(seconds: 0.6)
      }
      if pictureMarks || pictureView != nil || pictureCheck || editor.pictureViewSwitch != nil {
        lines += await editor.runPictureDemo(
          marks: pictureMarks, view: pictureView, check: pictureCheck)
        await settle(seconds: 0.6)
      }
      if sketch != nil, let studyMode { editor.setStudyMode(studyMode) }
      if let studyOriginal { editor.setOriginalVisible(studyOriginal) }
      if strokes { editor.drawStrokesForDemo() }
      if strokes || studyOriginal != nil || studyMode != nil { await editor.saveNow() }
      if let study = editor.study {
        lines.append(
          study.hasOriginal
            ? "그림 문서: \(study.kind.label) · \(study.mode.label) · 원본 \(study.originalVisible ? "켬" : "끔") \(Int((study.originalOpacity * 100).rounded()))% · 레이어 \(study.layers.count)"
            : "그림 문서: \(study.kind.label) 빈 그림 · 레이어 \(study.layers.count)")
      } else if let legacy = editor.legacy {
        lines.append(
          "예전 문서: \(legacy.kind.rawValue) · 키 \(legacy.raw.keys.sorted().joined(separator: ","))")
      }
      return lines
    }

    /// 스토리 탭 시연: 예시나 Documents 안의 글 파일을 가져오고, 보기와 상세를 맞춘 뒤 알린다.
    private func showStory(_ app: AppModel, lines: [String], book: Book, started: Date) async {
      var lines = lines + ["화면: 책 「\(book.title)」 · 스토리"]
      let story = app.story
      if storyEmpty { story.replaceForDemo(nil) }
      if storyExample { story.replaceForDemo(StoryOutline.exampleText) }
      if let storyLink {
        let url = URL.documentsDirectory.appending(path: storyLink)
        if let text = try? String(contentsOf: url, encoding: .utf8) {
          // 「글 파일 가져오기」와 같은 길 — 포인트가 있으면 바꾸기 전에 확인 창이 뜬다.
          story.prepareImport(text, fileName: url.lastPathComponent)
        } else {
          lines.append("가져오기: 「\(storyLink)」을 읽지 못함")
        }
      }
      if let storyView { story.view = storyView }
      await story.flush()
      // 장면 참고는 그 화면이 다 나눈 뒤에 알린다(`ReferenceScreenDemo`).
      if references { return }
      await settle()
      if let storySelect {
        if let point = story.story.points.first(where: { $0.title == storySelect }) {
          story.openDetail(point.id)
          lines.append("상세의 장면: \(app.sceneCards(of: point).map(\.name).joined(separator: ", "))")
        } else {
          lines.append("포인트 「\(storySelect)」이 없음")
        }
      }
      await settle(seconds: 1)
      let all = story.story
      lines.append(
        "장 \(all.chapters.count) · 포인트 \(all.points.count) · 화살표 \(all.links.count) · 장면 \(all.points.flatMap(\.sceneIDs).count) · 포인트 없는 장면 \(app.looseScenes.count) · 형식 점검 \(story.problems.count)"
      )
      lines.append(
        "보기: \(story.view.title)" + (story.detailPoint.map { " · 상세 「\($0.title)」" } ?? ""))
      signalReady(lines, since: started)
    }

    /// 화면이 바뀐 뒤 한두 프레임과 전환 효과를 기다린다.
    func settle(seconds: Double = 0.6) async {
      try? await Task.sleep(for: .seconds(seconds))
    }

    /// 사용자는 iPad를 가로로 쓴다. 창 방향을 바꿔 달라고 하고, 창 모드가 막으면(시뮬레이터의 iPadOS 26은
    /// UISceneErrorDomain 101로 막는다) 창을 시계 방향으로 90° 돌려 가로 크기로 놓는다 — 화면 배치는 가로와 같고,
    /// 찍은 그림은 스크립트가 바로 세운다. 기기 방향은 바꾸지 않는다.
    func rotateToLandscape() async {
      guard landscape,
        let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
      else { return }
      scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { error in
        Task { @MainActor in
          ScreenDemo.rotationNotes.append("방향 요청을 거절함: \(error.localizedDescription)")
        }
      }
      for _ in 0..<15 where !scene.effectiveGeometry.interfaceOrientation.isLandscape {
        try? await Task.sleep(for: .milliseconds(100))
      }
      guard !scene.effectiveGeometry.interfaceOrientation.isLandscape,
        let window = scene.windows.first, window.bounds.height > window.bounds.width
      else { return }
      let size = window.bounds.size
      window.transform = CGAffineTransform(rotationAngle: .pi / 2)
      window.bounds = CGRect(x: 0, y: 0, width: size.height, height: size.width)
      window.center = CGPoint(x: size.width / 2, y: size.height / 2)
      Self.rotationNotes.append(Self.turnedWindowNote)
      try? await Task.sleep(for: .milliseconds(300))
    }

    static var rotationNotes: [String] = []
    /// 스크립트가 이 줄을 보고 찍은 그림을 돌린다.
    static let turnedWindowNote = "돌린 창: 시계 방향 90°"

    // MARK: 준비 신호

    func signalReady(_ lines: [String], since started: Date? = nil) {
      var all = lines
      if let started {
        all.append(String(format: "시연을 시작한 뒤 준비까지 %.1f초", Date().timeIntervalSince(started)))
      }
      if let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
        .first?.windows.first
      {
        all.append("창: \(Int(window.bounds.width))×\(Int(window.bounds.height))")
      }
      all += problems.map { "인자 문제: \($0)" }
      all += Self.rotationNotes
      Self.write(all)
    }

    static func write(_ lines: [String]) {
      let url = readyFile
      try? FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    /// 시뮬레이터에서 자동으로 나누기가 iPad와 같게 읽는지: 쓰는 요청마다 이 기기에서 되는지, CPU로는 되는지,
    /// Mac에서 읽어 둔 결과(`simulatorVision`)가 있는지.
    nonisolated static func visionCheck(url: URL) -> [String] {
      guard let image = ReferenceImageIO.image(url: url, maxPixel: ReferenceReader.analysisSide)
      else { return ["Vision: 그림을 열지 못함"] }
      func run(_ request: VNRequest, cpu: Bool) -> String {
        if cpu {
          let devices = (try? request.supportedComputeStageDevices) ?? [:]
          for (stage, choices) in devices {
            let found = choices.first { if case .cpu = $0 { true } else { false } }
            if let found { request.setComputeDevice(found, for: stage) }
          }
        }
        do {
          try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
          return describe(request.results ?? [])
        } catch {
          return "실패(\(error.localizedDescription))"
        }
      }
      let requests: [(String, () -> VNRequest)] = [
        ("사람 뼈대", { VNDetectHumanBodyPoseRequest() }),
        ("그림 분류", { VNClassifyImageRequest() }),
      ]
      var lines = requests.map { name, make in
        "Vision \(name): 이 기기 \(run(make(), cpu: false)) · CPU \(run(make(), cpu: true))"
      }
      let mac: [(String, [VNObservation]?)] = [
        ("사람 뼈대", simulatorVision(VNHumanBodyPoseObservation.self, for: url)),
        ("그림 분류", simulatorVision(VNClassificationObservation.self, for: url)),
      ]
      lines.append(
        "Mac에서 읽어 둔 결과: "
          + mac.map { "\($0.0) \($0.1.map(describe) ?? "없음")" }.joined(separator: " · "))
      return lines
    }

    nonisolated private static func describe(_ results: [VNObservation]) -> String {
      if let labels = results as? [VNClassificationObservation] {
        let top = labels.sorted { $0.confidence > $1.confidence }.prefix(3)
          .map { "\($0.identifier) \(String(format: "%.2f", $0.confidence))" }
        return "\(labels.count)개(\(top.joined(separator: ", ")))"
      }
      if let people = results as? [VNHumanBodyPoseObservation] { return "\(people.count)명" }
      return "\(results.count)개"
    }
  }

  /// 참고 스케치 쪽 시연: 나누기를 기다려 n번째 카드까지 내리고, 큰 그림을 연 뒤 준비 신호를 쓴다.
  private struct ReferenceScreenDemo: ViewModifier {
    let demo: ScreenDemo
    let library: ReferenceLibraryModel
    let kind: ReferenceKind
    @Binding var viewing: ReferenceViewerModel?

    func body(content: Content) -> some View {
      ScrollViewReader { proxy in
        content.task {
          guard !ScreenDemo.referencesShown else { return }
          await show(proxy)
        }
      }
    }

    private func show(_ proxy: ScrollViewProxy) async {
      let started = Date()
      while !(ScreenDemo.bookOpened && library.demoSettled) {
        try? await Task.sleep(for: .milliseconds(250))
        if Task.isCancelled { return }
      }
      let sortSeconds = Date().timeIntervalSince(started)
      // 카드가 화면에 놓이고 첫 그림을 불러오기 시작할 틈.
      try? await Task.sleep(for: .milliseconds(500))
      guard !Task.isCancelled else { return }
      ScreenDemo.referencesShown = true
      var lines = ["화면: \(kind.label) 참고 스케치", counts()]
      lines.append(String(format: "참고 스케치를 연 뒤 다 나누기까지 %.1f초", sortSeconds))
      if let target = scrollTarget() {
        let reached = await scroll(to: target.id, proxy)
        lines.append("맨 위: \(target.label)" + (reached ? "" : " — 닿지 못함"))
      } else if demo.scrollTo != nil {
        lines.append("내릴 카드가 없음")
      }
      if let name = demo.reference {
        if let viewer = openViewer(name) {
          await waitUntilLoaded(viewer)
          lines.append("큰 그림: 「\(name)」" + (viewer.failure.map { " · \($0)" } ?? ""))
        } else {
          lines.append("큰 그림: 「\(name)」을 찾지 못함")
        }
      }
      if demo.visionCheck,
        let image = library.images.first(where: { $0.name == demo.reference })
          ?? library.images.first, let bookID = library.bookID,
        let url = await library.store.originalURL(bookID: bookID, id: image.id)
      {
        lines.append("Vision 검사 그림: 「\(image.name)」")
        lines += await Task.detached { ScreenDemo.visionCheck(url: url) }.value
      }
      await waitForCardImages()
      demo.signalReady(lines)
    }

    private func counts() -> String {
      let images = library.images
      let unsorted = images.filter { $0.kind == nil }.count
      var parts = ["그림 \(images.count)장"]
      for kind in ReferenceKind.allCases {
        parts.append("\(kind.label) \(images.filter { $0.kind == kind }.count)장")
      }
      if unsorted > 0 { parts.append("아직 안 나눔 \(unsorted)장") }
      return parts.joined(separator: " · ")
    }

    /// 화면에 놓인 순서(담은 순서)로 센 n번째 카드.
    private func scrollTarget() -> (id: String, label: String)? {
      let pictures = library.pictures(kind)
      guard let n = demo.scrollTo, pictures.indices.contains(n) else { return nil }
      return (pictures[n].id, "\(n)번째 카드 「\(pictures[n].name)」")
    }

    /// 카드는 줄마다 게으르게 만들어, 아직 만들지 않은 카드에는 `scrollTo`가 닿지 않는다. 그래서 스크롤을 한 화면씩
    /// 내리며 `scrollTo`를 불러 보고, 움직이면(그 카드가 만들어졌으면) 거기서 맞춘다.
    private func scroll(to id: String, _ proxy: ScrollViewProxy) async -> Bool {
      func jump() { proxy.scrollTo(id, anchor: .top) }
      guard let scrollView = Self.mainScrollView() else {
        jump()
        return false
      }
      for _ in 0..<400 {
        let before = scrollView.contentOffset.y
        jump()
        try? await Task.sleep(for: .milliseconds(120))
        if abs(scrollView.contentOffset.y - before) > 0.5 {
          // 만든 카드의 실제 높이로 위쪽 자리가 바뀔 수 있어 한 번 더 맞춘다.
          try? await Task.sleep(for: .milliseconds(300))
          jump()
          try? await Task.sleep(for: .milliseconds(300))
          return true
        }
        let bottom =
          scrollView.contentSize.height + scrollView.adjustedContentInset.bottom
          - scrollView.bounds.height
        guard before < bottom - 1 else { return false }
        let next = min(before + scrollView.bounds.height * 0.8, bottom)
        scrollView.setContentOffset(
          CGPoint(x: scrollView.contentOffset.x, y: next), animated: false)
        try? await Task.sleep(for: .milliseconds(120))
      }
      return false
    }

    /// 화면에서 가장 큰 세로 스크롤(참고 스케치 갤러리).
    private static func mainScrollView() -> UIScrollView? {
      guard
        let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
          .first?.windows.first
      else { return nil }
      var best: UIScrollView?
      var stack: [UIView] = [window]
      while let view = stack.popLast() {
        if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.height,
          scroll.bounds.width * scroll.bounds.height
            > (best.map { $0.bounds.width * $0.bounds.height } ?? 0)
        {
          best = scroll
        }
        stack += view.subviews
      }
      return best
    }

    /// 카드를 눌렀을 때(`ReferenceSketchesView.open`)와 같게 연다.
    private func openViewer(_ name: String) -> ReferenceViewerModel? {
      guard let bookID = library.bookID,
        let image = library.images.first(where: { $0.name == name })
      else { return nil }
      let viewer = ReferenceViewerModel(image: image, bookID: bookID, store: library.store)
      viewing = viewer
      return viewer
    }

    private func waitUntilLoaded(_ viewer: ReferenceViewerModel) async {
      for _ in 0..<240 {
        if viewer.display != nil || viewer.failure != nil { break }
        try? await Task.sleep(for: .milliseconds(250))
      }
      // 덮개가 다 올라오고 큰 그림이 한 번 그려질 틈.
      try? await Task.sleep(for: .milliseconds(900))
    }

    /// 화면에 든 카드 그림을 다 불러올 때까지(잠깐 조용할 때까지).
    private func waitForCardImages() async {
      var quiet = 0
      for _ in 0..<120 where quiet < 3 {
        try? await Task.sleep(for: .milliseconds(200))
        quiet = ReferenceCardCache.shared.loading == 0 ? quiet + 1 : 0
      }
    }
  }
#endif

extension View {
  /// 참고 스케치의 스크롤 안쪽에 붙인다. 릴리스에서는 아무것도 하지 않는다.
  @ViewBuilder func referenceScreenDemo(
    library: ReferenceLibraryModel, kind: ReferenceKind, viewing: Binding<ReferenceViewerModel?>
  ) -> some View {
    #if DEBUG
      if let demo = ScreenDemo.current, demo.references {
        modifier(ReferenceScreenDemo(demo: demo, library: library, kind: kind, viewing: viewing))
      } else {
        self
      }
    #else
      self
    #endif
  }
}

/// 처음 보이는 「내 스케치 | 참고 스케치」. 시연 인자(`-demoReferences` 등)가 있으면 탭마다 참고 스케치 쪽이다.
func demoShowsReferences() -> Set<BookTab> {
  #if DEBUG
    if ScreenDemo.current?.references == true { return Set(BookTab.allCases) }
  #endif
  return []
}

/// 책을 열자마자 지금 탭의 「새로 만들기」 창을 띄울지(`-demoNewSheet`).
func demoNewSheet() -> Bool {
  #if DEBUG
    return CommandLine.arguments.contains("-demoNewSheet")
  #else
    return false
  #endif
}
