#if DEBUG
  import CoreGraphics
  import FolioCore
  import SwiftUI

  /// 시뮬레이터에는 펜슬이 없어, 그리기 도우미(명세 10단계)를 실행 인자로 손대지 않고 해 보인다(`-demoHelper`, `scripts/sim-shots.sh`).
  extension EditorModel {
    /// `what`: region · region:live · shapes · shapesRaw · mirror · move · moved · duplicate · duplicated.
    /// `check`면 되돌리기 한 번에 맞게 돌아가는지 확인한다. 준비 신호에 적을 줄을 돌려준다.
    func runHelperDemo(_ what: String, check: Bool) async -> [String] {
      let lifting = ["move", "moved", "duplicate", "duplicated"].contains(what)
      // 넣은 그림을 놓지 않았으면 빈 스케치에서 한다(옮기기·복제는 놓은 그림이 있어야 한다).
      if isPlacing, !lifting { cancelPlacing() }
      let area = PicturePlacement.startArea(
        canvas: renderer.canvasSize, panelled: isSheet || isDesign)
      switch what {
      case "region", "region:live":
        return await regionDemo(area, live: what == "region:live", check: check)
      case "shapes", "shapesRaw":
        return shapesDemo(area, snap: what == "shapes", check: check)
      case "mirror":
        return mirrorDemo(area, check: check)
      case "move", "moved", "duplicate", "duplicated":
        return await liftDemo(
          area, duplicate: what.hasPrefix("duplicate"), place: what.hasSuffix("d"), check: check)
      default:
        return ["도우미 시연 「\(what)」을 모름"]
      }
    }

    /// 손으로 그은 것처럼 흔들린 획(정해 둔 값). 필압은 `pressure` 범위에서 가운데가 세다.
    private func wobbly(
      _ path: [CGPoint], wobble: Double, pressure: ClosedRange<Double> = 0.35...1,
      seed: Double = 0
    ) -> [StrokeInput] {
      var out: [StrokeInput] = []
      let total = zip(path, path.dropFirst()).reduce(0.0) {
        $0 + Double(hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y))
      }
      var traveled = 0.0
      for (a, b) in zip(path, path.dropFirst()) {
        let d = Double(hypot(b.x - a.x, b.y - a.y))
        let n = max(Int(d / 4), 1)
        let (nx, ny) = (-Double(b.y - a.y) / max(d, 1e-9), Double(b.x - a.x) / max(d, 1e-9))
        for i in 0..<n {
          let t = Double(i) / Double(n)
          let s = traveled + d * t
          let off = wobble * sin(s / 70 + seed) + wobble * 0.4 * sin(s / 23 + seed * 2)
          let f = s / max(total, 1)
          let p = pressure.lowerBound + (pressure.upperBound - pressure.lowerBound) * sin(f * .pi)
          out.append(
            StrokeInput(
              location: CGPoint(
                x: Double(a.x) + Double(b.x - a.x) * t + nx * off,
                y: Double(a.y) + Double(b.y - a.y) * t + ny * off),
              pressure: p))
        }
        traveled += d
      }
      if let last = path.last {
        out.append(StrokeInput(location: last, pressure: pressure.lowerBound))
      }
      return out
    }

    private func at(_ area: CGRect, _ u: Double, _ v: Double) -> CGPoint {
      CGPoint(
        x: Double(area.minX) + Double(area.width) * u,
        y: Double(area.minY) + Double(area.height) * v)
    }

    // MARK: 영역

    private func regionDemo(_ area: CGRect, live: Bool, check: Bool) async -> [String] {
      var lines: [String] = []
      let pictureLayer = activeLayer.flatMap { $0.name.hasPrefix("그림") ? $0.id : nil }
      showLassoForDemo()
      await paintInsideLasso()
      guard let region = paintRegion,
        let mask = region.regionMask(
          canvasWidth: Int(renderer.canvasSize.width),
          canvasHeight: Int(renderer.canvasSize.height))
      else { return ["영역을 만들지 못함"] }
      lines.append("영역: 만듦 · 도구 \(tool.label) · 올가미 막대 \(lasso == nil ? "닫힘" : "열림")")
      // 놓은 그림 레이어가 있으면 그 위에서 지우개로 영역 가장자리를 가로질러 지운다.
      if let pictureLayer {
        let before = alpha(pictureLayer, mask)
        for k in 0..<2 {
          let y = 0.45 + Double(k) * 0.1
          helperDemoStroke(
            brush: 2, color: .black, erase: true,
            wobbly([at(area, 0.02, y), at(area, 0.98, y + 0.04)], wobble: 8, pressure: 1...1))
        }
        let after = alpha(pictureLayer, mask)
        lines.append(
          "그림 레이어 지우개 2획(알파 합): 영역 안 \(before.inside) → \(after.inside) · 영역 밖 \(before.outside) → \(after.outside)"
        )
      }
      addLayer()
      guard let layer = activeLayer?.id else { return lines + ["레이어를 더하지 못함"] }
      let strokes: [[CGPoint]] = [
        [at(area, 0.02, 0.2), at(area, 0.98, 0.32)],
        [at(area, 0.1, 0.92), at(area, 0.5, 0.06), at(area, 0.9, 0.92)],
        [at(area, 0.98, 0.58), at(area, 0.02, 0.64)],
      ]
      let colors: [Color] = [.red, .blue, .orange]
      for (i, path) in strokes.enumerated() {
        helperDemoStroke(brush: 2, color: colors[i], wobbly(path, wobble: 10, seed: Double(i)))
      }
      let painted = pixels(layer, outsideOf: mask)
      lines.append("새 레이어 붓 3획: 영역 안 \(painted.inside)픽셀 · 영역 밖 \(painted.painted)픽셀")
      if check {
        let before = opaquePixelsForDemo(layer)
        undo()
        let undone = opaquePixelsForDemo(layer)
        redo()
        let redone = opaquePixelsForDemo(layer)
        let ok = undone < before && redone == before && paintRegion != nil
        lines.append(
          "되돌리기 확인 \(ok ? "통과" : "실패"): 마지막 획 되돌림 \(before) → \(undone) · 다시 하기 \(redone) · 영역 그대로 \(paintRegion != nil)"
        )
      }
      if live {
        // 그리는 중(펜을 떼지 않음)에도 잘려 보이는지 찍으려고 마지막 획을 떼지 않는다.
        helperDemoStroke(
          brush: 3, color: .purple,
          wobbly([at(area, 0.0, 0.78), at(area, 1.0, 0.46)], wobble: 14, pressure: 0.9...1),
          finish: false)
        lines.append("그리는 중인 획 하나(펜을 떼지 않음)")
      }
      return lines
    }

    /// 마스크 안(0보다 큼)과 밖의 알파 합 — 부드러운 지우개처럼 덜 지운 것도 센다.
    private func alpha(_ layer: UUID, _ mask: LassoMask) -> (inside: Int, outside: Int) {
      guard let bytes = renderer.layerBytes(layer) else { return (-1, -1) }
      let width = Int(renderer.canvasSize.width)
      var (inside, outside) = (0, 0)
      for i in stride(from: 3, to: bytes.count, by: 4) where bytes[i] != 0 {
        let p = i / 4
        if mask.value(x: p % width, y: p / width) == 0 {
          outside += Int(bytes[i])
        } else {
          inside += Int(bytes[i])
        }
      }
      return (inside, outside)
    }

    /// 레이어 픽셀 가운데 마스크 밖(0)에 칠한 수와 안에 칠한 수.
    private func pixels(_ layer: UUID, outsideOf mask: LassoMask) -> (painted: Int, inside: Int) {
      guard let bytes = renderer.layerBytes(layer) else { return (-1, -1) }
      let width = Int(renderer.canvasSize.width)
      var (outside, inside) = (0, 0)
      bytes.withUnsafeBytes { raw in
        let px = raw.bindMemory(to: UInt32.self)
        for i in 0..<px.count where px[i] >> 24 != 0 {
          if mask.value(x: i % width, y: i / width) == 0 { outside += 1 } else { inside += 1 }
        }
      }
      return (outside, inside)
    }

    // MARK: 모양

    private func shapesDemo(_ area: CGRect, snap: Bool, check: Bool) -> [String] {
      let angle = 0.12
      let c = at(area, 0.72, 0.3)
      let (hw, hh) = (Double(area.width) * 0.2, Double(area.height) * 0.12)
      let tilted = [(-hw, -hh), (hw, -hh), (hw, hh), (-hw, hh), (-hw, -hh * 0.8)].map { u, v in
        CGPoint(
          x: Double(c.x) + u * cos(angle) - v * sin(angle),
          y: Double(c.y) + u * sin(angle) + v * cos(angle))
      }
      let e = at(area, 0.3, 0.6)
      let ellipse = (0...120).map { i -> CGPoint in
        let t = 0.6 + Double(i) / 120 * 2.04 * .pi
        let (u, v) = (Double(area.width) * 0.2 * cos(t), Double(area.height) * 0.13 * sin(t))
        return CGPoint(
          x: Double(e.x) + u * cos(-0.3) - v * sin(-0.3),
          y: Double(e.y) + u * sin(-0.3) + v * cos(-0.3))
      }
      let squiggle = (0...160).map { i -> CGPoint in
        let t = Double(i) / 160
        return at(area, 0.56 + t * 0.38, 0.9 - 0.05 * sin(t * 11) - t * 0.06)
      }
      let zigzag = [
        at(area, 0.56, 0.52), at(area, 0.68, 0.72), at(area, 0.8, 0.54), at(area, 0.93, 0.74),
      ]
      let cases: [(String, [CGPoint], Double)] = [
        ("직선", [at(area, 0.06, 0.08), at(area, 0.44, 0.18)], 7),
        ("사각형", tilted, 6),
        ("타원", ellipse, 6),
        ("꺾은선", zigzag, 5),
        ("맞는 것 없음", squiggle, 2),
      ]
      let colors: [Color] = [.black, .red, .blue, .green, .purple]
      var lines: [String] = []
      for (i, item) in cases.enumerated() {
        let (name, path, wobble) = item
        let layerBefore = activeLayer.map { opaquePixelsForDemo($0.id) } ?? 0
        // 직선은 바뀐 뒤 펜슬을 더 움직여 끝점을 고친다.
        let adjust = name == "직선" && snap ? [at(area, 0.45, 0.22), at(area, 0.46, 0.26)] : []
        let snapped = helperDemoStroke(
          brush: 2, color: colors[i],
          wobbly(path, wobble: wobble, pressure: 0.15...1, seed: Double(i)), snap: snap,
          adjust: adjust)
        lines.append("\(name): \(snap ? (snapped ? "바뀜" : "그대로") : "그은 그대로")")
        if check, snap, let layer = activeLayer?.id {
          let after = opaquePixelsForDemo(layer)
          undo()
          let undone = opaquePixelsForDemo(layer)
          redo()
          let redone = opaquePixelsForDemo(layer)
          let ok = undone == layerBefore && redone == after
          lines.append(
            "  되돌리기 확인 \(ok ? "통과" : "실패"): \(layerBefore) → \(after) · 되돌림 \(undone) · 다시 하기 \(redone)"
          )
        }
      }
      return lines
    }

    // MARK: 대칭

    private func mirrorDemo(_ area: CGRect, check: Bool) -> [String] {
      mirrorEnabled = true
      var lines: [String] = []
      let canvas = CGRect(origin: .zero, size: renderer.canvasSize)
      if mirrorAxisIsMovable {
        dragMirrorAxis(to: Double(canvas.width) * 0.42)
        endMirrorAxisDrag()
        let saved = scene?.mirrorX ?? world?.mirrorX ?? -1
        lines.append("축: x \(Int(freeMirrorX)) (손잡이로 옮겨 문서에 저장 \(Int(saved)))")
        let curve = (0...100).map { i -> CGPoint in
          let t = Double(i) / 100
          return at(canvas, 0.36 - 0.18 * sin(t * .pi), 0.15 + t * 0.7)
        }
        helperDemoStroke(brush: 2, color: .black, wobbly(curve, wobble: 3))
        let box = [
          at(canvas, 0.08, 0.3), at(canvas, 0.24, 0.3), at(canvas, 0.24, 0.5),
          at(canvas, 0.08, 0.5),
          at(canvas, 0.08, 0.31),
        ]
        let snapped = helperDemoStroke(brush: 2, color: .red, wobbly(box, wobble: 4), snap: true)
        lines.append("대칭 + 모양 그리기 사각형: \(snapped ? "바뀜" : "그대로")")
      } else {
        lines.append("축: x \(MirrorAxis.panelAxes.map { Int($0) })")
        let front = Format.panels[0].rect
        let back = Format.panels[2].rect
        let side = Format.panels[1].rect
        let curve = (0...100).map { i -> CGPoint in
          let t = Double(i) / 100
          return at(front, 0.42 - 0.22 * sin(t * .pi), 0.1 + t * 0.8)
        }
        helperDemoStroke(brush: 2, color: .black, wobbly(curve, wobble: 3))
        let box = [
          at(front, 0.18, 0.3), at(front, 0.4, 0.3), at(front, 0.4, 0.45), at(front, 0.18, 0.45),
          at(front, 0.18, 0.31),
        ]
        let snapped = helperDemoStroke(brush: 2, color: .red, wobbly(box, wobble: 4), snap: true)
        lines.append("대칭 + 모양 그리기 사각형: \(snapped ? "바뀜" : "그대로")")
        helperDemoStroke(
          brush: 2, color: .blue, wobbly([at(back, 0.12, 0.6), at(back, 0.42, 0.75)], wobble: 6))
        // 옆 칸에서 시작한 획은 대칭하지 않는다.
        helperDemoStroke(
          brush: 2, color: .green, wobbly([at(side, 0.2, 0.5), at(side, 0.8, 0.6)], wobble: 6))
      }
      if check, let layer = activeLayer?.id {
        // 한 번 더 대칭 획을 긋고, 되돌리기 한 번에 두 쪽이 다 돌아가는지 본다.
        let before = renderer.layerBytes(layer)
        let start =
          mirrorAxisIsMovable ? at(canvas, 0.2, 0.8) : at(Format.panels[0].rect, 0.15, 0.85)
        helperDemoStroke(
          brush: 2, color: .orange,
          wobbly([start, CGPoint(x: start.x + 200, y: start.y + 60)], wobble: 5))
        let after = renderer.layerBytes(layer)
        let sides = changedSides(before, after, axis: mirrorAxis(forStrokeAt: start) ?? 0)
        undo()
        let undone = renderer.layerBytes(layer)
        redo()
        let redone = renderer.layerBytes(layer)
        let ok = sides.left > 0 && sides.right > 0 && undone == before && redone == after
        lines.append(
          "되돌리기 확인 \(ok ? "통과" : "실패"): 대칭 획이 바꾼 픽셀 축 왼쪽 \(sides.left) · 오른쪽 \(sides.right) · 한 번에 둘 다 돌아감 \(undone == before) · 다시 하기 \(redone == after)"
        )
      }
      return lines
    }

    private func changedSides(_ a: [UInt8]?, _ b: [UInt8]?, axis: Double) -> (left: Int, right: Int)
    {
      guard let a, let b, a.count == b.count else { return (-1, -1) }
      let width = Int(renderer.canvasSize.width)
      var (left, right) = (0, 0)
      for i in stride(from: 0, to: a.count, by: 4) where a[i + 3] != b[i + 3] {
        if Double((i / 4) % width) < axis { left += 1 } else { right += 1 }
      }
      return (left, right)
    }

    // MARK: 옮기기 · 복제

    private func liftDemo(_ area: CGRect, duplicate: Bool, place: Bool, check: Bool) async
      -> [String]
    {
      if isPlacing { await commitPlacing() }
      guard let layer = activeLayer?.id else { return ["레이어 없음"] }
      // 그림 가운데쯤을 둥글게 두른다.
      let points = (0..<200).map { i -> CGPoint in
        let t = Double(i) / 200 * 2 * .pi
        return at(area, 0.5 + 0.22 * cos(t) * (1 + 0.05 * sin(5 * t)), 0.42 + 0.16 * sin(t))
      }
      tool = .lasso
      let before = renderer.layerBytes(layer)
      var lines: [String] = []
      if check {
        // 「취소」하면 떼기 전 그대로인지(옮기는 동안 레이어를 고치지 않는다).
        closeLasso(Lasso(points: points))
        await liftLasso(duplicate: duplicate)
        let lifted = isPlacing
        cancelPlacing()
        let same = renderer.layerBytes(layer) == before
        lines.append(
          "취소 확인 \(lifted && !isPlacing && same ? "통과" : "실패"): 띄움 \(lifted) · 레이어 그대로 \(same)")
      }
      closeLasso(Lasso(points: points))
      let layerCount = page.layers.count
      await liftLasso(duplicate: duplicate)
      guard let picture = placing else { return lines + ["떼지 못함: \(message ?? "")"] }
      lines.append(
        "\(duplicate ? "복제" : "옮기기"): 띄움 \(picture.image.width)×\(picture.image.height) px")
      // 오른쪽 아래로 옮긴다(설정화·메카·소품은 옆 칸으로 넘어가고, 미술·장면은 캔버스 안에 남는다).
      let reach = isSheet || isDesign ? 0.62 : 0.26
      movePlacement(
        by: CGVector(dx: Double(area.width) * reach, dy: Double(area.height) * 0.22))
      canvasView?.updatePlacement()
      guard place else { return lines + ["놓기 상태: \(mode)"] }
      await commitPlacing()
      let after = renderer.layerBytes(layer)
      lines.append(
        "놓음: 레이어 수 \(layerCount) → \(page.layers.count) · 같은 레이어 \(activeLayer?.id == layer) · 바뀜 \(after != before)"
      )
      if check {
        undo()
        let undone = renderer.layerBytes(layer)
        redo()
        let redone = renderer.layerBytes(layer)
        let ok = undone == before && redone == after && page.layers.count == layerCount
        lines.append(
          "되돌리기 확인 \(ok ? "통과" : "실패"): 한 번에 떼기 전으로 \(undone == before) · 다시 하기 \(redone == after)")
      }
      return lines
    }
  }
#endif
