import FolioCore
import SwiftUI

/// 참고 스케치의 큰 그림(명세 6단계 「참고 스케치」 표). 그 탭의 선을 겹치고, 각 겹침을 켜고 끄고, 손으로 고친다.
/// - 캐릭터: 그 사람 둘레를 크게 보인다. 자세 뼈대·행동선·등신 눈금, 관절·눈금 고치기, 「이 비율로 캐릭터 만들기」.
/// - 미술: 지평선·소실점·원근선·건물 선, 지평선·소실점 고치기, 「이 구도로 시작하기」(미술 설정).
/// - 메카·소품: 크게 보기만 한다(선·고치기·시작하기 없음).
/// - 장면: 구도선·지평선·주인공 자리·사람 뼈대, 고치기, 「이 구도로 시작하기」(장면 스케치).
/// 다른 탭의 스케치를 만드는 버튼은 두지 않는다. 손가락과 펜슬 모두 끈다.
struct ReferenceViewer: View {
  @Bindable var app: AppModel
  @Bindable var model: ReferenceViewerModel
  let onClose: () -> Void
  let onAction: (ReferenceAction) -> Void
  @State private var sheet: Sheet?
  @State private var action: ReferenceAction?

  private enum Sheet: Identifiable {
    case start, character
    var id: Self { self }
  }

  var body: some View {
    VStack(spacing: 0) {
      // 아래 무대의 무엇이 위로 넘쳐도 막대가 늘 앞에 있게.
      topBar.zIndex(1)
      ZStack(alignment: .top) {
        stage
        summary.padding(.top, 10)
      }
      .overlay(alignment: .bottom) {
        Group {
          if model.kind == .character {
            if model.pose != nil { FigureOverlayBar(model: model) }
          } else if model.kind.isRead, model.reading != nil {
            ReferenceOverlayBar(model: model)
          }
        }
        .padding(.bottom, 16)
      }
    }
    .background(Theme.background)
    .task { await model.load() }
    .sheet(
      item: $sheet,
      onDismiss: {
        // 시트가 다 닫힌 뒤에 넘긴다 — 보기 화면이 시트를 띄운 채로 닫히지 않게.
        if let action {
          self.action = nil
          onAction(action)
        }
      }
    ) { sheet in
      switch sheet {
      case .start:
        if let guide = model.guide {
          StartFromReferenceSheet(
            image: model.image, bookID: model.bookID, kind: model.kind, guide: guide,
            pose: model.startingPose
          ) { action = .sketch($0) }
        }
      case .character:
        if let pose = model.pose, let measurement = pose.measurement {
          CharacterFromReferenceSheet(
            app: app, measurement: measurement, image: model.display, pose: pose,
            direction: model.motionMatch?.direction
          ) { name, proportions in
            action = .character(name: name, proportions: proportions)
          }
        }
      }
    }
  }

  private var topBar: some View {
    CenteredBarLayout(spacing: 12) {
      HStack(spacing: 12) {
        Button {
          Task {
            await model.saveNow()
            onClose()
          }
        } label: {
          HStack(spacing: 4) {
            Image(systemName: "chevron.left").font(.body.weight(.semibold))
            Text("참고 스케치")
          }
          .foregroundStyle(Theme.secondaryText)
          .frame(height: 36)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        Text(model.image.name).font(.headline).foregroundStyle(Theme.text).lineLimit(1)
      }
      Text("\(model.kind.label) 참고").font(.subheadline.weight(.semibold))
        .foregroundStyle(Theme.secondaryText)
      HStack(spacing: 8) {
        switch model.kind {
        case .character:
          Button("이 비율로 캐릭터 만들기", systemImage: "figure.stand") { sheet = .character }
            .buttonStyle(PillButtonStyle(prominent: true))
            .disabled(model.pose?.measurement == nil)
        case .world, .story:
          Button("이 구도로 시작하기", systemImage: "square.and.pencil") { sheet = .start }
            .buttonStyle(PillButtonStyle(prominent: true))
            .disabled(model.reading == nil)
        case .mecha, .prop:
          EmptyView()
        }
      }
      .fixedSize()
    }
    .padding(.horizontal, 24)
    .padding(.vertical, 12)
    .background {
      Theme.background
        .overlay(alignment: .bottom) { Theme.hairline.frame(height: 1) }
        .ignoresSafeArea(edges: .top)
    }
  }

  /// 읽은 결과 한 줄. 예: 「6.5등신 · 어깨 5.2 · … · 가까운 포즈 달리기 접지 · 3/4 30°」, 「1점 투시 · 하이 앵글 · 기울기 0°」
  @ViewBuilder private var summary: some View {
    let line = summaryLine
    if let text = line.text {
      HStack(spacing: 8) {
        if line.busy { ProgressView().controlSize(.small) }
        Text(text).font(.footnote.weight(.semibold)).foregroundStyle(Theme.text)
        if line.edited {
          Text("고침").font(.caption2.weight(.semibold)).foregroundStyle(Theme.secondaryText)
        }
      }
      .padding(.horizontal, 14)
      .frame(height: 30)
      .floatingPanel(cornerRadius: 15)
      .allowsHitTesting(false)
    }
  }

  private var summaryLine: (text: String?, busy: Bool, edited: Bool) {
    if let failure = model.failure { return (failure, false, false) }
    switch model.kind {
    case .character:
      guard let pose = model.pose else { return (nil, false, false) }
      var parts: [String] = []
      // 숫자는 눈금을 끌어 잰 뒤에만 쓴다 — 관절에서 짐작한 등신은 카드처럼 믿을 수 없다(`PoseReading.measuredHeads`).
      if pose.measuredHeads == nil {
        parts.append(
          pose.heads == nil ? "등신 모름 — 눈금을 끌어 맞추세요" : "등신 짐작 — 눈금을 끌어 맞추세요")
      } else if let m = pose.measurement {
        parts.append(
          "\(formatHeight((m.heads * 10).rounded() / 10))등신 · 어깨 \(oneDecimal(m.shoulder)) · 가랑이 \(oneDecimal(m.crotch)) · 무릎 \(oneDecimal(m.knee))"
        )
      }
      if let match = model.motionMatch {
        let name =
          match.isOther
          ? "그 밖의 자세(가까운 포즈 \(match.motion.label))" : "가까운 포즈 \(match.motion.label)"
        parts.append("\(name) · \(directionLabel(match.direction))")
      }
      return (parts.joined(separator: " · "), false, pose.isEdited)
    case .mecha, .prop:
      return (nil, false, false)
    case .world, .story:
      if model.isReading { return ("구도를 읽는 중…", true, false) }
      guard let reading = model.reading else { return (nil, false, false) }
      let c = reading.current
      let tilt = c.horizon.map { h -> String in
        let d = Int(h.tilt.rounded())
        return "기울기 " + (d < 0 ? "−\(-d)°" : "\(d)°")
      }
      let head =
        model.kind == .world
        ? reading.perspectiveSummary : c.sceneSummary(people: model.figures?.people.count ?? 0)
      return ([head, tilt].compactMap { $0 }.joined(separator: " · "), false, reading.isEdited)
    }
  }

  private func oneDecimal(_ v: Double) -> String { formatHeight((v * 10).rounded() / 10) }

  private var stage: some View {
    GeometryReader { geo in
      let bounds = CGRect(origin: .zero, size: geo.size)
      // 위 요약 줄과 아래 막대를 피하고, 그림 밖 소실점을 끌 자리를 남긴다.
      let area = bounds.inset(by: UIEdgeInsets(top: 56, left: 48, bottom: 88, right: 48))
      let rect =
        model.focus.map { zoomed($0, in: area) } ?? fitted(aspect: model.image.aspect, in: area)
      ZStack {
        // 그림은 보이기만 한다. 사람 둘레로 키우면 무대 위로 넘치는데, `clipped()`는 그리기만 자르고 터치는 받아
        // 위 막대의 버튼을 가린다.
        Group {
          if let display = model.display {
            Image(uiImage: display)
              .resizable()
              .frame(width: rect.width, height: rect.height)
              .position(x: rect.midX, y: rect.midY)
          } else {
            Theme.surface.frame(width: rect.width, height: rect.height)
              .position(x: rect.midX, y: rect.midY)
          }
        }
        .allowsHitTesting(false)
        switch model.kind {
        case .character:
          if let pose = model.pose {
            FigureOverlayCanvas(pose: pose, imageRect: rect)
            FigureHandles(model: model, imageRect: rect, bounds: bounds)
          }
        case .world, .story:
          if let reading = model.reading {
            let allowed = Set(ReferenceOverlay.shown(in: model.kind))
            let hidden = Set(ReferenceOverlay.allCases).subtracting(allowed)
              .union(reading.hiddenOverlays)
            ReferenceOverlayCanvas(
              reading: reading, hidden: hidden, imageRect: rect, bounds: bounds)
            if !hidden.contains(.people), let figures = model.figures {
              PeopleOverlayCanvas(figures: figures.figures, imageRect: rect)
            }
            ReferenceHandles(model: model, imageRect: rect, bounds: bounds, allowed: allowed)
          }
        case .mecha, .prop:
          EmptyView()
        }
      }
      .clipped()
    }
  }

  private func fitted(aspect: Double, in area: CGRect) -> CGRect {
    guard area.width > 0, area.height > 0, aspect > 0 else { return area }
    let width = min(area.width, area.height * aspect)
    let height = width / aspect
    return CGRect(
      x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height)
  }

  /// 그림 비율 `focus` 자리가 `area`를 채우게 그림 전체를 놓은 사각형(넘치는 곳은 잘린다).
  private func zoomed(_ focus: CGRect, in area: CGRect) -> CGRect {
    let aspect = model.image.aspect
    guard area.width > 0, area.height > 0, aspect > 0, focus.width > 0, focus.height > 0 else {
      return fitted(aspect: aspect, in: area)
    }
    // 그림 높이 1을 화면 몇 pt로 보일지.
    let scale = min(area.width / (focus.width * aspect), area.height / focus.height)
    return CGRect(
      x: area.midX - focus.midX * aspect * scale, y: area.midY - focus.midY * scale,
      width: aspect * scale, height: scale)
  }
}

// MARK: - 겹침

/// 그림 비율 ↔ 화면 좌표.
struct ReferenceMapping {
  let rect: CGRect

  func view(_ p: CGPoint) -> CGPoint {
    CGPoint(x: rect.minX + p.x * rect.width, y: rect.minY + p.y * rect.height)
  }

  func picture(_ p: CGPoint) -> CGPoint {
    CGPoint(x: (p.x - rect.minX) / rect.width, y: (p.y - rect.minY) / rect.height)
  }

  /// 지평선이 그림 가로 가운데에서 지나는 화면 점.
  func horizonCenter(_ h: HorizonLine) -> CGPoint { view(CGPoint(x: 0.5, y: h.height)) }
}

/// 사진 위에서도 보이게 선마다 어두운 테두리를 먼저 긋는다.
struct ReferenceOverlayCanvas: View {
  let reading: CompositionReading
  let hidden: Set<ReferenceOverlay>
  let imageRect: CGRect
  let bounds: CGRect

  static let violet = ReferenceInk.color(ReferenceInk.violet)
  static let building = ReferenceInk.color(ReferenceInk.building)

  var body: some View {
    Canvas { ctx, _ in
      let composition = reading.current
      let map = ReferenceMapping(rect: imageRect)
      func stroke(
        _ path: Path, _ color: Color, width: CGFloat, dash: [CGFloat] = [], outline: Bool = true
      ) {
        if outline {
          ctx.stroke(
            path, with: .color(.black.opacity(0.45)),
            style: SwiftUI.StrokeStyle(lineWidth: width + 2, lineCap: .round, dash: dash))
        }
        ctx.stroke(
          path, with: .color(color),
          style: SwiftUI.StrokeStyle(lineWidth: width, lineCap: .round, dash: dash))
      }
      if !hidden.contains(.grid) {
        var path = Path()
        for (a, b) in compositionLines(composition.grid, size: imageRect.size) {
          path.move(to: CGPoint(x: imageRect.minX + a.x, y: imageRect.minY + a.y))
          path.addLine(to: CGPoint(x: imageRect.minX + b.x, y: imageRect.minY + b.y))
        }
        stroke(path, .white.opacity(0.8), width: 1.2)
      }
      // 원근선과 건물 선은 카드와 같은 계산·같은 밀도로 긋는다(그림 크기를 캔버스로 본다) — 근거가 있는 소실점만, 원근선은
      // 옅고 가늘게, 건물 선은 진하게.
      let unit = CGSize(width: composition.aspect * 1000, height: 1000)
      let scale = imageRect.height / 1000
      let perspective = referencePerspective(reading, canvasSize: unit)
      if !hidden.contains(.perspective) {
        var rays = Path()
        for ray in perspective.rays where ray.count >= 2 {
          rays.addLines(
            ray.map { CGPoint(x: imageRect.minX + $0.x * scale, y: imageRect.minY + $0.y * scale) })
        }
        stroke(rays, Self.violet.opacity(0.4), width: 0.8, outline: false)
      }
      if !hidden.contains(.buildings) {
        var found = Path()
        var extended = Path()
        for line in perspective.buildings {
          found.move(to: map.view(line.found.0))
          found.addLine(to: map.view(line.found.1))
          extended.move(to: map.view(line.extended.0))
          extended.addLine(to: map.view(line.extended.1))
        }
        stroke(extended, Self.building.opacity(0.35), width: 0.8, outline: false)
        stroke(found, Self.building, width: 2.2)
      }
      // 지평선은 그림 밖까지 긋는다 — 그림 밖으로 벗어난 지평선도 보고 끌어올 수 있게.
      if !hidden.contains(.horizon), let h = composition.horizon {
        let c = map.horizonCenter(h)
        let r = h.tilt * .pi / 180
        let far = max(bounds.width, bounds.height) * 2
        var path = Path()
        path.move(to: CGPoint(x: c.x - cos(r) * far, y: c.y - sin(r) * far))
        path.addLine(to: CGPoint(x: c.x + cos(r) * far, y: c.y + sin(r) * far))
        stroke(path, Self.violet, width: 2.4, dash: [12, 6])
      }
      if !hidden.contains(.subject), let subject = composition.subject {
        let target = subjectTarget(subject, grid: composition.grid, aspect: composition.aspect)
        let (s, t) = (map.view(subject), map.view(target))
        var line = Path()
        line.move(to: s)
        line.addLine(to: t)
        stroke(line, .white.opacity(0.85), width: 1.2, dash: [4, 4])
        let dot = Path(ellipseIn: CGRect(x: t.x - 5, y: t.y - 5, width: 10, height: 10))
        ctx.fill(dot, with: .color(.white))
        ctx.stroke(dot, with: .color(.black.opacity(0.5)), lineWidth: 1)
      }
    }
    .allowsHitTesting(false)
  }
}

// MARK: - 끌어 고치기

/// 지평선·소실점·주인공 자리 손잡이. 손가락과 펜슬 모두 끈다.
private struct ReferenceHandles: View {
  @Bindable var model: ReferenceViewerModel
  let imageRect: CGRect
  let bounds: CGRect
  /// 그 탭에 겹치는 선의 손잡이만 둔다.
  let allowed: Set<ReferenceOverlay>
  @State private var drag: Drag?

  enum Handle: Equatable {
    case subject
    case vanishing(Int)
    case horizonMove
    case horizonTurn
  }

  struct Drag {
    let handle: Handle
    /// 잡은 자리와 손잡이 가운데 사이 — 손잡이가 손가락 밑으로 튀지 않게.
    let offset: CGSize
  }

  struct Spot {
    let handle: Handle
    let point: CGPoint
    /// 화면 밖에 있는 점을 테두리에 붙여 보인 것.
    let atEdge: Bool
    /// 화면 밖 점이 있는 쪽(라디안).
    var direction = 0.0
    /// 근거가 약해 부채를 긋지 않는 소실점 — 흐리게 두고, 끌어 고치면 부채가 생긴다.
    var weak = false
  }

  private var map: ReferenceMapping { ReferenceMapping(rect: imageRect) }

  /// 손잡이를 둘 수 있는 곳. 그림 밖 여백까지 쓴다.
  private var reach: CGRect { bounds.insetBy(dx: 22, dy: 22) }

  private var spots: [Spot] {
    guard let reading = model.reading else { return [] }
    let c = reading.current
    var result: [Spot] = []
    if allowed.contains(.horizon), reading.shows(.horizon), let h = c.horizon {
      let center = map.horizonCenter(h)
      if reach.contains(center) {
        result.append(Spot(handle: .horizonMove, point: center, atEdge: false))
        let r = h.tilt * .pi / 180
        let arm = min(imageRect.width * 0.36, 280)
        result.append(
          Spot(
            handle: .horizonTurn,
            point: CGPoint(x: center.x + cos(r) * arm, y: center.y + sin(r) * arm), atEdge: false))
      } else {
        let clamped = CGPoint(
          x: center.x, y: min(max(center.y, reach.minY), reach.maxY))
        result.append(
          Spot(
            handle: .horizonMove, point: clamped, atEdge: true,
            direction: center.y < reach.minY ? -.pi / 2 : .pi / 2))
      }
    }
    if allowed.contains(.perspective), reading.shows(.perspective) {
      let counted = c.countedVanishingPoints
      let fans = Set(reading.fanPoints)
      for (i, vp) in c.vanishingPoints.enumerated() where counted.contains(vp) {
        let p = map.view(vp.position)
        if reach.contains(p) {
          result.append(
            Spot(handle: .vanishing(i), point: p, atEdge: false, weak: !fans.contains(i)))
        } else {
          let (edge, angle) = clampToReach(p)
          result.append(
            Spot(
              handle: .vanishing(i), point: edge, atEdge: true, direction: angle,
              weak: !fans.contains(i)))
        }
      }
    }
    if allowed.contains(.subject), reading.shows(.subject), let s = c.subject {
      result.append(Spot(handle: .subject, point: map.view(s), atEdge: false))
    }
    return result
  }

  /// 화면 가운데에서 `p` 쪽으로 가다 손잡이 자리의 테두리에 닿는 점.
  private func clampToReach(_ p: CGPoint) -> (CGPoint, Double) {
    let c = CGPoint(x: reach.midX, y: reach.midY)
    let (dx, dy) = (p.x - c.x, p.y - c.y)
    let angle = atan2(dy, dx)
    let sx = dx == 0 ? Double.infinity : (reach.width / 2) / abs(dx)
    let sy = dy == 0 ? Double.infinity : (reach.height / 2) / abs(dy)
    let s = min(sx, sy, 1)
    return (CGPoint(x: c.x + dx * s, y: c.y + dy * s), angle)
  }

  var body: some View {
    ZStack {
      HandleDragArea(grab: grab, move: move, release: release)
      ForEach(Array(spots.enumerated()), id: \.offset) { _, spot in
        handleView(spot)
          .position(spot.point)
          .allowsHitTesting(false)
      }
    }
  }

  @ViewBuilder private func handleView(_ spot: Spot) -> some View {
    let active = drag?.handle == spot.handle
    switch spot.handle {
    case .subject:
      Circle()
        .strokeBorder(Color.white, lineWidth: active ? 3 : 2.5)
        .background(Circle().fill(ReferenceOverlayCanvas.violet.opacity(0.35)))
        .frame(width: 34, height: 34)
        .shadow(color: .black.opacity(0.5), radius: 3)
        .accessibilityLabel("주인공 자리")
    case .vanishing:
      ZStack {
        Circle().fill(ReferenceOverlayCanvas.violet)
        if spot.atEdge {
          Image(systemName: "arrow.right")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(Color.black)
            .rotationEffect(.radians(spot.direction))
        } else {
          Circle().fill(Color.white).frame(width: 6, height: 6)
        }
      }
      .frame(width: active ? 28 : 24, height: active ? 28 : 24)
      .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
      .shadow(color: .black.opacity(0.5), radius: 3)
      .opacity(spot.weak && !active ? 0.4 : 1)
      .accessibilityLabel(
        spot.weak ? "근거가 약한 소실점" : spot.atEdge ? "화면 밖 소실점" : "소실점")
    case .horizonMove:
      Capsule()
        .fill(ReferenceOverlayCanvas.violet)
        .overlay(Capsule().strokeBorder(Color.white, lineWidth: 2))
        .frame(width: 44, height: 18)
        .overlay {
          if spot.atEdge {
            Image(systemName: spot.direction < 0 ? "chevron.up" : "chevron.down")
              .font(.system(size: 10, weight: .bold)).foregroundStyle(Color.black)
          }
        }
        .shadow(color: .black.opacity(0.5), radius: 3)
        .accessibilityLabel("지평선 높이")
    case .horizonTurn:
      Image(systemName: "arrow.triangle.2.circlepath")
        .font(.system(size: 11, weight: .bold))
        .foregroundStyle(Color.black)
        .frame(width: 24, height: 24)
        .background(Circle().fill(Color.white))
        .shadow(color: .black.opacity(0.5), radius: 3)
        .accessibilityLabel("지평선 기울기")
    }
  }

  /// 손잡이를 잡는 거리(pt). 손가락 끝보다 조금 크게 둔다.
  private static let grabRadius: CGFloat = 34

  private func grab(at start: CGPoint) -> Bool {
    guard
      let spot = spots.min(by: {
        hypot($0.point.x - start.x, $0.point.y - start.y)
          < hypot($1.point.x - start.x, $1.point.y - start.y)
      }), hypot(spot.point.x - start.x, spot.point.y - start.y) <= Self.grabRadius
    else { return false }
    // 테두리에 붙인 손잡이는 손가락 자리로 바로 옮긴다 — 화면 밖 먼 점에서 조금씩 끌어올 수 없어서.
    let offset =
      spot.atEdge
      ? .zero : CGSize(width: spot.point.x - start.x, height: spot.point.y - start.y)
    drag = Drag(handle: spot.handle, offset: offset)
    return true
  }

  private func move(to location: CGPoint) {
    guard let drag else { return }
    apply(
      drag.handle,
      at: CGPoint(x: location.x + drag.offset.width, y: location.y + drag.offset.height))
  }

  private func release() {
    guard drag != nil else { return }
    drag = nil
    model.commit()
  }

  private func apply(_ handle: Handle, at p: CGPoint) {
    let n = map.picture(p)
    model.update { c in
      switch handle {
      case .subject:
        c.subject = CGPoint(x: min(max(n.x, 0), 1), y: min(max(n.y, 0), 1))
      case .vanishing(let i):
        guard c.vanishingPoints.indices.contains(i) else { return }
        c.vanishingPoints[i].position = n
      case .horizonMove:
        let tilt = c.horizon?.tilt ?? 0
        // 기울기는 그대로 두고, 그 선이 손가락 자리를 지나게 가운데 높이를 정한다.
        let height = n.y - (n.x - 0.5) * c.aspect * tan(tilt * .pi / 180)
        c.horizon = HorizonLine(height: height, tilt: tilt)
      case .horizonTurn:
        guard let h = c.horizon else { return }
        let center = map.horizonCenter(h)
        var degrees = atan2(p.y - center.y, p.x - center.x) * 180 / .pi
        if degrees > 90 { degrees -= 180 }
        if degrees < -90 { degrees += 180 }
        degrees = min(max(degrees, -45), 45)
        // 손으로 정확히 수평에 맞추기 어려워 0 가까이에서는 0에 붙인다.
        if abs(degrees) < 1 { degrees = 0 }
        c.horizon = HorizonLine(height: h.height, tilt: degrees)
      }
    }
  }
}

// MARK: - 아래 막대

/// 겹침 켜고 끄기 · 구도선 종류 · 소실점 · 자동으로 되돌리기. 그 탭에 겹치는 선만 둔다.
private struct ReferenceOverlayBar: View {
  @Bindable var model: ReferenceViewerModel

  var body: some View {
    if let reading = model.reading {
      VStack(spacing: 8) {
        if let notice = notice(reading.current) {
          Text(notice)
            .font(.footnote.weight(.medium))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .floatingPanel(cornerRadius: 14)
        }
        // 11인치 세로처럼 좁으면 아이콘만 둔다.
        ViewThatFits(in: .horizontal) {
          bar(reading, compact: false)
          bar(reading, compact: true)
        }
      }
    }
  }

  /// 찾지 못한 것을 기본값으로 채우지 않고 알린다(명세 「구도 읽기」).
  private func notice(_ c: ReadComposition) -> String? {
    let missingHorizon = c.horizon == nil
    guard model.kind == .world else {
      return missingHorizon ? "지평선을 찾지 못했습니다 — 「구도선 ▾ › 지평선 정하기」로 직접 놓으세요" : nil
    }
    let missingPoints = c.countedVanishingPoints.isEmpty
    switch (missingPoints, missingHorizon) {
    case (true, true): return "소실점과 지평선을 찾지 못했습니다 — 「소실점 ▾」에서 직접 찍으세요"
    case (true, false): return "소실점을 찾지 못했습니다 — 「소실점 ▾ › 소실점 더하기」로 직접 찍으세요"
    case (false, true): return "지평선을 찾지 못했습니다 — 「소실점 ▾ › 지평선 정하기」로 직접 놓으세요"
    case (false, false): return nil
    }
  }

  private func bar(_ reading: CompositionReading, compact: Bool) -> some View {
    HStack(spacing: compact ? 6 : 8) {
      if model.kind == .story {
        Menu {
          Picker(
            "구도선 종류",
            selection: Binding(get: { reading.current.grid }, set: { model.setGrid($0) })
          ) {
            ForEach(CompositionGrid.allCases, id: \.self) { grid in
              Text(grid == reading.detected.grid ? "\(grid.label) (읽은 값)" : grid.label).tag(grid)
            }
          }
          Button(
            reading.shows(.grid) ? "구도선 숨기기" : "구도선 보이기",
            systemImage: reading.shows(.grid) ? "eye.slash" : "eye"
          ) { model.toggle(.grid) }
          if reading.current.horizon == nil {
            Button("지평선 정하기", systemImage: "line.horizontal.3") { model.addHorizon() }
          }
        } label: {
          ChipLabel(
            title: "구도선", value: reading.current.grid.label,
            systemImage: "squareshape.split.3x3", compact: compact
          )
          .opacity(reading.shows(.grid) ? 1 : 0.55)
        }
        toggle(.horizon, icon: "line.diagonal", compact: compact)
        toggle(.subject, icon: "scope", compact: compact)
        toggle(.people, icon: "figure.2", compact: compact)
      } else {
        Menu {
          Button("소실점 더하기", systemImage: "plus.circle") { model.addVanishingPoint() }
          if reading.current.horizon == nil {
            Button("지평선 정하기", systemImage: "line.horizontal.3") { model.addHorizon() }
          }
          if !reading.current.vanishingPoints.isEmpty {
            Button("소실점 모두 지우기", systemImage: "trash", role: .destructive) {
              model.clearVanishingPoints()
            }
          }
        } label: {
          ChipLabel(
            title: "소실점", value: "\(reading.current.countedVanishingPoints.count)개",
            systemImage: "plus.viewfinder", compact: compact)
        }
        toggle(.horizon, icon: "line.diagonal", compact: compact)
        toggle(.perspective, icon: "perspective", compact: compact)
        toggle(.buildings, icon: "building.2", compact: compact)
      }
      Button("자동으로 되돌리기", systemImage: "arrow.counterclockwise") {
        model.resetToDetected()
      }
      .labelStyle(.iconOnly)
      .buttonStyle(IconButtonStyle(size: 36))
      .disabled(!reading.isEdited)
    }
    .padding(.horizontal, 10)
    .frame(height: EditorLayout.barHeight)
    .floatingPanel(cornerRadius: EditorLayout.barHeight / 2)
    .fixedSize()
  }

  private func toggle(_ overlay: ReferenceOverlay, icon: String, compact: Bool) -> some View {
    let on = model.reading?.shows(overlay) ?? true
    return Button {
      model.toggle(overlay)
    } label: {
      if compact {
        Label(overlay.label, systemImage: icon).labelStyle(.iconOnly)
      } else {
        Label(overlay.label, systemImage: icon)
      }
    }
    .buttonStyle(PillButtonStyle(prominent: on))
    .accessibilityAddTraits(on ? .isSelected : [])
    .fixedSize()
  }
}
