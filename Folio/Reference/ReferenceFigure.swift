import FolioCore
import SwiftUI

// 참고 스케치 큰 그림의 사람 겹침(명세 6단계 「캐릭터 그림 읽기」): 자세 뼈대 · 행동선 · 등신 재기.

/// 좌우를 다른 빛으로 갈라 그림 속 사람의 왼쪽·오른쪽을 헷갈리지 않게 한다(카드 그림과 같은 빛).
enum FigureColors {
  static let action = ReferenceInk.color(ReferenceInk.action)

  static func of(_ joint: PoseJoint) -> Color { ReferenceInk.color(ReferenceInk.of(joint)) }

  static func bone(_ a: PoseJoint, _ b: PoseJoint) -> Color {
    ReferenceInk.color(ReferenceInk.bone(a, b))
  }
}

/// 스토리 참고의 사람 뼈대 — 보기만 한다(찾은 관절과 손으로 옮긴 관절만).
struct PeopleOverlayCanvas: View {
  let figures: [DrawnFigure]
  let imageRect: CGRect

  var body: some View {
    Canvas { ctx, _ in
      let map = ReferenceMapping(rect: imageRect)
      for figure in figures {
        for (a, b) in PoseJoint.bones {
          guard let p = figure.joints[a], let q = figure.joints[b] else { continue }
          var path = Path()
          path.move(to: map.view(p))
          path.addLine(to: map.view(q))
          ctx.stroke(
            path, with: .color(.black.opacity(0.45)),
            style: SwiftUI.StrokeStyle(lineWidth: 4.5, lineCap: .round))
          ctx.stroke(
            path, with: .color(FigureColors.bone(a, b).opacity(0.9)),
            style: SwiftUI.StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
      }
    }
    .allowsHitTesting(false)
  }
}

struct FigureOverlayCanvas: View {
  let pose: PoseReading
  let imageRect: CGRect

  var body: some View {
    Canvas { ctx, _ in
      let map = ReferenceMapping(rect: imageRect)
      func stroke(_ path: Path, _ color: Color, width: CGFloat, dash: [CGFloat] = []) {
        ctx.stroke(
          path, with: .color(.black.opacity(0.45)),
          style: SwiftUI.StrokeStyle(
            lineWidth: width + 2, lineCap: .round, lineJoin: .round, dash: dash))
        ctx.stroke(
          path, with: .color(color),
          style: SwiftUI.StrokeStyle(
            lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash))
      }
      if pose.shows(.heights) {
        drawHeights(ctx, map: map, stroke: stroke)
      }
      if pose.shows(.skeleton) {
        for (a, b) in PoseJoint.bones {
          guard let p = pose.joints[a], let q = pose.joints[b] else { continue }
          var path = Path()
          path.move(to: map.view(p))
          path.addLine(to: map.view(q))
          stroke(path, FigureColors.bone(a, b).opacity(0.9), width: 2.5)
        }
      }
      if pose.shows(.actionLine) {
        let line = pose.actionLine
        if line.count >= 2 {
          var path = Path()
          path.addLines(line.map(map.view))
          stroke(path, FigureColors.action, width: 4)
        }
      }
    }
    .allowsHitTesting(false)
  }

  /// 등신 재기: 찍은 점마다 가로 눈금과 이름, 머리 끝~발바닥을 잇는 세로 자, 머리 단위 눈금.
  private func drawHeights(
    _ ctx: GraphicsContext, map: ReferenceMapping,
    stroke: (Path, Color, CGFloat, [CGFloat]) -> Void
  ) {
    let marks = pose.marks
    let xs = pose.joints.values.map { map.view($0).x }
    let right = (xs.max() ?? imageRect.midX) + 12
    if let top = marks[.headTop].map(map.view), let sole = marks[.sole].map(map.view) {
      var ruler = Path()
      ruler.move(to: top)
      ruler.addLine(to: sole)
      stroke(ruler, .white.opacity(0.8), 1.5, [])
      // 머리 하나(머리 끝~턱)마다 작은 눈금 — 몇 등신인지 눈으로 세어 보게.
      if let chin = marks[.chin].map(map.view) {
        let unit = hypot(chin.x - top.x, chin.y - top.y)
        let length = hypot(sole.x - top.x, sole.y - top.y)
        if unit > 4, length > 0 {
          let (ux, uy) = ((sole.x - top.x) / length, (sole.y - top.y) / length)
          var ticks = Path()
          var d = unit
          while d < length {
            let p = CGPoint(x: top.x + ux * d, y: top.y + uy * d)
            ticks.move(to: CGPoint(x: p.x - 5, y: p.y))
            ticks.addLine(to: CGPoint(x: p.x + 5, y: p.y))
            d += unit
          }
          stroke(ticks, .white.opacity(0.8), 1.2, [])
        }
      }
    }
    for mark in HeightMark.allCases {
      guard let p = marks[mark].map(map.view) else { continue }
      var line = Path()
      line.move(to: p)
      line.addLine(to: CGPoint(x: max(right, p.x + 20), y: p.y))
      stroke(line, .white.opacity(0.7), 1, [5, 4])
      ctx.draw(
        Text(mark.label).font(.caption2.weight(.semibold)).foregroundStyle(Color.white),
        at: CGPoint(x: p.x - 14, y: p.y), anchor: .trailing)
    }
  }
}

/// 관절과 등신 점 손잡이. 손가락과 펜슬 모두 끈다.
struct FigureHandles: View {
  @Bindable var model: ReferenceViewerModel
  let imageRect: CGRect
  let bounds: CGRect
  @State private var drag: Drag?

  enum Handle: Hashable {
    case joint(PoseJoint)
    case mark(HeightMark)
  }

  struct Drag {
    let handle: Handle
    let offset: CGSize
  }

  private var map: ReferenceMapping { ReferenceMapping(rect: imageRect) }

  struct Spot {
    let handle: Handle
    let point: CGPoint
  }

  private var spots: [Spot] {
    guard let pose = model.pose else { return [] }
    var result: [Spot] = []
    if pose.shows(.heights) {
      for mark in HeightMark.allCases {
        if let p = pose.marks[mark] { result.append(Spot(handle: .mark(mark), point: map.view(p))) }
      }
    }
    if pose.shows(.skeleton) {
      for joint in PoseJoint.allCases {
        if let p = pose.joints[joint] {
          result.append(Spot(handle: .joint(joint), point: map.view(p)))
        }
      }
    }
    return result
  }

  var body: some View {
    ZStack {
      Color.clear
        .contentShape(Rectangle())
        .gesture(dragGesture)
      ForEach(spots, id: \.handle) { spot in
        handleView(spot.handle)
          .position(spot.point)
          .allowsHitTesting(false)
      }
    }
  }

  @ViewBuilder private func handleView(_ handle: Handle) -> some View {
    let active = drag?.handle == handle
    switch handle {
    case .joint(let joint):
      Circle()
        .fill(FigureColors.of(joint))
        .overlay(Circle().strokeBorder(Color.black.opacity(0.55), lineWidth: 1.5))
        .frame(width: active ? 20 : 15, height: active ? 20 : 15)
        .shadow(color: .black.opacity(0.4), radius: 2)
        .accessibilityLabel(joint.label)
    case .mark(let mark):
      Capsule()
        .fill(Color.white)
        .overlay(Capsule().strokeBorder(Color.black.opacity(0.55), lineWidth: 1.5))
        .frame(width: active ? 30 : 24, height: active ? 14 : 11)
        .shadow(color: .black.opacity(0.4), radius: 2)
        .accessibilityLabel("등신 재기 \(mark.label)")
    }
  }

  /// 관절이 붙어 있어 조금 작게 잡는다 — 가장 가까운 것을 고르므로 손가락이 닿는 쪽이 잡힌다.
  private static let grabRadius: CGFloat = 28

  private var dragGesture: some Gesture {
    DragGesture(minimumDistance: 0, coordinateSpace: .local)
      .onChanged { value in
        if drag == nil {
          let start = value.startLocation
          guard
            let spot = spots.min(by: {
              hypot($0.point.x - start.x, $0.point.y - start.y)
                < hypot($1.point.x - start.x, $1.point.y - start.y)
            }), hypot(spot.point.x - start.x, spot.point.y - start.y) <= Self.grabRadius
          else { return }
          drag = Drag(
            handle: spot.handle,
            offset: CGSize(width: spot.point.x - start.x, height: spot.point.y - start.y))
        }
        guard let drag else { return }
        // 그림 밖으로 잘린 팔다리도 짐작해 둘 수 있게 화면 안이면 그림 밖에도 놓는다.
        let p = CGPoint(
          x: min(max(value.location.x + drag.offset.width, bounds.minX), bounds.maxX),
          y: min(max(value.location.y + drag.offset.height, bounds.minY), bounds.maxY))
        let n = map.picture(p)
        model.updatePose { pose in
          switch drag.handle {
          case .joint(let joint): pose.joints[joint] = n
          case .mark(let mark): pose.marks[mark] = n
          }
        }
      }
      .onEnded { _ in
        guard drag != nil else { return }
        drag = nil
        model.commitPose()
      }
  }
}

/// 인물 겹침 켜고 끄기 · 자동으로 되돌리기.
struct FigureOverlayBar: View {
  @Bindable var model: ReferenceViewerModel

  var body: some View {
    if let pose = model.pose {
      HStack(spacing: 8) {
        toggle(.skeleton, icon: "figure.walk", on: pose.shows(.skeleton))
        toggle(.actionLine, icon: "scribble", on: pose.shows(.actionLine))
        toggle(.heights, icon: "ruler", on: pose.shows(.heights))
        Button("자동으로 되돌리기", systemImage: "arrow.counterclockwise") { model.resetPose() }
          .labelStyle(.iconOnly)
          .buttonStyle(IconButtonStyle(size: 36))
          .disabled(!pose.isEdited)
      }
      .padding(.horizontal, 10)
      .frame(height: EditorLayout.barHeight)
      .floatingPanel(cornerRadius: EditorLayout.barHeight / 2)
      .fixedSize()
    }
  }

  private func toggle(_ overlay: FigureOverlay, icon: String, on: Bool) -> some View {
    Button {
      model.toggle(overlay)
    } label: {
      Label(overlay.label, systemImage: icon)
    }
    .buttonStyle(PillButtonStyle(prominent: on))
    .accessibilityAddTraits(on ? .isSelected : [])
    .fixedSize()
  }
}
