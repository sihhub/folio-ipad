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
#endif
