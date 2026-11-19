import FolioCore
import SwiftUI

// 세계관 스케치의 원근 격자 고치기 화면(명세 5단계 「원근 격자」): 손잡이 겹침 · 아래 막대 · 들어가는 단추.

/// 캔버스 px ↔ 화면 pt. 고치는 동안 캔버스는 화면에 맞춘 채 움직이지 않으므로 그 변환을 그대로 쓴다.
private struct CanvasMapping {
  let zoom: CGFloat
  let offset: CGPoint

  init?(_ canvas: CanvasMTKView?) {
    guard let canvas else { return nil }
    let origin = canvas.viewPoint(fromCanvas: .zero)
    let unit = canvas.viewPoint(fromCanvas: CGPoint(x: 1, y: 0))
    zoom = unit.x - origin.x
    offset = origin
    guard zoom > 0 else { return nil }
  }

  func view(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * zoom + offset.x, y: p.y * zoom + offset.y) }
  func canvas(_ p: CGPoint) -> CGPoint {
    CGPoint(x: (p.x - offset.x) / zoom, y: (p.y - offset.y) / zoom)
  }
}

/// 격자를 따라 그리는 겹침과 지평선·소실점 손잡이. 손가락·펜슬 모두 끈다. 화면 밖의 소실점은 가장자리 손잡이로 보이고,
/// 끌면 손가락이 움직인 만큼의 네 배로 밀려 나간다 — 손가락은 화면 밖으로 나갈 수 없어서.
struct PerspectiveHandles: View {
  @Bindable var model: EditorModel
  @State private var drag: Drag?

  enum Handle: Hashable {
    case horizon, tilt, left, right, vertical
  }

  struct Drag {
    let handle: Handle
    let start: PerspectiveGrid
    let startLocation: CGPoint
    let offset: CGSize
    let atEdge: Bool
  }

  struct Spot {
    let handle: Handle
    let point: CGPoint
    let atEdge: Bool
    var direction = 0.0
  }

  /// 화면 밖 소실점을 밀어낼 때 손가락 움직임에 곱하는 수.
  static let edgeGain = 4.0
  static let grabRadius: CGFloat = 34

  private var canvasSize: CGSize { model.renderer.canvasSize }

  var body: some View {
    GeometryReader { geo in
      let bounds = CGRect(origin: .zero, size: geo.size)
      if let grid = model.perspectiveGrid, let map = CanvasMapping(model.canvasView) {
        let spots = spots(grid, map: map, reach: bounds.insetBy(dx: 26, dy: 26))
        ZStack {
          gridLines(grid, map: map)
          Color.clear
            .contentShape(Rectangle())
            .gesture(dragGesture(spots: spots, map: map))
          ForEach(spots, id: \.handle) { spot in
            handleView(spot)
              .position(spot.point)
              .allowsHitTesting(false)
          }
        }
      }
    }
  }

  // MARK: 그리기

  private static let blue = Color(
    red: GuideInk.pencilBlue.0, green: GuideInk.pencilBlue.1, blue: GuideInk.pencilBlue.2)

  private func gridLines(_ grid: PerspectiveGrid, map: CanvasMapping) -> some View {
    Canvas { ctx, _ in
      for stroke in grid.strokes(canvasSize: canvasSize) where stroke.points.count >= 2 {
        var path = Path()
        path.addLines(stroke.points.map(map.view))
        switch stroke.kind {
        case .ray:
          ctx.stroke(path, with: .color(Self.blue.opacity(0.4)), lineWidth: 1)
        case .band:
          ctx.stroke(
            path, with: .color(Self.blue.opacity(0.7)),
            style: SwiftUI.StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
        case .horizon:
          ctx.stroke(path, with: .color(Self.blue), lineWidth: 2.5)
        case .marker:
          ctx.stroke(path, with: .color(Self.blue), lineWidth: 2)
        }
      }
      for label in grid.depthBandLabels(canvasSize: canvasSize) {
        ctx.draw(
          Text(label.label).font(.caption.weight(.semibold)).foregroundStyle(Self.blue),
          at: map.view(label.point), anchor: .leading)
      }
    }
    .allowsHitTesting(false)
  }

  @ViewBuilder private func handleView(_ spot: Spot) -> some View {
    let active = drag?.handle == spot.handle
    switch spot.handle {
    case .horizon:
      Capsule()
        .fill(Self.blue)
        .overlay(Capsule().strokeBorder(Color.white, lineWidth: 2))
        .frame(width: active ? 52 : 46, height: 18)
        .overlay {
          if spot.atEdge {
            Image(systemName: spot.direction < 0 ? "chevron.up" : "chevron.down")
              .font(.system(size: 10, weight: .bold)).foregroundStyle(Color.white)
          }
        }
        .shadow(color: .black.opacity(0.35), radius: 3)
        .accessibilityLabel("지평선 높이")
    case .tilt:
      Image(systemName: "arrow.triangle.2.circlepath")
        .font(.system(size: 11, weight: .bold))
        .foregroundStyle(Self.blue)
        .frame(width: 26, height: 26)
        .background(Circle().fill(Color.white))
        .overlay(Circle().strokeBorder(Self.blue, lineWidth: 1.5))
        .shadow(color: .black.opacity(0.35), radius: 3)
        .accessibilityLabel("지평선 기울기")
    case .left, .right, .vertical:
      ZStack {
        Circle().fill(Self.blue)
        if spot.atEdge {
          Image(systemName: "arrow.right")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(Color.white)
            .rotationEffect(.radians(spot.direction))
        } else {
          Circle().fill(Color.white).frame(width: 7, height: 7)
        }
      }
      .frame(width: active ? 30 : 26, height: active ? 30 : 26)
      .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
      .shadow(color: .black.opacity(0.35), radius: 3)
      .accessibilityLabel(spot.handle == .vertical ? "세로 소실점" : "소실점")
    }
  }

  // MARK: 손잡이 자리

  private func spots(_ grid: PerspectiveGrid, map: CanvasMapping, reach: CGRect) -> [Spot] {
    let (w, h) = (canvasSize.width, canvasSize.height)
    let aspect = w / h
    var result: [Spot] = []
    let center = map.view(CGPoint(x: 0.5 * w, y: grid.horizon.height * h))
    if reach.contains(center) {
      result.append(Spot(handle: .horizon, point: center, atEdge: false))
      let r = grid.horizon.tilt * .pi / 180
      let arm = min(reach.width * 0.3, 260)
      result.append(
        Spot(
          handle: .tilt, point: CGPoint(x: center.x + cos(r) * arm, y: center.y + sin(r) * arm),
          atEdge: false))
    } else {
      result.append(
        Spot(
          handle: .horizon,
          point: CGPoint(
            x: min(max(center.x, reach.minX), reach.maxX),
            y: min(max(center.y, reach.minY), reach.maxY)),
          atEdge: true, direction: center.y < reach.minY ? -1 : 1))
    }
    var points: [(Handle, CGPoint)] = [
      (.left, CGPoint(x: grid.left, y: grid.horizon.height(at: grid.left, aspect: aspect)))
    ]
    if grid.kind != .one {
      points.append(
        (.right, CGPoint(x: grid.right, y: grid.horizon.height(at: grid.right, aspect: aspect))))
    }
    if grid.kind == .three { points.append((.vertical, grid.vertical)) }
    for (handle, p) in points {
      let v = map.view(CGPoint(x: p.x * w, y: p.y * h))
      if reach.contains(v) {
        result.append(Spot(handle: handle, point: v, atEdge: false))
      } else {
        let (edge, angle) = clamp(v, to: reach)
        result.append(Spot(handle: handle, point: edge, atEdge: true, direction: angle))
      }
    }
    return result
  }

  /// 화면 가운데에서 `p` 쪽으로 가다 손잡이 자리 테두리에 닿는 점.
  private func clamp(_ p: CGPoint, to reach: CGRect) -> (CGPoint, Double) {
    let c = CGPoint(x: reach.midX, y: reach.midY)
    let (dx, dy) = (p.x - c.x, p.y - c.y)
    let sx = dx == 0 ? Double.infinity : (reach.width / 2) / abs(dx)
    let sy = dy == 0 ? Double.infinity : (reach.height / 2) / abs(dy)
    let s = min(sx, sy, 1)
    return (CGPoint(x: c.x + dx * s, y: c.y + dy * s), atan2(dy, dx))
  }

  // MARK: 끌기

  private func dragGesture(spots: [Spot], map: CanvasMapping) -> some Gesture {
    DragGesture(minimumDistance: 0, coordinateSpace: .local)
      .onChanged { value in
        if drag == nil {
          let start = value.startLocation
          guard let grid = model.perspectiveGrid,
            let spot = spots.min(by: {
              hypot($0.point.x - start.x, $0.point.y - start.y)
                < hypot($1.point.x - start.x, $1.point.y - start.y)
            }), hypot(spot.point.x - start.x, spot.point.y - start.y) <= Self.grabRadius
          else { return }
          drag = Drag(
            handle: spot.handle, start: grid, startLocation: start,
            offset: CGSize(width: spot.point.x - start.x, height: spot.point.y - start.y),
            atEdge: spot.atEdge)
        }
        guard let drag else { return }
        model.dragPerspective(moved(drag, to: value.location, map: map))
      }
      .onEnded { _ in
        guard drag != nil else { return }
        drag = nil
        model.commitPerspective()
      }
  }

  private func moved(_ drag: Drag, to location: CGPoint, map: CanvasMapping) -> PerspectiveGrid {
    let (w, h) = (canvasSize.width, canvasSize.height)
    let aspect = w / h
    var grid = drag.start
    let finger = CGPoint(x: location.x + drag.offset.width, y: location.y + drag.offset.height)
    let p = map.canvas(finger)
    // 가장자리 손잡이: 손가락이 움직인 만큼(캔버스 px)의 네 배로 민다.
    let push = CGPoint(
      x: (location.x - drag.startLocation.x) / map.zoom * Self.edgeGain / w,
      y: (location.y - drag.startLocation.y) / map.zoom * Self.edgeGain / h)
    switch drag.handle {
    case .horizon:
      let tilt = grid.horizon.tilt
      let q = drag.atEdge ? CGPoint(x: 0.5 * w, y: drag.start.horizon.height * h + push.y * h) : p
      // 기울기는 그대로, 그 선이 손가락 자리를 지나게 가운데 높이를 정한다.
      grid.horizon.height = q.y / h - (q.x / w - 0.5) * aspect * tan(tilt * .pi / 180)
    case .tilt:
      let center = map.view(CGPoint(x: 0.5 * w, y: grid.horizon.height * h))
      var degrees = atan2(finger.y - center.y, finger.x - center.x) * 180 / .pi
      if degrees > 90 { degrees -= 180 }
      if degrees < -90 { degrees += 180 }
      degrees = min(max(degrees, -45), 45)
      // 손으로 정확히 수평에 맞추기 어려워 0 가까이에서는 0에 붙인다.
      grid.horizon.tilt = abs(degrees) < 1 ? 0 : degrees
    case .left:
      grid.left = drag.atEdge ? drag.start.left + push.x : p.x / w
    case .right:
      grid.right = drag.atEdge ? drag.start.right + push.x : p.x / w
    case .vertical:
      grid.vertical =
        drag.atEdge
        ? CGPoint(x: drag.start.vertical.x + push.x, y: drag.start.vertical.y + push.y)
        : CGPoint(x: p.x / w, y: p.y / h)
    }
    return grid
  }
}

/// 원근 격자를 고치는 동안 아래에 떠 있는 막대: 1·2·3점 · 밀도 · 근경·중경·원경 · 「다 됐다」.
struct PerspectiveBar: View {
  @Bindable var model: EditorModel

  var body: some View {
    if let grid = model.perspectiveGrid {
      ViewThatFits(in: .horizontal) {
        bar(grid, compact: false)
        bar(grid, compact: true)
      }
      .padding(.horizontal, EditorLayout.edge)
    }
  }

  private func bar(_ grid: PerspectiveGrid, compact: Bool) -> some View {
    HStack(spacing: compact ? 6 : 8) {
      HStack(spacing: 2) {
        ForEach(PerspectiveGrid.Kind.allCases, id: \.self) { kind in
          let selected = grid.kind == kind
          Button {
            model.changePerspective { $0.setKind(kind) }
          } label: {
            Text("\(kind.label) 투시")
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(selected ? Color.black : Theme.secondaryText)
              .padding(.horizontal, compact ? 10 : 14)
              .frame(height: 32)
              .background { if selected { Capsule().fill(Color.white) } }
              .contentShape(Capsule())
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
      .padding(2)
      .background(Capsule().fill(Theme.raised))
      .fixedSize()
      HStack(spacing: 4) {
        Button("원근선 줄이기", systemImage: "minus") {
          model.changePerspective {
            $0.density = max($0.density - 4, PerspectiveGrid.densityRange.lowerBound)
          }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(IconButtonStyle(size: 32))
        .disabled(grid.density <= PerspectiveGrid.densityRange.lowerBound)
        Text(compact ? "\(grid.density)" : "밀도 \(grid.density)")
          .font(.subheadline.monospacedDigit().weight(.semibold))
          .foregroundStyle(Theme.text)
          .fixedSize()
        Button("원근선 늘리기", systemImage: "plus") {
          model.changePerspective {
            $0.density = min($0.density + 4, PerspectiveGrid.densityRange.upperBound)
          }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(IconButtonStyle(size: 32))
        .disabled(grid.density >= PerspectiveGrid.densityRange.upperBound)
      }
      Button {
        model.changePerspective { $0.showsDepthBands.toggle() }
      } label: {
        if compact {
          Label("근경·중경·원경", systemImage: "square.3.layers.3d.down.right").labelStyle(.iconOnly)
        } else {
          Label("근경·중경·원경", systemImage: "square.3.layers.3d.down.right")
        }
      }
      .buttonStyle(PillButtonStyle(prominent: grid.showsDepthBands))
      .fixedSize()
      Button("다 됐다", systemImage: "checkmark") { model.setEditingPerspective(false) }
        .buttonStyle(PillButtonStyle(prominent: true))
        .fixedSize()
    }
    .padding(.horizontal, 10)
    .frame(height: EditorLayout.barHeight)
    .floatingPanel(cornerRadius: EditorLayout.barHeight / 2)
    .fixedSize()
  }
}

/// 그리기 상태의 오른쪽 아래 — 원근 격자 고치기로 들어간다.
struct PerspectiveEntry: View {
  @Bindable var model: EditorModel

  var body: some View {
    Button {
      model.setEditingPerspective(true)
    } label: {
      Label("원근 격자", systemImage: "perspective")
    }
    .buttonStyle(PillButtonStyle())
    .shadow(color: .black.opacity(0.3), radius: 8, y: 3)
    .fixedSize()
  }
}
