#if DEBUG
  import CoreGraphics
  import FolioCore
  import Foundation
  import SwiftUI

  /// 시뮬레이터에는 펜슬이 없어, 그림 레이어와 세 가지 보기(명세 9단계)를 실행 인자로 손대지 않고 해 보인다
  /// (`-demoPictureMarks` · `-demoPictureView` · `-demoPictureCheck`, `scripts/sim-shots.sh`).
  extension EditorModel {
    /// `marks`: 골라진 그림 레이어를 붓·지우개·대칭 획으로 고치고, 새 레이어에도 긋는다. `view`: 보기를 바꾼다.
    /// `check`: 되돌리기·다시 하기에 펜슬 자리가 같이 도는지, ② 내보내기이 셰이더 식대로인지, 저장하고 다시 열어도 같은지 본다.
    /// 준비 신호에 적을 줄을 돌려준다.
    func runPictureDemo(marks: Bool, view: PictureView?, check: Bool) async -> [String] {
      var lines: [String] = []
      if marks { lines += pictureMarksDemo() }
      if let view { setPictureView(view) }
      if check { lines += await pictureCheckDemo() }
      for layer in page.layers where layer.isPicture {
        guard let r = layer.original else { continue }
        let marked = renderer.pencilBytes(layer.id).map(Self.nonzero) ?? -1
        lines.append(
          "그림 레이어 「\(layer.name)」: 원본 \(r.width)×\(r.height) @(\(r.x), \(r.y)) · 펜슬 자리 \(marked)픽셀")
      }
      let place = showsPictureViews ? "위쪽 가운데" : "없음"
      let outside =
        study?.hasOriginal == true
        ? " · 레이어 밖 원본 \(renderer.hasUnderlay ? "있음" : "못 읽음")" : ""
      lines.append(
        "세 가지 보기: \(place) · 지금 「\(pictureView.label)」\(outside) · 레이어(위부터): \(layersForDemo)")
      return lines
    }

    /// 시뮬레이터에는 펜슬이 없어, 같은 엔진 경로로 캔버스 크기에 맞춘 획 몇 개(머리 둘레·몸통·팔)를 긋는다.
    func drawStrokesForDemo() {
      let size = renderer.canvasSize
      func point(_ x: Double, _ y: Double, _ pressure: Double = 0.8) -> StrokeInput {
        StrokeInput(location: CGPoint(x: x * size.width, y: y * size.height), pressure: pressure)
      }
      let head = (0...90).map { i -> StrokeInput in
        let t = Double(i) / 90 * 2 * .pi
        return point(0.5 + cos(t) * 0.09, 0.2 + sin(t) * 0.11, 0.5 + 0.4 * sin(t / 2))
      }
      helperDemoStroke(brush: 1, color: .black, head)
      let body = (0...80).map { i -> StrokeInput in
        let t = Double(i) / 80
        return point(0.5 + sin(t * .pi) * 0.03, 0.32 + t * 0.4, 0.3 + 0.6 * sin(t * .pi))
      }
      helperDemoStroke(brush: 1, color: .black, body)
      for side in [-1.0, 1.0] {
        let arm = (0...60).map { i -> StrokeInput in
          let t = Double(i) / 60
          return point(0.5 + side * t * 0.22, 0.38 + t * t * 0.18, 0.9 - 0.5 * t)
        }
        helperDemoStroke(brush: 1, color: .blue, arm)
      }
      tool = .brush
    }

    private static func nonzero(_ bytes: [UInt8]) -> Int {
      bytes.reduce(0) { $0 + ($1 != 0 ? 1 : 0) }
    }

    /// `r` 안의 몫(0~1) 점들을 잇는 획. `wave`는 r 높이에 대한 흔들림.
    private func demoPath(_ r: CGRect, _ points: [(Double, Double)], wave: Double) -> [StrokeInput]
    {
      var out: [StrokeInput] = []
      for (a, b) in zip(points, points.dropFirst()) {
        for i in 0..<120 {
          let t = Double(i) / 120
          let (u, v) = (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t)
          out.append(
            StrokeInput(
              location: CGPoint(
                x: Double(r.minX) + Double(r.width) * u,
                y: Double(r.minY) + Double(r.height) * (v + wave * sin(t * .pi * 3))),
              pressure: 1))
        }
      }
      if let last = points.last {
        out.append(
          StrokeInput(
            location: CGPoint(
              x: Double(r.minX) + Double(r.width) * last.0,
              y: Double(r.minY) + Double(r.height) * last.1), pressure: 1))
      }
      return out
    }

    private func pictureMarksDemo() -> [String] {
      guard let picture = activeLayer, let r = picture.original?.rect else {
        return ["그림 레이어가 골라져 있지 않음"]
      }
      // 원본 위에 검은 마커 두 줄 — 펜슬 자리.
      helperDemoStroke(
        brush: 2, color: .black, demoPath(r, [(0.08, 0.3), (0.92, 0.36)], wave: 0.03))
      helperDemoStroke(
        brush: 2, color: .black, demoPath(r, [(0.5, 0.06), (0.46, 0.94)], wave: 0.01))
      // 지우개로 아래쪽 띠를 지운다 — 원본이 빈다.
      for k in 0..<7 {
        let y = 0.68 + Double(k) * 0.011
        helperDemoStroke(
          brush: 2, color: .black, erase: true, demoPath(r, [(0.04, y), (0.96, y)], wave: 0))
      }
      // 지운 띠 위의 반투명 파란 마커 — 원본이 없는 자리라 ②에서도 ①과 같게 보여야 한다.
      helperDemoStroke(
        brush: 2, color: .blue, demoPath(r, [(0.1, 0.71), (0.9, 0.73)], wave: 0.004))
      // 좌우 대칭 획 — 반대쪽도 펜슬 자리다.
      mirrorEnabled = true
      helperDemoStroke(
        brush: 2, color: .green, demoPath(r, [(0.12, 0.52), (0.3, 0.6)], wave: 0.01))
      mirrorEnabled = false
      // 새 레이어는 모두 내 펜슬이다.
      addLayer()
      helperDemoStroke(
        brush: 2, color: .red, demoPath(r, [(0.18, 0.14), (0.84, 0.56)], wave: 0.02))
      tool = .brush
      return ["그림 레이어에 붓 2 · 지우개 7 · 지운 자리 붓 1 · 대칭 1획, 새 레이어에 붓 1획"]
    }

    private func pictureCheckDemo() async -> [String] {
      guard let picture = page.layers.first(where: \.isPicture), let rect = picture.original,
        let marksBefore = renderer.pencilBytes(picture.id),
        let originalBefore = renderer.originalBytes(picture.id)
      else { return ["확인: 그림 레이어 없음"] }
      var lines: [String] = []
      // 되돌리기 · 다시 하기: 그림 레이어 획 하나가 펜슬 자리까지 한 칸으로 돈다.
      let active = page.activeLayerID
      selectLayer(picture.id)
      helperDemoStroke(
        brush: 2, color: .orange, demoPath(rect.rect, [(0.2, 0.45), (0.8, 0.5)], wave: 0.02))
      let drawn = renderer.pencilBytes(picture.id) ?? []
      undo()
      let undone = renderer.pencilBytes(picture.id) ?? []
      redo()
      let redone = renderer.pencilBytes(picture.id) ?? []
      undo()
      selectLayer(active)
      let undoOK = drawn != marksBefore && undone == marksBefore && redone == drawn
      lines.append(
        "되돌리기 확인 \(undoOK ? "통과" : "실패"): 펜슬 자리 \(Self.nonzero(marksBefore)) → 그음 \(Self.nonzero(drawn)) → 되돌림 \(Self.nonzero(undone)) → 다시 하기 \(Self.nonzero(redone)) (시연 획은 되돌려 둠)"
      )
      lines += exportCheck(picture: picture)
      lines += await writeExportsForDemo()
      // 저장하고 다시 열어도 보기 · 원본 · 펜슬 자리가 같은지.
      let view = pictureView
      let marks = renderer.pencilBytes(picture.id)
      let layer = renderer.layerBytes(picture.id)
      await saveNow()
      let sizes = await store.pictureFileSizesForDemo(pageRef, layerID: picture.id)
      _ = await open(pageRef)
      let reopened = page.layers.first { $0.id == picture.id }
      let reopenOK =
        pictureView == view && reopened?.original == rect && renderer.isPicture(picture.id)
        && renderer.pencilBytes(picture.id) == marks
        && renderer.originalBytes(picture.id) == originalBefore
        && renderer.layerBytes(picture.id) == layer
      lines.append(
        "다시 열기 확인 \(reopenOK ? "통과" : "실패"): 보기 「\(pictureView.label)」 · 원본 \(reopened?.original == rect) · 펜슬 자리 같음 \(renderer.pencilBytes(picture.id) == marks)"
      )
      let gpu =
        Double(rect.pixelCount) * (4 + 1) * 4 / 3 / 1_048_576
      let layerGPU =
        Double(Int(renderer.canvasSize.width) * Int(renderer.canvasSize.height)) * 4 * 4
        / 3 / 1_048_576
      lines.append(
        String(
          format:
            "메모리: 원본+펜슬 자리 GPU %.1f MB(밉맵 포함, 레이어 한 장 %.1f MB) · 디스크 레이어 %.1f MB · 원본 %.1f MB · 펜슬 자리 %.2f MB",
          gpu, layerGPU, Double(sizes.layer) / 1_048_576, Double(sizes.original) / 1_048_576,
          Double(sizes.pencil) / 1_048_576))
      return lines
    }

    /// ②(내 펜슬만) 내보내기을 레이어 · 펜슬 자리 픽셀로 CPU에서 다시 합쳐 견준다(띄엄띄엄 고른 픽셀).
    /// ③ 내보내기은 ②와 같아야 하고(옅은 원본은 넣지 않는다), ①은 원본이 든 그대로다.
    private func exportCheck(picture: LayerInfo) -> [String] {
      guard let rect = picture.original,
        let pencilOut = renderer.flattenedBytes(layers: page.layers, view: .pencil),
        let originalOut = renderer.flattenedBytes(layers: page.layers, view: .originalAndPencil),
        let editedOut = renderer.flattenedBytes(layers: page.layers, view: .edited)
      else { return ["내보내기 확인: 합치지 못함"] }
      let width = Int(renderer.canvasSize.width)
      let height = Int(renderer.canvasSize.height)
      let visible = page.layers.filter(\.isVisible)
      var bytes: [UUID: [UInt8]] = [:]
      var marks: [UUID: (PictureOriginal, [UInt8], [UInt8])] = [:]
      for layer in visible {
        bytes[layer.id] = renderer.layerBytes(layer.id)
        if let r = layer.original, let m = renderer.pencilBytes(layer.id),
          let o = renderer.originalBytes(layer.id)
        {
          marks[layer.id] = (r, m, o)
        }
      }
      var worst = 0
      var samples = 0
      for y in stride(from: 1, to: height, by: 23) {
        for x in stride(from: 3, to: width, by: 29) {
          var c = SIMD4<Double>(repeating: 0)
          for layer in visible {
            guard let b = bytes[layer.id] else { continue }
            let i = (y * width + x) * 4
            var p =
              SIMD4<Double>(Double(b[i]), Double(b[i + 1]), Double(b[i + 2]), Double(b[i + 3]))
              / 255
            if let (r, m, o) = marks[layer.id], x >= r.x, y >= r.y, x < r.x + r.width,
              y < r.y + r.height
            {
              let k = (y - r.y) * r.width + (x - r.x)
              let original =
                SIMD4<Double>(
                  Double(o[k * 4]), Double(o[k * 4 + 1]), Double(o[k * 4 + 2]), Double(o[k * 4 + 3])
                )
                / 255
              p = PencilMarks.pencilOnly(layer: p, original: original, pencil: Double(m[k]) / 255)
            }
            p *= layer.opacity
            c = p + c * (1 - p.w)
          }
          let i = (y * width + x) * 4
          for k in 0..<4 {
            worst = max(worst, abs(Int((c[k] * 255).rounded()) - Int(pencilOut[i + k])))
          }
          samples += 1
        }
      }
      let differs = zip(pencilOut, editedOut).contains { $0 != $1 }
      let sameAsThird = pencilOut == originalOut
      let ok = worst <= 3 && sameAsThird && differs
      _ = rect
      return [
        "내보내기 확인 \(ok ? "통과" : "실패"): ② 내보내기과 CPU 합성 \(samples)픽셀 최대 차 \(worst)/255 · ③ 내보내기 = ② \(sameAsThird) · ①과 다름 \(differs)"
      ]
    }

    /// 지금 보기의 내보내기 PNG를 `Documents/DemoExport/PictureExport/`에 쓴다.
    private func writeExportsForDemo() async -> [String] {
      let folder = URL.documentsDirectory.appending(path: "DemoExport/PictureExport")
      try? FileManager.default.removeItem(at: folder)
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      var written: [String] = []
      for view in [PictureView.edited, pictureView.export] {
        guard
          let flat = renderer.flattenedBytes(layers: page.layers, view: view),
          let png = PNG.encode(
            rgba: flat, width: Int(renderer.canvasSize.width),
            height: Int(renderer.canvasSize.height))
        else { continue }
        let name = view == .edited ? "edited.png" : "pencil.png"
        try? png.write(to: folder.appending(path: name))
        written.append(name)
      }
      return [
        "내보내기(\(pictureView.label) → \(pictureView.export.label)): \(written.joined(separator: " · "))"
      ]
    }
  }

  extension DocumentStore {
    /// 저장된 레이어 그림 · 원본 · 펜슬 자리 파일 크기(바이트). 없으면 0.
    func pictureFileSizesForDemo(_ ref: SketchRef, layerID: UUID) -> (
      layer: Int, original: Int, pencil: Int
    ) {
      let base: URL? =
        switch ref {
        case .character(let id): folder.characterDir(id)
        case .scene(let id): folder.storyDir(id)
        case .world(let id): folder.worldDir(id)
        case .design(let id): folder.designDir(id)
        case .study(let id): folder.studyDir(id)
        }
      guard let dir = base?.appending(path: "layers") else { return (0, 0, 0) }
      func size(_ name: String) -> Int {
        let attributes = try? FileManager.default.attributesOfItem(
          atPath: LibraryFolder.fsPath(dir.appending(path: name)))
        return (attributes?[.size] as? Int) ?? 0
      }
      return (
        size("\(layerID.uuidString).png"), size(PictureFiles.originalName(layerID)),
        size(PictureFiles.pencilName(layerID))
      )
    }
  }
#endif
