#if DEBUG
  import FolioCore
  import SwiftUI

  /// 시뮬레이터에는 펜슬이 없어서, 터치가 부르는 것과 같은 모델·엔진·기록·저장 경로를 합성 입력으로 돌리고
  /// 결과를 문서 폴더(`DemoExport/`)에 PNG와 보고서로 남긴다.
  extension EditorModel {
    // MARK: 레이어 조작 되돌리기 (-demoUndo)

    func runUndoDemo(reportTo folder: URL) async {
      var r = DemoReport(title: "레이어 조작 되돌리기")
      let id = "시연-되돌리기"
      await openFreshDemoCharacter(id)
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let base = page.layers[0].id

      useDemoBrush(1, color: .black)
      drawDemoStroke(
        demoLine(from: CGPoint(x: 400, y: 300), to: CGPoint(x: 2000, y: 2100), count: 200) {
          0.3 + 0.7 * sin(Double($0) / 200 * .pi)
        })
      addLayer()
      let red = page.activeLayerID
      useDemoBrush(2, color: .red)
      drawDemoStroke(
        demoLine(from: CGPoint(x: 2300, y: 600), to: CGPoint(x: 3900, y: 1800), count: 160) { _ in 1
        }
      )
      updateLayer(red) {
        $0.name = "빨강"
        $0.opacity = 0.55
      }
      addLayer()
      let blue = page.activeLayerID
      useDemoBrush(3, color: .blue)
      drawDemoStroke(
        demoLine(from: CGPoint(x: 4300, y: 400), to: CGPoint(x: 5700, y: 2000), count: 120) { _ in
          0.8
        })
      updateLayer(blue) {
        $0.name = "파랑(숨김)"
        $0.isVisible = false
      }
      await saveNow()

      let original = page.layers
      let pixels = [red: renderer.layerBytes(red), blue: renderer.layerBytes(blue)]
      let files = [
        red: await store.savedLayerPNG(characterID: id, layerID: red),
        blue: await store.savedLayerPNG(characterID: id, layerID: blue),
      ]
      let composite = renderer.flattenedBytes(layers: page.layers)
      writeDemoPNG(composite, "undo-1-before.png", to: folder)
      r.check(files[red]! != nil && files[blue]! != nil, "그린 레이어의 PNG가 저장됨")
      r.note("레이어(아래→위): \(describe(page.layers))")

      moveLayer(red, by: -1)
      let moved = page.layers
      r.check(moved.map(\.id) == [red, base, blue], "순서 바꾸기: 빨강을 맨 아래로")
      deleteLayer(red)
      deleteLayer(blue)
      await saveNow()
      let deletedComposite = renderer.flattenedBytes(layers: page.layers)
      writeDemoPNG(deletedComposite, "undo-2-deleted.png", to: folder)
      r.check(page.layers.map(\.id) == [base], "빨강·파랑 삭제")
      r.check(
        await store.savedDocument(id)?.layers.map(\.id) == [base],
        "삭제 뒤 document.json에 지운 레이어가 없음")
      let goneRed = await store.savedLayerPNG(characterID: id, layerID: red) == nil
      let goneBlue = await store.savedLayerPNG(characterID: id, layerID: blue) == nil
      r.check(goneRed && goneBlue, "삭제 뒤 layers/의 두 PNG도 지워짐")
      r.note("기록: 되돌리기 \(historyForDemo.undo)칸, \(megabytes(historyForDemo.bytes)) MB")

      undo()
      undo()
      await saveNow()
      r.check(page.layers == moved, "삭제 되돌리기 ×2: 이름·불투명도·보이기·자리가 삭제 전과 같음")
      r.note("레이어(아래→위): \(describe(page.layers))")
      r.check(
        sameBytes(renderer.layerBytes(red), pixels[red]!)
          && sameBytes(renderer.layerBytes(blue), pixels[blue]!),
        "삭제 되돌리기: 두 레이어 픽셀이 삭제 전과 바이트 단위로 같음")
      r.check(await store.savedDocument(id)?.layers == moved, "되돌린 뒤 document.json이 따라감")
      let redFile = await store.savedLayerPNG(characterID: id, layerID: red)
      let blueFile = await store.savedLayerPNG(characterID: id, layerID: blue)
      r.check(
        redFile != nil && redFile == files[red]! && blueFile != nil && blueFile == files[blue]!,
        "되돌린 뒤 layers/<id>.png를 다시 썼고, 삭제 전 파일과 바이트 단위로 같음")
      undo()
      r.check(page.layers == original, "순서 되돌리기")
      let undoneComposite = renderer.flattenedBytes(layers: page.layers)
      writeDemoPNG(undoneComposite, "undo-3-undone.png", to: folder)
      r.check(sameBytes(undoneComposite, composite), "되돌린 합본이 처음 합본과 같음")

      redo()
      redo()
      redo()
      await saveNow()
      let redoneComposite = renderer.flattenedBytes(layers: page.layers)
      writeDemoPNG(redoneComposite, "undo-4-redone.png", to: folder)
      r.check(page.layers.map(\.id) == [base], "다시 하기 ×3: 옮기고 지운 상태로")
      r.check(sameBytes(redoneComposite, deletedComposite), "다시 하기 합본이 삭제 직후 합본과 같음")
      let regoneRed = await store.savedLayerPNG(characterID: id, layerID: red) == nil
      let savedIDs = await store.savedDocument(id)?.layers.map(\.id)
      r.check(regoneRed && savedIDs == [base], "다시 하기 뒤 저장도 따라감(PNG·document.json)")

      while canUndo { undo() }
      r.check(
        page.layers.map(\.id) == [base] && paintedPixels(renderer.layerBytes(base)) == 0,
        "처음까지 되돌리기: 추가한 두 레이어가 빠지고 첫 획도 지워짐")
      for _ in 0..<5 { redo() }
      await saveNow()
      r.check(
        page.layers == original && sameBytes(renderer.layerBytes(red), pixels[red]!)
          && sameBytes(renderer.layerBytes(blue), pixels[blue]!),
        "추가·획 다시 하기 ×5: 레이어 정보와 픽셀이 처음과 같음")
      r.check(
        sameBytes(renderer.flattenedBytes(layers: page.layers), composite),
        "다시 하기 합본이 처음 합본과 같음")

      // 한도: 레이어 텍스처 하나 크기를 재고, 세 장 몫으로 줄인 한도에서 다섯 장을 지운다.
      setHistoryBudgetForDemo(512 * 1024 * 1024)
      addLayer()
      deleteLayer(page.activeLayerID)
      let perLayer = historyForDemo.bytes
      r.note("지운 레이어 한 장이 기록에서 차지하는 크기: \(megabytes(perLayer)) MB (밉맵 포함)")
      setHistoryBudgetForDemo(perLayer * 3)
      var added: [UUID] = []
      for _ in 0..<5 {
        addLayer()
        added.append(page.activeLayerID)
      }
      for layer in added { deleteLayer(layer) }
      let kept = historyForDemo
      r.check(
        kept.bytes <= perLayer * 3 && kept.undo == 3,
        "한도(3장 몫)를 넘자 오래된 기록부터 버림: 남은 \(kept.undo)칸, \(megabytes(kept.bytes)) MB")
      while canUndo { undo() }
      let restored = page.layers.map(\.id)
      r.check(
        Array(added[2...]).allSatisfy(restored.contains) && !restored.contains(added[0])
          && !restored.contains(added[1]),
        "남은 기록으로 최근 지운 세 장만 돌아옴")
      setHistoryBudgetForDemo(512 * 1024 * 1024)
      await saveNow()

      finishDemo(r, file: "undo-report.txt", folder: folder)
    }

    // MARK: 예측 터치·필압 확정 (-demoPencil)

    func runPencilDemo(reportTo folder: URL) async {
      var r = DemoReport(title: "예측 터치·필압 확정")
      await openFreshDemoCharacter("시연-펜슬")
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      // 펜: 필압이 지름을 바꾸고 손떨림 보정이 있어, 상태를 건드리면 결과가 바로 달라진다.
      useDemoBrush(1, color: .black)
      let layer = page.activeLayerID
      r.note("브러시: \(currentBrush.name), 크기 \(currentBrush.size), 손떨림 보정 \(currentBrush.smoothing)")

      // 1. 예측 — 예측분은 늘 진짜 경로(y 600) 아래로 꺾어, 진짜 획이 닿지 않는 곳(y 660 아래)에 남는지 본다.
      let path = demoLine(from: CGPoint(x: 400, y: 600), to: CGPoint(x: 1600, y: 600), count: 80) {
        _ in 0.8
      }
      drawDemoStroke(path)
      let reference = renderer.layerBytes(layer)
      undo()

      let area = CGRect(x: 0, y: 660, width: renderer.canvasSize.width, height: 600)
      func veer(_ p: StrokeInput) -> [StrokeInput] {
        (1...6).map {
          StrokeInput(
            location: CGPoint(
              x: p.location.x + Double($0) * 12, y: p.location.y + 80 + Double($0) * 30),
            pressure: 1)
        }
      }
      _ = beginStroke()
      var shownPrediction = 0
      var afterNextInput = -1
      let chunks = stride(from: 0, to: path.count, by: 4).map {
        Array(path[$0..<min($0 + 4, path.count)])
      }
      for (i, chunk) in chunks.enumerated() {
        // 11번째 묶음은 예측 없이 넣어, 앞 묶음의 예측분이 버려지는지 본다.
        addSamples(
          chunk.map { StrokeSample(input: $0) }, predicted: i == 10 ? [] : veer(chunk.last!))
        canvasView?.drawNow()
        if i == 9 {
          let live = renderer.flattenedBytes(layers: page.layers, liveStroke: true)
          shownPrediction = paintedPixels(live, in: area)
          writeDemoPNG(live, "pencil-1-prediction-live.png", to: folder)
        }
        if i == 10 {
          afterNextInput = paintedPixels(
            renderer.flattenedBytes(layers: page.layers, liveStroke: true), in: area)
        }
      }
      let beforeLift = paintedPixels(
        renderer.flattenedBytes(layers: page.layers, liveStroke: true), in: area)
      finishStroke()
      canvasView?.drawNow()
      let committed = renderer.layerBytes(layer)
      writeDemoPNG(
        renderer.flattenedBytes(layers: page.layers), "pencil-2-after-lift.png", to: folder)
      r.check(shownPrediction > 0, "예측분이 그리는 중 화면 합본에 보임 (예측 영역 \(shownPrediction) px)")
      r.check(afterNextInput == 0, "다음 입력이 오면 앞의 예측분을 버림 (예측 영역 \(afterNextInput) px)")
      r.check(beforeLift > 0, "손 떼기 직전 마지막 예측분이 보임 (\(beforeLift) px)")
      r.check(paintedPixels(committed, in: area) == 0, "손을 떼면 예측분이 레이어에 남지 않음")
      r.check(
        sameBytes(committed, reference),
        "예측을 섞어 그린 획 == 예측 없이 그린 획, 바이트 단위 (다른 픽셀 \(differingPixels(committed, reference)))")
      undo()

      // 2. 필압 확정 — 처음·끝 10점은 추정 0.2로 들어왔다가 1.0으로 확정된다(펜슬이 흔히 그런 자리).
      let line = demoLine(from: CGPoint(x: 400, y: 1200), to: CGPoint(x: 1600, y: 1200), count: 80)
      {
        _ in 0.6
      }
      let estimated = Set(Array(0..<10) + Array(70..<80))
      let truth = line.enumerated().map { i, p in
        StrokeInput(location: p.location, pressure: estimated.contains(i) ? 1 : p.pressure)
      }
      let guess = line.enumerated().map { i, p in
        StrokeInput(location: p.location, pressure: estimated.contains(i) ? 0.2 : p.pressure)
      }
      let samples = guess.enumerated().map { i, input in
        StrokeSample(input: input, estimationIndex: estimated.contains(i) ? 5000 + i : nil)
      }
      func updates(_ range: Range<Int>) -> [ForceUpdate] {
        range.map { ForceUpdate(estimationIndex: 5000 + $0, pressure: 1, isFinal: true) }
      }
      drawDemoStroke(truth)
      let truthBytes = renderer.layerBytes(layer)
      undo()
      drawDemoStroke(guess)
      let guessBytes = renderer.layerBytes(layer)
      writeDemoPNG(
        renderer.flattenedBytes(layers: page.layers), "pencil-3-estimated.png", to: folder)
      undo()
      r.note("추정값 획과 확정값 획의 다른 픽셀: \(differingPixels(guessBytes, truthBytes))")

      // 2-1. 그리는 중에 처음 10점, 펜을 뗀 뒤에 끝 10점이 확정된다.
      let undoBefore = historyForDemo.undo
      _ = beginStroke()
      addSamples(Array(samples[0..<30]))
      let changedWhileDrawing = updateForce(updates(0..<10))
      addSamples(Array(samples[30...]))
      finishStroke()
      canvasView?.drawNow()
      let waiting = isAwaitingForceForDemo && historyForDemo.undo == undoBefore
      let changedAfterLift = updateForce(updates(70..<80))
      canvasView?.drawNow()
      let settled = !isAwaitingForceForDemo && historyForDemo.undo == undoBefore + 1
      let confirmed = renderer.layerBytes(layer)
      writeDemoPNG(
        renderer.flattenedBytes(layers: page.layers), "pencil-4-confirmed.png", to: folder)
      r.check(changedWhileDrawing, "그리는 중 온 확정값으로 획을 다시 찍음")
      r.check(waiting, "펜을 뗀 뒤 확정을 기다리는 동안은 레이어에 합치지 않음")
      r.check(changedAfterLift && settled, "뗀 뒤 온 확정값도 반영하고, 다 오자 바로 레이어에 합침")
      r.check(
        sameBytes(confirmed, truthBytes),
        "다시 그린 획 == 처음부터 확정값으로 그린 획, 바이트 단위 (다른 픽셀 \(differingPixels(confirmed, truthBytes)))")
      r.check(
        differingPixels(confirmed, guessBytes) > 0,
        "다시 그린 획이 추정값 획과 다름 (다른 픽셀 \(differingPixels(confirmed, guessBytes)))")
      undo()

      // 2-2. 기다리는 시간이 지나면 추정값 그대로 합치고, 그 뒤에 온 값은 버린다.
      _ = beginStroke()
      addSamples(samples)
      finishStroke()
      try? await Task.sleep(for: EditorModel.forceSettleWindow + .milliseconds(300))
      let settledByTimeout = !isAwaitingForceForDemo
      let lateChanged = updateForce(updates(0..<10) + updates(70..<80))
      r.check(settledByTimeout, "기다리는 시간(\(EditorModel.forceSettleWindow))이 지나면 추정값 그대로 합침")
      r.check(
        !lateChanged && sameBytes(renderer.layerBytes(layer), guessBytes),
        "합친 뒤 늦게 온 확정값은 무시(레이어 == 추정값 획)")
      undo()

      // 2-3. 기다리는 중에 다음 획이 시작되면 그 자리에서 합친다.
      _ = beginStroke()
      addSamples(samples)
      finishStroke()
      _ = beginStroke()
      let settledByNextStroke = !isAwaitingForceForDemo
      cancelStroke()
      r.check(
        settledByNextStroke && sameBytes(renderer.layerBytes(layer), guessBytes)
          && !updateForce(updates(0..<10)),
        "기다리는 중 다음 획이 시작되면 그 자리에서 합치고, 뒤에 온 값은 무시")
      undo()

      // 2-4. 기다리는 중에 되돌리기를 누르면 먼저 합친 뒤 그 획을 되돌린다.
      _ = beginStroke()
      addSamples(samples)
      finishStroke()
      undo()
      let emptyAfterUndo = paintedPixels(renderer.layerBytes(layer)) == 0
      redo()
      r.check(
        emptyAfterUndo && sameBytes(renderer.layerBytes(layer), guessBytes),
        "기다리는 중 되돌리기: 그 획이 되돌려지고, 다시 하기로 돌아옴")
      await saveNow()

      finishDemo(r, file: "pencil-report.txt", folder: folder)
    }

    // MARK: 도움

    private func useDemoBrush(_ index: Int, color: Color) {
      selectBrush(brushes[index].id)
      try? renderer.setTip(
        alpha: roundTipAlpha(size: 128, hardness: currentBrush.hardness), size: 128)
      tool = .brush
      self.color = color
    }

    private func drawDemoStroke(_ points: [StrokeInput]) {
      guard beginStroke() else { return }
      addSamples(points.map { StrokeSample(input: $0) })
      finishStroke()
    }

    private func demoLine(
      from a: CGPoint, to b: CGPoint, count: Int, pressure: (Int) -> Double
    ) -> [StrokeInput] {
      (0...count).map { i in
        let t = Double(i) / Double(count)
        return StrokeInput(
          location: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t),
          pressure: pressure(i))
      }
    }

    private func writeDemoPNG(_ rgba: [UInt8]?, _ name: String, to folder: URL) {
      let size = renderer.canvasSize
      guard let rgba,
        let png = PNG.encode(rgba: rgba, width: Int(size.width), height: Int(size.height))
      else { return }
      try? png.write(to: folder.appending(path: name), options: .atomic)
    }

    private func paintedPixels(_ rgba: [UInt8]?, in rect: CGRect? = nil) -> Int {
      guard let rgba else { return -1 }
      let width = Int(renderer.canvasSize.width)
      let height = Int(renderer.canvasSize.height)
      let r = (rect ?? CGRect(x: 0, y: 0, width: width, height: height)).integral
      let x0 = max(0, Int(r.minX))
      let x1 = min(width, Int(r.maxX))
      let y0 = max(0, Int(r.minY))
      let y1 = min(height, Int(r.maxY))
      guard x0 < x1, y0 < y1 else { return 0 }
      return rgba.withUnsafeBufferPointer { p in
        var n = 0
        for y in y0..<y1 {
          var i = (y * width + x0) * 4 + 3
          for _ in x0..<x1 {
            if p[i] != 0 { n += 1 }
            i += 4
          }
        }
        return n
      }
    }

    private func describe(_ layers: [LayerInfo]) -> String {
      layers.map {
        "\($0.name)(불투명도 \(Int(($0.opacity * 100).rounded()))%\($0.isVisible ? "" : ", 숨김"))"
      }
      .joined(separator: " · ")
    }

    private func finishDemo(_ report: DemoReport, file: String, folder: URL) {
      try? report.text.write(to: folder.appending(path: file), atomically: true, encoding: .utf8)
      message =
        "\(report.title): \(report.failures == 0 ? "모두 통과" : "실패 \(report.failures)건") — \(file)"
    }
  }

  // MARK: 비율 고치기 (-demoProportions)

  extension EditorModel {
    static let proportionsDemoID = "시연-비율"

    /// 손잡이 끌기·숫자·프리셋·추출·불러오기·옛 문서를 터치와 같은 경로(캔버스 뷰의 손잡이 함수)로 돌린다.
    /// 끝나면 고친 비율의 설정화를 「비율 고치기」를 켠 채로 둔다(스크린샷용).
    func runProportionsDemo(reportTo folder: URL) async {
      var r = DemoReport(title: "비율 고치기·프리셋·proportions.json")
      let id = Self.proportionsDemoID
      await openFreshDemoCharacter(id)
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      for preset in presets.presets where preset.name.hasPrefix("시연") {
        await deletePreset(preset.id)
      }
      guard let canvas = await waitForCanvas() else {
        r.check(false, "캔버스 뷰가 없음")
        finishDemo(r, file: "proportions-report.txt", folder: folder)
        return
      }
      canvas.fit()
      await waitForGuide()

      useDemoBrush(1, color: .black)
      drawDemoStroke(
        demoLine(from: CGPoint(x: 700, y: 300), to: CGPoint(x: 1700, y: 2100), count: 160) {
          0.3 + 0.7 * sin(Double($0) / 160 * .pi)
        })
      let layer = page.activeLayerID
      let drawn = renderer.layerBytes(layer)
      let undoBefore = historyForDemo.undo
      let base = character.proportions
      let unit = Format.headPx(heads: base.heads)
      r.note("시작: \(describe(base))")

      setEditingProportions(true)
      r.check(editsProportions, "「비율 고치기」 켜짐 — 손잡이가 보이고 펜슬 입력은 손잡이만 끈다")

      // 1. 어깨선을 선 이름 칸에서 위로 머리 0.2. 끄는 중간에 미리보기가 깔리는지 본다.
      let shoulderY = ProportionHandle.lineY(.shoulder, in: base)
      let grabbed = canvas.beginHandleDrag(
        at: canvas.viewPoint(fromCanvas: CGPoint(x: 120, y: shoulderY)))
      for i in 1...6 {
        canvas.moveHandleDrag(
          to: canvas.viewPoint(
            fromCanvas: CGPoint(x: 120, y: shoulderY - 0.1 * unit * Double(i) / 6)))
      }
      await waitForGuide()
      let previewWhileDragging = renderer.showsGuidePreview
      for i in 1...6 {
        canvas.moveHandleDrag(
          to: canvas.viewPoint(
            fromCanvas: CGPoint(x: 120, y: shoulderY - 0.1 * unit - 0.1 * unit * Double(i) / 6)))
      }
      canvas.endHandleDrag()
      await waitForGuide()
      r.check(
        grabbed && abs(character.proportions.shoulder - (base.shoulder + 0.2)) < 1e-9,
        "선 이름 칸에서 어깨선을 위로 끔: \(formatHeight(base.shoulder)) → \(formatHeight(character.proportions.shoulder))"
      )
      r.check(previewWhileDragging, "끄는 동안 기초선 자리에 가벼운 미리보기가 깔림")
      r.check(!renderer.showsGuidePreview, "손을 떼자 정식 기초선으로 다시 그리고 미리보기를 걷음")
      let previews = guideTimingsForDemo.filter(\.preview).map(\.duration)
      let fulls = guideTimingsForDemo.filter { !$0.preview }.map(\.duration)
      r.note(
        "기초선 그리기 시간 — 미리보기(1/3 크기) \(milliseconds(previews)), 정식(6000×2400) \(milliseconds(fulls))")

      // 2. 가랑이선은 옆 칸에서, 무릎선은 뒤 칸에서 끈다.
      let crotchY = ProportionHandle.lineY(.crotch, in: character.proportions)
      let side = Format.panels[1]
      dragHandle(
        canvas, from: CGPoint(x: side.left + 300, y: crotchY), by: CGVector(dx: 40, dy: 0.25 * unit)
      )
      r.check(
        abs(character.proportions.crotch - (base.crotch - 0.25)) < 1e-9,
        "옆 칸에서 가랑이선을 아래로 끔: \(formatHeight(base.crotch)) → \(formatHeight(character.proportions.crotch))"
      )
      let kneeY = ProportionHandle.lineY(.knee, in: character.proportions)
      let back = Format.panels[2]
      dragHandle(
        canvas, from: CGPoint(x: back.left + 1500, y: kneeY), by: CGVector(dx: 0, dy: -0.1 * unit))
      r.check(
        abs(character.proportions.knee - (base.knee + 0.1)) < 1e-9,
        "뒤 칸에서 무릎선을 위로 끔: \(formatHeight(base.knee)) → \(formatHeight(character.proportions.knee))")

      // 3. 범위를 넘게 끌면 끝에서 멈춘다: 무릎선을 가랑이 위까지 끌어 올렸다가 되돌린다.
      let kneeBefore = character.proportions.knee
      let kneeNow = ProportionHandle.lineY(.knee, in: character.proportions)
      dragHandle(
        canvas, from: CGPoint(x: back.left + 1500, y: kneeNow), by: CGVector(dx: 0, dy: -3 * unit))
      let stopped = character.proportions.knee
      r.check(
        abs(stopped - (character.proportions.crotch - ProportionSet.minimumGap)) < 1e-9,
        "무릎선을 가랑이 너머로 끌면 가랑이 − 0.1(\(formatHeight(stopped)))에서 멈춤")
      setProportion(.knee, to: kneeBefore)

      // 4. 정면 칸 관절: 오른쪽 어깨를 오른쪽으로, 왼쪽 고관절을 왼쪽으로 — 폭 하나라 좌우가 함께 벌어진다.
      let rightShoulder = ProportionHandle.jointPoint(
        .shoulderWidth, side: 1, in: character.proportions)
      dragHandle(canvas, from: rightShoulder, by: CGVector(dx: 0.2 * unit, dy: 12))
      r.check(
        abs(character.proportions.shoulderWidth - (base.shoulderWidth + 0.4)) < 1e-9,
        "정면 오른쪽 어깨 손잡이를 오른쪽으로 끔: 어깨 폭 \(formatHeight(base.shoulderWidth)) → \(formatHeight(character.proportions.shoulderWidth))"
      )
      let leftHip = ProportionHandle.jointPoint(.hipWidth, side: -1, in: character.proportions)
      dragHandle(canvas, from: leftHip, by: CGVector(dx: -0.05 * unit, dy: 0))
      r.check(
        abs(character.proportions.hipWidth - (base.hipWidth + 0.1)) < 1e-9,
        "정면 왼쪽 고관절 손잡이를 왼쪽으로 끔: 골반 폭 \(formatHeight(base.hipWidth)) → \(formatHeight(character.proportions.hipWidth))"
      )
      let center = ProportionHandle.frontPanel.centerX
      let l = ProportionHandle.jointPoint(.shoulderWidth, side: -1, in: character.proportions)
      let rr = ProportionHandle.jointPoint(.shoulderWidth, side: 1, in: character.proportions)
      r.check(
        abs((rr.x - center) - (center - l.x)) < 1e-9,
        "어깨 손잡이 좌우 대칭: 중심에서 ±\(formatHeight((rr.x - center) / unit)) 머리")

      // 5. 손잡이가 없는 곳을 펜슬로 누르면 아무것도 바뀌지 않는다.
      let empty = canvas.beginHandleDrag(
        at: canvas.viewPoint(fromCanvas: CGPoint(x: 3120, y: 1000)))
      r.check(!empty, "손잡이가 없는 곳(옆 칸 몸통)은 잡히지 않음")

      // 6. 숫자로: 팔 길이 1.25배, 범위 밖 값은 끝으로 끌어당김.
      setProportion(.armReach, to: base.armReach * 1.25)
      r.check(
        abs(character.proportions.armReach - base.armReach * 1.25) < 1e-9,
        "숫자로 팔 길이 \(formatHeight(base.armReach)) → \(formatHeight(character.proportions.armReach))")
      setProportion(.hand, to: 99)
      let handMax = character.proportions.allowedRange(.hand).upperBound
      r.check(
        character.proportions.hand == handMax,
        "범위 밖 숫자(손 크기 99)는 끝(\(formatHeight(handMax)))으로")
      setProportion(.hand, to: base.hand)

      r.check(
        sameBytes(renderer.layerBytes(layer), drawn), "손잡이를 끄는 동안 그림 레이어에 획이 생기지 않음")
      r.check(historyForDemo.undo == undoBefore, "비율 변경은 되돌리기 기록에 들어가지 않음")
      await saveNow()
      let edited = character.proportions
      let saved = await store.savedDocument(id)
      r.check(saved?.proportions == edited, "자동 저장: document.json의 proportions가 고친 비율과 같음")
      r.check(headsChangeDiscardsEdits, "고친 뒤 등신을 바꾸려 하면 확인을 받는다(isDefault 아님)")
      r.note("고친 비율: \(describe(edited))")

      // 7. 프리셋: 저장 → 다른 캐릭터에 입히기 → 이름 바꾸기 → 지우기(이미 입힌 캐릭터는 그대로).
      let failure = await savePreset(named: "  ")
      r.check(failure != nil && presets.presets.allSatisfy { !$0.name.isEmpty }, "빈 이름은 저장하지 않음")
      _ = await savePreset(named: "시연 긴 팔")
      let preset = presets.presets.last { $0.name == "시연 긴 팔" }
      let stored = await store.loadPresets()
      r.check(
        preset?.proportions == edited
          && stored?.preset(preset?.id ?? UUID())?.proportions == edited,
        "프리셋 「시연 긴 팔」 저장 — proportionPresets.json에도 같은 값")
      let other = "시연-비율-입히기"
      await openFreshDemoCharacter(other)
      if let preset { applyPreset(preset.id) }
      await saveNow()
      r.check(character.proportions == edited, "다른 캐릭터(\(other))에 입히니 값이 같음")
      if let preset { _ = await renamePreset(preset.id, to: "시연 프리셋") }
      let renamed = await store.loadPresets()?.presets.first { $0.id == preset?.id }?.name
      r.check(renamed == "시연 프리셋", "이름 바꾸기가 파일에 남음: \(renamed ?? "없음")")
      if let preset { await deletePreset(preset.id) }
      let afterDelete = await store.loadPresets()
      let keptOther = await store.savedDocument(other)?.proportions
      r.check(
        afterDelete?.preset(preset?.id ?? UUID()) == nil && keptOther == edited
          && character.proportions == edited,
        "프리셋을 지워도 이미 입힌 캐릭터의 비율은 그대로")
      await open(.character(id))
      r.check(character.proportions == edited, "다시 연 \(id)의 비율이 저장한 값과 같음")
      setEditingProportions(true)

      // 8. 추출: 칸별 PNG와 proportions.json. 다시 읽어 같은 값인지 본다.
      do {
        let names = try await exportPanels(to: folder)
        let url = folder.appending(path: "\(id)/\(ProportionsFile.fileName)")
        let data = try Data(contentsOf: url)
        let decoded = try ProportionsFile.decode(data)
        let p = decoded.proportions
        let round = { (v: Double) in (v * 1000).rounded() / 1000 }
        let same =
          decoded.id == id && p.heads == edited.heads && p.shoulder == round(edited.shoulder)
          && p.crotch == round(edited.crotch) && p.knee == round(edited.knee)
          && p.shoulderWidth == round(edited.shoulderWidth) && p.hipWidth == round(edited.hipWidth)
        r.check(
          names.contains(ProportionsFile.fileName), "추출한 파일: \(names.joined(separator: ", "))")
        r.check(same, "추출한 proportions.json을 decode하면 같은 값(소수 셋째 자리)")
        r.note("proportions.json:\n" + String(decoding: data, as: UTF8.self))
      } catch {
        r.check(false, "추출 실패: \(error)")
      }

      // 9. 규칙을 어긴 파일은 거절하고 아무것도 바꾸지 않는다.
      let before = character.proportions
      let invalid = """
        { "format": "proportions", "version": 1, "id": "leader", "heads": 7,
          "lines":  { "chin": 5.5, "shoulder": 3.4, "crotch": 3.5, "knee": 1.75 },
          "widths": { "shoulder": 4, "hip": 0.7 } }
        """
      let invalidURL = folder.appending(path: "invalid-proportions.json")
      try? Data(invalid.utf8).write(to: invalidURL, options: .atomic)
      let rejection = importProportions(from: invalidURL)
      r.check(
        rejection != nil && character.proportions == before, "규칙을 어긴 파일은 거절하고 비율은 그대로")
      r.note("거절 문구:\n" + (rejection ?? "없음"))
      let newer = #"{ "format": "proportions", "version": 2, "id": "leader" }"#
      let newerRejection = importProportions(Data(newer.utf8))
      r.check(
        newerRejection != nil && character.proportions == before,
        "더 새 version 파일도 거절: \(newerRejection ?? "")")
      let valid = """
        { "format": "proportions", "version": 1, "id": "leader", "heads": 5,
          "lines":  { "chin": 4, "shoulder": 3.6, "crotch": 2.0, "knee": 1.0 },
          "widths": { "shoulder": 1.4, "hip": 0.6 } }
        """
      let accepted = importProportions(Data(valid.utf8))
      r.check(
        accepted == nil && character.heads == 5 && character.proportions.crotch == 2
          && character.proportions.shoulderWidth == 1.4,
        "규칙에 맞는 파일(leader, 5등신)은 불러와 지금 캐릭터의 비율로 씀")
      applyProportions(edited)

      // 10. 비율이 들어오기 전에 저장한 document.json(proportions 키 없음)이 그대로 열린다.
      await checkLegacyDocument(&r)
      await open(.character(id))
      setEditingProportions(true)
      await saveNow()
      await waitForGuide()
      r.check(character.proportions == edited, "끝: \(id)을 고친 비율로 열어 둠")
      finishDemo(r, file: "proportions-report.txt", folder: folder)
    }

    private func checkLegacyDocument(_ r: inout DemoReport) async {
      let legacyID = "시연-옛문서"
      let base = URL.documentsDirectory.appending(
        path: "Characters/\(legacyID)", directoryHint: .isDirectory)
      try? FileManager.default.removeItem(at: base)
      let layerID = UUID()
      let json = """
        {"id":"\(legacyID)","heads":5.5,"guideVisible":true,"guideOpacity":1,
         "layers":[{"id":"\(layerID.uuidString)","name":"옛 그림","isVisible":true,"opacity":0.8}],
         "activeLayerID":"\(layerID.uuidString)"}
        """
      let (w, h) = (Format.canvasWidth, Format.canvasHeight)
      var rgba = [UInt8](repeating: 0, count: w * h * 4)
      for y in 1000..<1400 {
        for x in 2600..<3600 {
          let i = (y * w + x) * 4
          (rgba[i], rgba[i + 1], rgba[i + 2], rgba[i + 3]) = (200, 30, 30, 255)
        }
      }
      do {
        try FileManager.default.createDirectory(
          at: base.appending(path: "layers"), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: base.appending(path: "document.json"))
        try PNG.encode(rgba: rgba, width: w, height: h)?.write(
          to: base.appending(path: "layers/\(layerID.uuidString).png"))
      } catch {
        r.check(false, "옛 형식 문서를 쓰지 못함: \(error)")
        return
      }
      await open(.character(legacyID))
      r.check(
        character.id == legacyID && character.proportions == .defaults(heads: 5.5),
        "옛 형식 document.json(proportions 없음, heads 5.5)이 열리고 비율은 5.5등신 기본값")
      r.check(
        character.layers.map(\.name) == ["옛 그림"] && character.layers[0].opacity == 0.8
          && paintedPixels(renderer.layerBytes(layerID)) == 1000 * 400,
        "옛 문서의 레이어(이름·불투명도)와 그림 픽셀이 그대로")
      writeDemoPNG(
        renderer.flattenedBytes(layers: page.layers), "proportions-legacy-layer.png",
        to: URL.documentsDirectory.appending(path: "DemoExport"))
      // 열기만 하면 저장하지 않으므로 문서를 한 번 바꾼 것으로 둔다.
      setGuideVisible(page.guideVisible)
      await saveNow()
      let resaved = await store.savedDocument(legacyID)
      r.check(
        resaved?.proportions == .defaults(heads: 5.5) && resaved?.layers.count == 1,
        "옛 문서를 다시 저장하면 proportions가 들어가고 레이어는 그대로")
    }

    /// 스크린샷용: 고치기 전 기본 비율에서 「비율 고치기」를 켠 설정화.
    func showProportionHandlesForDemo() async {
      await openFreshDemoCharacter("시연-손잡이")
      useDemoBrush(1, color: .black)
      drawDemoStroke(
        demoLine(from: CGPoint(x: 700, y: 300), to: CGPoint(x: 1700, y: 2100), count: 160) {
          0.3 + 0.7 * sin(Double($0) / 160 * .pi)
        })
      setEditingProportions(true)
      await saveNow()
    }

    /// 스크린샷용: 정면 오른쪽 어깨 손잡이를 잡고 끄는 도중(손을 떼지 않음) — 미리보기와 값 표시를 본다.
    func holdProportionDragForDemo() async {
      if character.id != Self.proportionsDemoID { await open(.character(Self.proportionsDemoID)) }
      setEditingProportions(true)
      guard let canvas = await waitForCanvas() else { return }
      canvas.fit()
      await waitForGuide()
      let p = character.proportions
      let unit = Format.headPx(heads: p.heads)
      let start = ProportionHandle.jointPoint(.shoulderWidth, side: 1, in: p)
      guard canvas.beginHandleDrag(at: canvas.viewPoint(fromCanvas: start)) else { return }
      for i in 1...8 {
        canvas.moveHandleDrag(
          to: canvas.viewPoint(
            fromCanvas: CGPoint(x: start.x + 0.15 * unit * Double(i) / 8, y: start.y)))
      }
    }

    /// 스크린샷용: 시연 캐릭터의 비율을 복사한 장면(정면, 서기, 전신) — 옛 장면을 옮길 때처럼.
    /// `edited`가 아니면 기본 비율 캐릭터로 같은 장면을 만든다.
    func showProportionSceneForDemo(edited: Bool) async {
      if edited {
        if character.id != Self.proportionsDemoID { await open(.character(Self.proportionsDemoID)) }
      } else {
        await openFreshDemoCharacter("시연-기본")
      }
      let source = character
      if let error = await openFreshDemoScene(
        "demo-proportions", name: "비율 장면", proportions: source.proportions)
      {
        message = error
        return
      }
      applyQuickFraming(shot: .full, angle: .eye, direction: 0)
      await saveNow()
      message = "\(source.id): \(describe(source.proportions))"
    }

    private func dragHandle(_ canvas: CanvasMTKView, from start: CGPoint, by delta: CGVector) {
      guard canvas.beginHandleDrag(at: canvas.viewPoint(fromCanvas: start)) else { return }
      for i in 1...10 {
        let t = Double(i) / 10
        canvas.moveHandleDrag(
          to: canvas.viewPoint(
            fromCanvas: CGPoint(x: start.x + delta.dx * t, y: start.y + delta.dy * t)))
      }
      canvas.endHandleDrag()
    }

    /// 실행 인자로 시작한 시연은 화면이 뜨기 전에 돌기 시작하므로, 캔버스 뷰가 자리를 잡을 때까지 기다린다.
    private func waitForCanvas() async -> CanvasMTKView? {
      for _ in 0..<250 {
        if let canvas = canvasView, canvas.bounds.width > 0 { return canvas }
        try? await Task.sleep(for: .milliseconds(20))
      }
      return canvasView
    }

    private func waitForGuide() async {
      for _ in 0..<500 where isRenderingGuideForDemo {
        try? await Task.sleep(for: .milliseconds(20))
      }
    }

    private func describe(_ p: ProportionSet) -> String {
      "\(formatHeight(p.heads))등신, "
        + ProportionSet.Measure.allCases.map { "\($0.label) \(formatHeight(p[$0]))" }
        .joined(separator: " · ")
    }

    private func milliseconds(_ durations: [Duration]) -> String {
      guard !durations.isEmpty else { return "없음" }
      let ms = durations.map {
        Double($0.components.attoseconds) / 1e15 + Double($0.components.seconds) * 1000
      }
      return String(
        format: "평균 %.1f ms(%d번, 최대 %.1f ms)", ms.reduce(0, +) / Double(ms.count), ms.count,
        ms.max()!)
    }
  }

  // MARK: 장면 구도 잡기 (-demoSceneFraming)

  extension EditorModel {
    /// 캔버스 손동작이 부르는 것과 같은 모델 함수(`beginCameraGesture`·`moveCamera`·`endCameraGesture`)로
    /// 끌기·벌리기·옮기기·돌리기를 재현하고, 끄는 동안 미리보기가 몇 ms 걸리는지 잰다. `pose`면 점프 준비 + 아래에서
    /// 올려다본 광각 구도로 끝내고, `draw`면 「이 구도로 그리기」 뒤에 획을 그어 그리기 상태로 끝낸다.
    func runSceneFramingDemo(reportTo folder: URL, pose: Bool, draw: Bool) async {
      var r = DemoReport(title: "장면 구도 잡기")
      let id = "시연-구도"
      await openFreshDemoCharacter(id)
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      if let error = await openFreshDemoScene("demo-framing", name: "구도 잡기") {
        r.check(false, "장면을 만들지 못함: \(error)")
        finishDemo(r, file: "scene-framing-report.txt", folder: folder)
        return
      }
      guard await waitForCanvas() != nil, let sceneID = scene?.id else {
        r.check(false, "캔버스 뷰가 없음")
        finishDemo(r, file: "scene-framing-report.txt", folder: folder)
        return
      }
      await waitForGuide()
      let proportions = scene?.proportions ?? .defaults(heads: Format.headsDefault)
      r.check(proportions == .defaults(heads: Format.headsDefault), "새 장면의 몸은 0단계 기본값")
      r.check(isFramingScene, "새 장면은 구도 잡기로 열림")
      r.check(!beginStroke(), "구도 잡기 중에는 획을 시작하지 않음")
      let quick = SceneCameraState.quick(
        shot: .full, angle: .eye, direction: 30, lens: .standard, motion: .stand, aspect: .wide,
        proportions: proportions)
      r.check(scene?.settings.camera == quick, "처음 카메라 = 빠른 구도(전신 · 눈높이 · 30° · 표준)")

      // 1. 펜슬·한 손가락 끌기: 프레임 짧은 변의 ¼만큼 오른쪽, ⅛만큼 위로 — 1.5초 동안 16 ms마다 조금씩.
      guideTimingsForDemo.removeAll()
      let steps = 90
      beginCameraGesture()
      var sawPreview = false
      for _ in 0..<steps {
        moveCamera(orbit: CGVector(dx: 0.25 / Double(steps), dy: -0.125 / Double(steps)))
        try? await Task.sleep(for: .milliseconds(16))
        sawPreview = sawPreview || renderer.showsGuidePreview
      }
      let orbitLive = liveCamera
      endCameraGesture()
      await waitForGuide()
      let previews = guideTimingsForDemo.filter(\.preview).map(\.duration)
      let full = guideTimingsForDemo.filter { !$0.preview }.map(\.duration)
      let orbited = scene?.settings.camera
      r.check(
        sawPreview && orbitLive != nil && orbited == orbitLive,
        "끄는 동안 미리보기가 깔리고, 손을 떼면 끄던 카메라가 장면에 들어감")
      r.check(
        abs((orbited?.direction ?? -1) - 0) < 1e-6 && abs((orbited?.pitch ?? 0) - 15) < 1e-6,
        "가로로 ¼ → 방향 30° → 0°(마네킹이 카메라를 봄), 위로 ⅛ → 높이각 +15°(올려다봄)")
      r.check(!renderer.showsGuidePreview, "손을 뗀 뒤 미리보기를 걷고 정식 가이드를 깜")
      r.note("끄는 동안 미리보기(1280×720, 계산·그리기·텍스처 올리기): \(milliseconds(previews))")
      r.note("  — \(steps)번(16 ms 간격) 움직이는 동안 \(previews.count)장을 그림(밀린 것은 마지막 값만 그림)")
      r.note("손을 뗀 뒤 정식(3840×2160): \(milliseconds(full))")

      // 2. 두 손가락: 벌리기 1.5배 + 끌기(왼쪽 아래로) + 돌리기 12°.
      let before = scene?.settings.camera
      beginCameraGesture()
      for _ in 0..<30 {
        moveCamera(
          pan: CGVector(dx: -0.12 / 30, dy: 0.06 / 30), scale: pow(1.5, 1.0 / 30),
          rotation: 12.0 / 30)
        try? await Task.sleep(for: .milliseconds(16))
      }
      endCameraGesture()
      let twoFinger = scene?.settings.camera
      if let before, let twoFinger {
        r.check(
          abs(twoFinger.distance - before.distance / 1.5) < 1e-6
            && abs(twoFinger.roll - 12) < 1e-6
            && abs(twoFinger.frame.x - (before.frame.x - 0.12 * 2160 / 3840)) < 1e-6
            && abs(twoFinger.frame.y - (before.frame.y + 0.06)) < 1e-6,
          "두 손가락: 거리 ÷1.5, 기울기 +12°, 프레임 위치가 손가락만큼 옮겨 감")
      }
      // 3. 반대로 11° 돌리면 남은 1°는 0에 붙는다.
      beginCameraGesture()
      moveCamera(rotation: -11)
      endCameraGesture()
      r.check(scene?.settings.camera?.roll == 0, "기울기를 0 가까이 돌려놓으면 0에 붙음")
      // 4. 거리 하한: 크게 벌려도 카메라가 몸 안으로 들어가지 않는다.
      beginCameraGesture()
      moveCamera(scale: 1000)
      endCameraGesture()
      if let near = scene?.settings.camera {
        let limit = CameraControl(settings: scene!.settings, proportions: proportions)
          .minimumDistance(near)
        r.check(abs(near.distance - limit) < 1e-9, "크게 벌리면 거리 하한(\(formatHeight(limit)))에서 멈춤")
      }

      // 5. 빠른 구도 메뉴와 렌즈.
      applyQuickFraming(shot: .full, angle: .eye, direction: 30)
      r.check(scene?.settings.camera == quick, "빠른 구도(전신 · 눈높이 · 30°)를 고르면 처음 카메라로 돌아감")
      setSceneMotion(.jumpReady)
      r.check(
        scene?.settings.motion == .jumpReady
          && scene?.settings.camera
            == scene?.settings.quickCamera(
              lens: .standard, proportions: proportions),
        "손대지 않은 빠른 구도에서 모션을 바꾸면 새 자세에 다시 맞춤")
      // 몸 ▾: 등신·체형을 바꾸면 손대지 않은 빠른 구도는 새 몸에 다시 맞추고, 캐릭터 설정화는 그대로다.
      let sheetBefore = await store.load(id)?.0.proportions
      setSceneHeads(4)
      setSceneBuild(.deformed)
      if let body = scene?.proportions {
        r.check(
          body.heads == 4 && body.build == .deformed
            && scene?.settings.camera
              == scene?.settings.quickCamera(lens: .standard, proportions: body),
          "몸 ▾: 4등신 · 데포르메로 바꾸면 마네킹이 바뀌고 빠른 구도가 새 몸에 맞춰짐")
      }
      r.check(await store.load(id)?.0.proportions == sheetBefore, "장면의 몸을 바꿔도 캐릭터 비율은 그대로")
      setSceneHeads(proportions.heads)
      setSceneBuild(proportions.build)
      if pose {
        applyQuickFraming(shot: .full, angle: .low, direction: 30)
        setSceneLens(.wide)
        r.check(
          scene?.settings.camera?.lens == .wide && scene?.settings.camera?.pitch == 20,
          "점프 준비 + 로우 앵글 + 광각")
        // 옆으로 조금 돌아 웅크린 자세와 뒤로 젖힌 팔이 보이게 하고, 조금 더 올려다보며 가까이 간다.
        beginCameraGesture()
        for _ in 0..<20 {
          moveCamera(orbit: CGVector(dx: -0.2 / 20, dy: -0.04 / 20), scale: pow(1.1, 1.0 / 20))
          try? await Task.sleep(for: .milliseconds(16))
        }
        endCameraGesture()
      } else {
        setSceneMotion(.walk)
        beginCameraGesture()
        moveCamera(orbit: CGVector(dx: -0.12, dy: 0.06))
        endCameraGesture()
      }

      // 6. 저장했다 다시 열면 카메라 값과 상태가 그대로다.
      let kept = scene?.settings
      let keptBody = scene?.proportions
      await open(.character(id))
      await open(.scene(sceneID))
      r.check(
        scene?.settings == kept && scene?.proportions == keptBody && isFramingScene,
        "다시 열어도 카메라 값 · 몸 · 구도 잡기 상태가 그대로")

      // 7. 카메라 값이 들어오기 전 장면: 저장된 샷·앵글·방향·기울기의 빠른 구도로, 그리기 상태로 열린다.
      await checkLegacyScene(&r)
      await open(.scene(sceneID))

      if draw {
        startDrawingScene()
        r.check(!isFramingScene && scene?.mode == .drawing, "「이 구도로 그리기」 → 그리기 상태")
        r.check(!sceneHasDrawing(), "아직 그린 것이 없으면 다시 잡을 때 묻지 않음")
        drawOverMannequin()
        r.check(sceneHasDrawing(), "그린 뒤에는 「구도 다시 잡기」가 확인을 먼저 받음")
        let camera = scene?.settings.camera
        reframeScene()
        r.check(isFramingScene && scene?.settings.camera == camera, "「구도 다시 잡기」 → 구도 잡기, 카메라는 그대로")
        startDrawingScene()
      }
      await saveNow()
      await waitForGuide()
      finishDemo(r, file: "scene-framing-report.txt", folder: folder)
    }

    /// 옮겨 온 옛 장면처럼 카메라 값이 없는 문서를 `Stories/`에 써서 연다(옮기기 자체는 FolioCore 시험이 본다).
    private func checkLegacyScene(_ r: inout DemoReport) async {
      let legacyID = "demo-legacy-scene"
      guard let base = store.folder.storyDir(legacyID) else { return }
      try? FileManager.default.removeItem(at: base)
      let layerID = UUID()
      let json = """
        {"id":"\(legacyID)","name":"옛 장면","characterID":"시연-구도",
         "settings":{"aspect":"wide","motion":"walk","shot":"knee","angle":"low","dutch":-12,
                     "yaw":135,"composition":"thirds","showsFloor":true},
         "layers":[{"id":"\(layerID.uuidString)","name":"레이어 1","isVisible":true,"opacity":1}],
         "activeLayerID":"\(layerID.uuidString)","guideVisible":true,"guideOpacity":1}
        """
      do {
        try FileManager.default.createDirectory(
          at: base.appending(path: "layers"), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: base.appending(path: "document.json"))
      } catch {
        r.check(false, "옛 장면을 쓰지 못함: \(error)")
        return
      }
      await open(.scene(legacyID))
      let expected = SceneCameraState.quick(
        shot: .knee, angle: .low, direction: 135, lens: .standard, roll: -12, motion: .walk,
        aspect: .wide, proportions: .defaults(heads: Format.headsDefault))
      r.check(
        scene?.id == legacyID && scene?.mode == .drawing && scene?.settings.camera == expected,
        "옛 장면(카메라 값 없음)은 저장된 무릎 위 · 로우 · 135° · 기울기 −12°의 빠른 구도로, 그리기 상태로 열림")
      await saveNow()
      let saved = try? Data(contentsOf: base.appending(path: "document.json"))
      let reread = saved.flatMap { try? JSONDecoder().decode(SceneDocument.self, from: $0) }
      r.check(
        reread?.settings.camera == expected && reread?.mode == .drawing, "다시 저장하면 카메라 값과 상태가 들어감")
      try? await store.deleteScene(legacyID)
    }

    /// 그리기 상태 스크린샷용: 마네킹 위에 몸 겉선을 몇 획 긋는다.
    private func drawOverMannequin() {
      useDemoBrush(1, color: .black)
      let center = CGPoint(x: 1920, y: 1080)
      let outline = (0...160).map { i -> StrokeInput in
        let t = Double(i) / 160
        return StrokeInput(
          location: CGPoint(
            x: center.x - 260 + sin(t * .pi * 1.2) * 180, y: 300 + t * 1500),
          pressure: 0.25 + 0.75 * sin(t * .pi))
      }
      drawDemoStroke(outline)
      let other = (0...160).map { i -> StrokeInput in
        let t = Double(i) / 160
        return StrokeInput(
          location: CGPoint(
            x: center.x + 220 - sin(t * .pi * 1.1) * 140, y: 320 + t * 1460),
          pressure: 0.25 + 0.75 * sin(t * .pi))
      }
      drawDemoStroke(other)
      useDemoBrush(2, color: .red)
      drawDemoStroke(
        demoLine(from: CGPoint(x: 1500, y: 700), to: CGPoint(x: 2400, y: 640), count: 80) { _ in 1 }
      )
    }
  }

  private struct DemoReport {
    let title: String
    var lines: [String] = []
    var failures = 0

    mutating func check(_ ok: Bool, _ what: String) {
      lines.append("\(ok ? "통과" : "실패") — \(what)")
      if !ok { failures += 1 }
    }

    mutating func note(_ text: String) { lines.append("    \(text)") }

    var text: String {
      ([title, ""] + lines + ["", failures == 0 ? "모두 통과" : "실패 \(failures)건"])
        .joined(separator: "\n") + "\n"
    }
  }

  private func sameBytes(_ a: [UInt8]?, _ b: [UInt8]?) -> Bool {
    guard let a, let b, a.count == b.count else { return false }
    return a.withUnsafeBytes { pa in
      b.withUnsafeBytes { memcmp(pa.baseAddress!, $0.baseAddress!, a.count) == 0 }
    }
  }

  /// 다른 픽셀 수. 크기가 다르거나 없으면 -1.
  private func differingPixels(_ a: [UInt8]?, _ b: [UInt8]?) -> Int {
    guard let a, let b, a.count == b.count else { return -1 }
    return a.withUnsafeBytes { pa in
      b.withUnsafeBytes { pb in
        let x = pa.bindMemory(to: UInt32.self)
        let y = pb.bindMemory(to: UInt32.self)
        var n = 0
        for i in 0..<x.count where x[i] != y[i] { n += 1 }
        return n
      }
    }
  }

  private func megabytes(_ bytes: Int) -> String {
    String(format: "%.1f", Double(bytes) / 1_048_576)
  }
  // MARK: 장면 한 장 띄우기 (-demoSceneSetup)

  extension EditorModel {
    /// 스크린샷용: 시연 캐릭터에 새 장면을 만들어 모션·렌즈·빠른 구도를 맞춘다. 실행 인자 다음 값은 쉼표로
    /// 「모션,방향,샷,앵글,렌즈[,cam=방향:높이각:거리:x:y:z][,draw]」. cam을 주면 그 점(마네킹 좌표)을 프레임 가운데에
    /// 두고 바라보는 카메라로 바꾼다 — 빠른 구도는 늘 머리를 담아서 손·발을 크게 볼 수 없기 때문이다. draw면 그리기 상태로 끝낸다.
    func runSceneSetupDemo(_ spec: String) async {
      let parts = spec.split(separator: ",").map(String.init)
      guard parts.count >= 5, let motion = Motion(rawValue: parts[0]),
        let direction = Double(parts[1]), let shot = ShotSize(rawValue: parts[2]),
        let angle = CameraAngle(rawValue: parts[3]), let lens = Lens(rawValue: parts[4])
      else {
        message = "-demoSceneSetup 값을 읽지 못함: \(spec)"
        return
      }
      if let error = await openFreshDemoScene("demo-setup", name: motion.label) {
        message = error
        return
      }
      _ = await waitForCanvas()
      setSceneMotion(motion)
      setSceneLens(lens)
      applyQuickFraming(shot: shot, angle: angle, direction: direction)
      if let cam = parts.first(where: { $0.hasPrefix("cam=") }) {
        let v = cam.dropFirst(4).split(separator: ":").compactMap { Double($0) }
        if v.count == 6 {
          updateSceneSettings {
            $0.camera = SceneCameraState(
              direction: v[0], pitch: v[1], distance: v[2],
              target: ScenePoint(x: v[3], y: v[4], z: v[5]), frame: CGPoint(x: 0.5, y: 0.5),
              lens: lens)
          }
        }
      }
      if parts.contains("draw") { startDrawingScene() }
      await saveNow()
      await waitForGuide()
    }
  }
#endif
