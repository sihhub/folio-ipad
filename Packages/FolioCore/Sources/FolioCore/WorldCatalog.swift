import Foundation
import simd

// 명세 「기본 세계」의 일곱 세계. 덩어리만으로도 공간감과 원근이 읽히게 앞·중간·먼 곳에 덩어리를 나눠 두고,
// 추천 구도에는 로우 앵글·부감·1점·2점 원근이 섞이게 했다. 특정 작품의 장소를 옮기지 않는다.

extension World {
  public static let builtIn: [World] = [
    mountainTemple, alley, corridor, plaza, forestPath, coastCliff, empty,
  ]

  public static let empty: World = {
    let shots = [
      shot("empty-1", "눈높이 1점", eye: (0, 1.6, 0), yaw: 0, pitch: 0),
      shot("empty-2", "2점 투시", eye: (0, 1.6, 0), yaw: 45, pitch: 0),
      shot("empty-3", "부감", eye: (0, 18, 22), yaw: 0, pitch: -38),
    ]
    return World(
      id: "empty", name: "빈 땅", shapes: [], shots: shots, start: shots[0].camera, ceiling: 100,
      bounds: WorldBounds(minX: -200, maxX: 200, minZ: -200, maxZ: 200), gridCell: 2,
      fadeDistance: 200)
  }()
}

// MARK: - 짓는 도구

private func at(_ x: Double, _ y: Double, _ z: Double, yaw: Double = 0, tilt: Double = 0)
  -> WorldPlacement
{
  WorldPlacement(x, y, z, yaw: yaw, tilt: tilt)
}

private func box(
  _ w: Double, _ d: Double, _ h: Double, _ x: Double, _ y: Double, _ z: Double, yaw: Double = 0
) -> WorldShape {
  WorldShape(.box(width: w, depth: d, height: h), at: at(x, y, z, yaw: yaw))
}

/// 두 모서리(위에서 본 x·z 범위)와 높이 범위로 상자를 놓는다.
private func block(
  x: ClosedRange<Double>, z: ClosedRange<Double>, y: ClosedRange<Double> = 0...1
) -> WorldShape {
  box(
    x.upperBound - x.lowerBound, z.upperBound - z.lowerBound, y.upperBound - y.lowerBound,
    (x.lowerBound + x.upperBound) / 2, y.lowerBound, (z.lowerBound + z.upperBound) / 2)
}

private func slab(
  _ w: Double, _ d: Double, _ h: Double, inset: Double, _ x: Double, _ y: Double, _ z: Double,
  insetZ: Double? = nil, yaw: Double = 0
) -> WorldShape {
  WorldShape(
    .slab(width: w, depth: d, height: h, insetX: inset, insetZ: insetZ ?? inset),
    at: at(x, y, z, yaw: yaw))
}

private func pillar(_ r: Double, _ h: Double, _ x: Double, _ y: Double, _ z: Double) -> WorldShape {
  WorldShape(.pillar(radius: r, height: h), at: at(x, y, z))
}

private func cone(
  _ rb: Double, _ rt: Double, _ h: Double, _ x: Double, _ y: Double, _ z: Double, sides: Int = 24
) -> WorldShape {
  WorldShape(.cone(bottomRadius: rb, topRadius: rt, height: h, sides: sides), at: at(x, y, z))
}

private func rock(
  _ w: Double, _ h: Double, _ d: Double, _ x: Double, _ y: Double, _ z: Double, seed: UInt64,
  peak: Double = 0, yaw: Double = 0
) -> WorldShape {
  WorldShape(
    .rock(width: w, height: h, depth: d, seed: seed, peak: peak), at: at(x, y, z, yaw: yaw))
}

/// 눈 자리와 바라보는 점으로 카메라를 정한다.
private func look(
  from e: (Double, Double, Double), to t: (Double, Double, Double), lens: Lens = .standard,
  pitch fixed: Double? = nil
) -> WorldCameraState {
  let (dx, dy, dz) = (t.0 - e.0, t.1 - e.1, t.2 - e.2)
  let yaw = atan2(-dx, -dz) * 180 / .pi
  let pitch = fixed ?? atan2(dy, hypot(dx, dz)) * 180 / .pi
  return WorldCameraState(
    position: WorldPoint(x: e.0, y: e.1, z: e.2), yaw: normalizedDegrees(yaw), pitch: pitch,
    lens: lens)
}

private func shot(
  _ id: String, _ name: String, from e: (Double, Double, Double),
  to t: (Double, Double, Double), lens: Lens = .standard, pitch: Double? = nil
) -> WorldShot {
  WorldShot(id: id, name: name, camera: look(from: e, to: t, lens: lens, pitch: pitch))
}

private func shot(
  _ id: String, _ name: String, eye e: (Double, Double, Double), yaw: Double, pitch: Double,
  lens: Lens = .standard
) -> WorldShot {
  WorldShot(
    id: id, name: name,
    camera: WorldCameraState(
      position: WorldPoint(x: e.0, y: e.1, z: e.2), yaw: yaw, pitch: pitch, lens: lens))
}

/// 석등: 받침 · 기둥 · 불집 · 지붕돌 · 꼭지.
private func lantern(_ x: Double, _ y: Double, _ z: Double, scale s: Double = 1) -> [WorldShape] {
  [
    slab(1.0 * s, 1.0 * s, 0.45 * s, inset: 0.12 * s, x, y, z),
    pillar(0.17 * s, 1.15 * s, x, y + 0.45 * s, z),
    box(0.72 * s, 0.72 * s, 0.6 * s, x, y + 1.6 * s, z),
    slab(1.25 * s, 1.25 * s, 0.38 * s, inset: 0.45 * s, x, y + 2.2 * s, z),
    cone(0.14 * s, 0, 0.32 * s, x, y + 2.58 * s, z, sides: 12),
  ]
}

/// 침엽수: 줄기 하나에 원뿔 세 겹.
private func conifer(_ x: Double, _ z: Double, size s: Double) -> [WorldShape] {
  [
    pillar(0.22 * s, 2.6 * s, x, 0, z),
    cone(2.3 * s, 0, 4.4 * s, x, 1.7 * s, z),
    cone(1.8 * s, 0, 3.6 * s, x, 3.9 * s, z),
    cone(1.25 * s, 0, 2.9 * s, x, 5.9 * s, z),
  ]
}

/// 활엽수: 줄기와 찌그러진 덩어리 잎.
private func broadleaf(_ x: Double, _ z: Double, size s: Double, seed: UInt64) -> [WorldShape] {
  [
    pillar(0.28 * s, 4.2 * s, x, 0, z),
    rock(5.4 * s, 4.6 * s, 5.0 * s, x, 3.4 * s, z, seed: seed),
  ]
}

// MARK: - 산 위 절

extension World {
  /// 긴 돌계단이 높은 축대로 오르고, 그 위에 여러 층 탑과 법당, 둘레에 겹겹의 산.
  public static let mountainTemple: World = {
    var s: [WorldShape] = []
    // 축대 두 단: 앞(높이 18, z 0 ~ −44)과 뒤(높이 24).
    s.append(block(x: -32...32, z: -44...0, y: 0...18))
    s.append(block(x: -26...26, z: -76...(-44), y: 0...24))
    // 긴 돌계단: 25단씩 네 번, 사이에 층계참. 첫 단은 z 48, 맨 위는 축대 앞면(z 0)에 닿는다.
    s.append(
      WorldShape(
        .stairs(width: 6, rise: 0.18, run: 0.4, flights: [25, 25, 25, 25], landing: 3, top: 0.6),
        at: at(0, 0, 48)))
    // 뒤 축대로 오르는 짧은 계단.
    s.append(
      WorldShape(
        .stairs(width: 5, rise: 6.0 / 33, run: 0.4, flights: [33], landing: 0, top: 0.4),
        at: at(0, 18, -30.8)))
    // 계단 아래 문: 두 기둥, 인방, 맞배지붕.
    s += [
      pillar(0.35, 5, -3.6, 0, 54), pillar(0.35, 5, 3.6, 0, 54),
      box(9.2, 0.8, 0.6, 0, 5, 54),
      WorldShape(.roof(width: 10.4, depth: 3.0, height: 1.5), at: at(0, 5.6, 54)),
    ]
    // 석등: 계단 아래, 층계참마다, 축대 위.
    s += lantern(-4.6, 0, 50) + lantern(4.6, 0, 50)
    for landing in 1...3 {
      let u = Double(landing) * (24 * 0.4 + 3) - 1.5
      let y = Double(landing * 25) * 0.18
      s += lantern(-2.4, y, 48 - u, scale: 0.8) + lantern(2.4, y, 48 - u, scale: 0.8)
    }
    s += lantern(-4.5, 18, -3.5) + lantern(4.5, 18, -3.5)
    s += lantern(-8, 18, -16) + lantern(8, 18, -16)
    // 오층탑: 기단 위에 몸돌과 처마를 번갈아 쌓고, 맨 위에 꼭대기 장식.
    var y = 18.0
    s.append(slab(11, 11, 1.2, inset: 0.4, 0, y, -16))
    y += 1.2
    for tier in 0..<5 {
      let body = 6.6 - 1.05 * Double(tier)
      let height = tier == 0 ? 3.4 : 2.5
      s.append(box(body, body, height, 0, y, -16))
      y += height
      s.append(slab(body + 3.4, body + 3.4, 0.75, inset: 1.5, 0, y, -16))
      y += 0.75
    }
    s += [pillar(0.16, 4.2, 0, y, -16), cone(0.5, 0, 0.9, 0, y + 1.2, -16, sides: 16)]
    // 뒤 축대의 법당: 몸채, 앞 기둥 열, 우진각 지붕.
    s.append(box(20, 12, 7, 0, 24, -62))
    for i in 0..<6 {
      s.append(pillar(0.34, 7, -8.5 + Double(i) * 3.4, 24, -54.6))
    }
    s.append(slab(25, 17, 5.2, inset: 6, 0, 31, -61.4, insetZ: 8))
    // 축대 옆을 감싸는 산 어깨와 가까운 언덕.
    s += [
      slab(48, 80, 15, inset: 18, -50, 0, -30, insetZ: 12),
      slab(46, 80, 14, inset: 17, 52, 0, -34, insetZ: 12),
      slab(60, 48, 9, inset: 24, -62, 0, 40, insetZ: 18),
      slab(56, 44, 7, inset: 22, 66, 0, 30, insetZ: 16),
    ]
    // 문 앞 골짜기의 나무.
    for (i, p) in [(-12.0, 60.0), (-17, 50), (-11, 42), (13, 62), (18, 51), (12, 41)].enumerated() {
      s += conifer(p.0, p.1, size: 0.9 + 0.1 * Double(i % 3))
    }
    // 겹겹의 산: 뒤로, 옆으로, 앞 골짜기 너머로 멀어질수록 크게.
    let ranges: [(Double, Double, Double, Double, Double, Double, UInt64)] = [
      (170, 95, 120, 0, 0, -150, 11), (130, 70, 170, -120, 0, -70, 12),
      (140, 76, 170, 130, 0, -60, 13),
      (280, 150, 200, -190, 0, -330, 14), (300, 170, 230, 170, 0, -370, 15),
      (420, 230, 260, 0, 0, -540, 16), (520, 260, 300, -420, 0, -720, 17),
      (600, 300, 320, 380, 0, -820, 18),
      (320, 120, 200, -260, 0, 330, 19), (360, 150, 240, 230, 0, 430, 20),
      (620, 230, 300, 0, 0, 720, 21), (500, 200, 300, -560, 0, 300, 22),
      (520, 210, 300, 560, 0, 160, 23),
    ]
    for r in ranges {
      s.append(rock(r.0, r.1, r.2, r.3, r.4, r.5, seed: r.6, peak: 0.62, yaw: Double(r.6) * 37))
    }
    let shots = [
      shot(
        "temple-1", "계단 아래에서 탑 올려다보기", from: (0.6, 1.6, 60), to: (0, 25, -16), lens: .wide),
      shot("temple-2", "산 너머로 내려다보기", from: (64, 58, 46), to: (-6, 14, -34)),
      shot("temple-3", "석등 옆 3/4", from: (-11.5, 19.3, -4.5), to: (0, 26, -16)),
      shot("temple-4", "건너편 산에서 망원", from: (-250, 52, 150), to: (0, 24, -26), lens: .telephoto),
    ]
    return World(
      id: "mountainTemple", name: "산 위 절", shapes: s, shots: shots, start: shots[0].camera,
      ceiling: 150, bounds: WorldBounds(minX: -400, maxX: 400, minZ: -600, maxZ: 400), gridCell: 4,
      fadeDistance: 900)
  }()
}

// MARK: - 골목길

extension World {
  /// 폭 4 m 남짓한 골목. 양옆 건물 높이와 앞면이 조금씩 다르고, 간판·차양·실외기·전봇대가 리듬을 만든다.
  /// 가운데쯤 가로지르는 길(모퉁이)이 있고, 골목 끝은 높은 건물이 막는다.
  public static let alley: World = {
    var s: [WorldShape] = []
    let half = 2.1
    // (z 앞, z 뒤, 높이, 앞면이 물러난 정도)
    let left: [(Double, Double, Double, Double)] = [
      (32, 20, 9, 0), (20, 12, 12.5, 0.3), (12, 4, 7, 0), (4, -17, 10.5, 0.15),
      (-23, -33, 14, 0), (-33, -45, 8, 0.3), (-45, -62, 11, 0),
    ]
    let right: [(Double, Double, Double, Double)] = [
      (32, 22, 7, 0.2), (22, 8, 10, 0), (8, -17, 13, 0.25),
      (-23, -30, 9, 0), (-30, -44, 12.5, 0.2), (-44, -62, 8.5, 0),
    ]
    for (side, rows) in [(-1.0, left), (1.0, right)] {
      for (z0, z1, h, back) in rows {
        let inner = half + back
        let x = side < 0 ? (-(inner + 10))...(-inner) : inner...(inner + 10)
        s.append(block(x: x, z: z1...z0, y: 0...h))
        // 옥상 난간 판: 골목 쪽으로 살짝 내민다.
        let lip = side < 0 ? (-(inner + 10))...(-(inner - 0.35)) : (inner - 0.35)...(inner + 10)
        s.append(block(x: lip, z: (z1 + 0.2)...(z0 - 0.2), y: h...(h + 0.35)))
      }
    }
    // 내민 간판(골목 쪽으로 꽂힌 세로 간판)과 벽에 붙은 가로 간판 자리.
    let hanging: [(Double, Double, Double)] = [
      (-1, 26, 3.4), (1, 17, 4.2), (-1, 9, 3.0), (1, 1, 5.0), (-1, -6, 3.6), (1, -11, 3.2),
      (-1, -28, 4.4), (1, -36, 3.4), (-1, -50, 3.8),
    ]
    for (side, z, y) in hanging {
      let x = side * (half - 0.55)
      s.append(box(1.0, 0.16, 2.3, x, y, z))
    }
    let flat: [(Double, Double, Double)] = [
      (-1, 23, 2.9), (1, 13, 3.0), (-1, -1, 2.8), (1, -8, 3.1), (-1, -40, 3.0), (1, -26, 2.9),
    ]
    for (side, z, y) in flat {
      let x = side * (half - 0.06)
      s.append(box(0.12, 3.6, 0.85, x, y, z))
    }
    // 가게 앞 차양: 벽에서 골목 쪽으로 내려 기운 판.
    for (side, z) in [(-1.0, 14.0), (1.0, 5.0), (-1.0, -11.0), (1.0, -38.0)] {
      s.append(
        WorldShape(
          .plate(width: 3.2, depth: 1.2, thickness: 0.06),
          at: WorldPlacement(side * (half - 0.58), 2.6, z, yaw: side < 0 ? 90 : -90, tilt: -16)))
    }
    // 실외기와 문 앞 계단.
    for (side, z, y) in [(-1.0, 18.0, 3.8), (1.0, 11.0, 6.2), (-1.0, -3.0, 4.5), (1.0, -32.0, 5.0)]
    {
      s.append(box(0.5, 0.85, 0.65, side * (half - 0.25), y, z))
    }
    for (side, z) in [(-1.0, 29.0), (1.0, 19.0), (-1.0, 6.0), (1.0, -3.0), (-1.0, -36.0)] {
      s.append(box(0.5, 1.5, 0.16, side * (half - 0.25), 0, z))
    }
    // 전봇대와 가로대.
    for (side, z) in [(-1.0, 24.0), (1.0, 6.0), (-1.0, -10.0), (1.0, -40.0)] {
      let x = side * (half - 0.3)
      s += [pillar(0.14, 8.4, x, 0, z), box(1.4, 0.12, 0.12, x - side * 0.3, 7.6, z)]
    }
    // 가로지르는 길 양쪽 건물(모퉁이 너머).
    let street: [(ClosedRange<Double>, ClosedRange<Double>, Double)] = [
      ((-26)...(-12.1), (-14)...(-4), 8), ((-44)...(-26), (-15)...(-5), 11.5),
      ((-26)...(-12.1), (-36)...(-25), 13), ((-44)...(-26), (-38)...(-25), 9),
      (12.35...27, (-15)...(-4), 9.5), (27...44, (-14)...(-4), 15),
      (12.1...28, (-36)...(-25), 10), (28...44, (-38)...(-25), 12),
    ]
    for (x, z, h) in street { s.append(block(x: x, z: z, y: 0...h)) }
    // 골목 끝을 막는 높은 건물.
    s.append(block(x: -14...14, z: -78...(-63), y: 0...19))
    s.append(block(x: -8...8, z: -76...(-66), y: 19...25))
    let shots = [
      shot("alley-1", "골목 소실점 정면", eye: (0, 1.6, 27), yaw: 0, pitch: 0),
      shot("alley-2", "모퉁이 3/4", from: (2.6, 1.5, -21.6), to: (-4, 3.2, -15), lens: .wide),
      shot("alley-3", "낮은 시점 올려다보기", from: (0.7, 0.45, 9), to: (-0.3, 8.5, -11), lens: .wide),
      shot("alley-4", "2층에서 내려다보기", from: (-1.2, 7.4, 15.5), to: (0.6, 0, -6)),
    ]
    return World(
      id: "alley", name: "골목길", shapes: s, shots: shots, start: shots[0].camera, ceiling: 40,
      bounds: WorldBounds(minX: -44, maxX: 44, minZ: -62, maxZ: 40), gridCell: 1,
      fadeDistance: 120)
  }()
}

// MARK: - 실내 복도

extension World {
  /// 폭 3 m, 높이 3.2 m, 길이 40 m의 복도. 4 m마다 벽기둥과 천장 보가 서고, 그 사이에 문과 조명 자리가 엇갈린다.
  /// 끝 벽에는 아치 문이 있다.
  public static let corridor: World = {
    var s: [WorldShape] = []
    let (half, height, wall) = (1.5, 3.2, 0.25)
    let (front, back) = (20.0, -20.0)
    s.append(block(x: -(half + wall)...(half + wall), z: back...front, y: height...(height + 0.3)))
    let leftDoors: [Double] = [14, 6, -2, -10]
    let rightDoors: [Double] = [10, 2, -6, -14]
    let doorWidth = 1.0
    let doorHeight = 2.2
    for (side, doors) in [(-1.0, leftDoors), (1.0, rightDoors)] {
      let x = side < 0 ? (-(half + wall))...(-half) : half...(half + wall)
      // 문 사이 벽 조각과 문 위 인방.
      var cuts = doors.sorted(by: >).map { ($0 + doorWidth / 2, $0 - doorWidth / 2) }
      cuts.append((back, back))
      var top = front
      for (open, close) in cuts {
        if top > open { s.append(block(x: x, z: open...top, y: 0...height)) }
        if open != close { s.append(block(x: x, z: close...open, y: doorHeight...height)) }
        top = close
      }
      for z in doors {
        // 문짝은 벽 두께 가운데쯤 들어가 있고, 문틀은 복도 쪽으로 조금 나온다.
        let inner = side * half
        let panelX = side < 0 ? (-(half + 0.17))...(-(half + 0.12)) : (half + 0.12)...(half + 0.17)
        s.append(block(x: panelX, z: (z - 0.5)...(z + 0.5), y: 0...(doorHeight - 0.02)))
        let trim = side < 0 ? (inner - 0.03)...(inner + 0.02) : (inner - 0.02)...(inner + 0.03)
        s.append(block(x: trim, z: (z - 0.62)...(z - 0.5), y: 0...(doorHeight + 0.1)))
        s.append(block(x: trim, z: (z + 0.5)...(z + 0.62), y: 0...(doorHeight + 0.1)))
        s.append(block(x: trim, z: (z - 0.62)...(z + 0.62), y: doorHeight...(doorHeight + 0.12)))
      }
    }
    // 벽기둥과 천장 보: 4 m마다.
    for k in -4...4 {
      let z = Double(k) * 4
      s.append(block(x: -half...(-half + 0.3), z: (z - 0.2)...(z + 0.2), y: 0...height))
      s.append(block(x: (half - 0.3)...half, z: (z - 0.2)...(z + 0.2), y: 0...height))
      s.append(block(x: -half...half, z: (z - 0.2)...(z + 0.2), y: (height - 0.3)...height))
    }
    // 조명 자리: 보 사이 천장에 붙은 낮은 상자.
    for k in -4..<4 {
      let z = Double(k) * 4 + 2
      s.append(block(x: -0.3...0.3, z: (z - 0.7)...(z + 0.7), y: (height - 0.14)...height))
    }
    // 걸레받이: 바닥과 벽이 만나는 선을 또렷하게.
    for side in [-1.0, 1.0] {
      let x = side < 0 ? -half...(-half + 0.03) : (half - 0.03)...half
      var top = front
      for z in (side < 0 ? leftDoors : rightDoors).sorted(by: >) {
        s.append(block(x: x, z: (z + 0.62)...top, y: 0...0.12))
        top = z - 0.62
      }
      s.append(block(x: x, z: back...top, y: 0...0.12))
    }
    // 끝 벽: 가까운 쪽은 막고, 먼 쪽은 아치 문과 그 뒤 문짝.
    s.append(block(x: -(half + wall)...(half + wall), z: front...(front + 0.3), y: 0...height))
    s.append(
      WorldShape(
        .arch(width: 2 * half, height: height, depth: 0.3, opening: 1.6, spring: 1.9),
        at: at(0, 0, back - 0.15)))
    s.append(block(x: -0.85...0.85, z: (back - 0.42)...(back - 0.36), y: 0...2.75))
    s.append(
      block(x: -(half + wall)...(half + wall), z: (back - 0.6)...(back - 0.42), y: 0...height))
    let shots = [
      shot("corridor-1", "복도 끝 소실점", eye: (0, 1.6, 19.2), yaw: 0, pitch: 0),
      shot("corridor-2", "문 옆 낮은 시점", from: (-1.05, 0.55, 7.4), to: (0.9, 1.7, -6), lens: .wide),
      shot("corridor-3", "기둥 사이 3/4", from: (1.1, 1.5, 12.6), to: (-1.5, 1.4, 5.6)),
      shot("corridor-4", "천장 모서리에서 내려다보기", from: (1.15, 2.7, 18.8), to: (-0.4, 0, 7), lens: .wide),
    ]
    return World(
      id: "corridor", name: "실내 복도", shapes: s, shots: shots, start: shots[0].camera,
      ceiling: height - 0.2,
      bounds: WorldBounds(minX: -half, maxX: half, minZ: back, maxZ: front), gridCell: 1,
      fadeDistance: 45)
  }()
}

// MARK: - 광장과 높은 건물

extension World {
  /// 70 m 남짓한 광장 가운데 분수, 둘레의 가로등·의자. 북쪽에 120 m 탑, 동북에 둥근 탑, 서쪽 열주 건물,
  /// 동쪽 층층 건물, 남쪽 큰 아치 문. 멀리 탑들이 원경을 만든다.
  public static let plaza: World = {
    var s: [WorldShape] = []
    // 분수: 낮은 수반, 기둥, 위 그릇.
    s += [
      cone(6.5, 6.5, 0.6, 0, 0, 0, sides: 36), cone(5.6, 5.6, 0.12, 0, 0.6, 0, sides: 36),
      pillar(0.6, 2.4, 0, 0.72, 0), cone(0.5, 2.1, 0.55, 0, 3.1, 0, sides: 24),
    ]
    // 가로등과 의자.
    for k in 0..<8 {
      let a = Double(k) * .pi / 4 + .pi / 8
      let (x, z) = (cos(a) * 15, sin(a) * 15)
      s += [pillar(0.1, 4.4, x, 0, z), box(0.42, 0.42, 0.62, x, 4.4, z)]
      let b = Double(k) * .pi / 4
      s.append(box(2.0, 0.55, 0.45, cos(b) * 10, 0, sin(b) * 10, yaw: -b * 180 / .pi + 90))
    }
    // 북쪽 탑: 받침 건물, 몸통, 꼭대기 단, 첨탑.
    s += [
      block(x: -32...12, z: -74...(-50), y: 0...10), block(x: -21...1, z: -73...(-51), y: 10...120),
      block(x: -18...(-2), z: -70...(-54), y: 120...132), pillar(0.45, 26, -10, 132, -62),
    ]
    // 층 띠: 높은 벽에 원근이 읽히게 몇 층마다 살짝 내민 띠를 두른다.
    for y in stride(from: 22.0, through: 110, by: 12) {
      s.append(block(x: -21.4...1.4, z: -73.4...(-50.6), y: y...(y + 0.6)))
    }
    for y in stride(from: 8.0, through: 40, by: 8) {
      s.append(block(x: -70.4...(-47.6), z: -32.4...32.4, y: y...(y + 0.5)))
    }
    for (y, x, z) in [
      (10.0, 43.6...74.4, -10.4...30.4), (20, 43.6...74.4, -10.4...30.4),
      (40, 49.6...72.4, -5.4...25.4), (64, 55.6...70.4, -0.4...20.4),
    ] as [(Double, ClosedRange<Double>, ClosedRange<Double>)] {
      s.append(block(x: x, z: z, y: y...(y + 0.5)))
    }
    // 동북 둥근 탑.
    s += [pillar(12, 92, 42, 0, -48), cone(12, 4.5, 10, 42, 92, -48, sides: 36)]
    // 서쪽 열주 건물.
    s.append(block(x: -70...(-48), z: -32...32, y: 0...44))
    for k in 0..<9 { s.append(pillar(0.62, 8, -45.5, 0, -24 + Double(k) * 6)) }
    s.append(block(x: -48...(-43.5), z: -30...30, y: 8...9.2))
    // 동쪽 층층 건물.
    s += [
      block(x: 44...74, z: -10...30, y: 0...30), block(x: 50...72, z: -5...25, y: 30...54),
      block(x: 56...70, z: 0...20, y: 54...72),
    ]
    // 남쪽: 큰 아치 문과 양옆 건물.
    s.append(
      WorldShape(
        .arch(width: 18, height: 15, depth: 4, opening: 8, spring: 6.5), at: at(0, 0, 44)))
    s += [block(x: -40...(-9), z: 40...58, y: 0...16), block(x: 9...40, z: 40...58, y: 0...22)]
    // 멀리 선 탑들.
    let far: [(ClosedRange<Double>, ClosedRange<Double>, Double)] = [
      ((-140)...(-110), (-180)...(-150), 150), (76...102, (-215)...(-189), 180),
      ((-62)...(-22), (-290)...(-250), 100), (150...180, (-140)...(-110), 90),
      ((-200)...(-170), (-60)...(-30), 70), (190...230, 40...80, 60),
    ]
    for (x, z, h) in far { s.append(block(x: x, z: z, y: 0...h)) }
    let shots = [
      shot("plaza-1", "건물 발치에서 올려다보기", from: (16, 1.5, -36), to: (1, 30, -51), lens: .wide),
      shot("plaza-2", "높은 곳에서 부감", from: (38, 42, 40), to: (-6, 4, -14)),
      shot("plaza-3", "광장 가운데 2점 투시", from: (-21, 1.6, 26), to: (14, 1.6, -9), pitch: 4),
      shot("plaza-4", "아치 너머 망원", from: (2, 8, 175), to: (0, 14, -20), lens: .telephoto),
    ]
    return World(
      id: "plaza", name: "광장과 높은 건물", shapes: s, shots: shots, start: shots[2].camera,
      ceiling: 200, bounds: WorldBounds(minX: -300, maxX: 300, minZ: -300, maxZ: 300), gridCell: 4,
      fadeDistance: 600)
  }()
}

// MARK: - 숲길

extension World {
  /// 구불어진 흙길 둘레로 침엽수·활엽수가 서고, 낮은 언덕과 바위, 길을 가로지른 쓰러진 나무가 있다.
  public static let forestPath: World = {
    func pathX(_ z: Double) -> Double { 6 * sin(z / 17) + 1.8 * sin(z / 6.5) }
    var s: [WorldShape] = []
    // 길: 가운데 선을 따라 폭 2.6 m 띠.
    let zs = stride(from: 46.0, through: -96.0, by: -2.0).map { $0 }
    let leftEdge = zs.map { P2(pathX($0) - 1.3, $0) }
    let rightEdge = zs.reversed().map { P2(pathX($0) + 1.3, $0) }
    s.append(WorldShape(.patch(outline: leftEdge + rightEdge, thickness: 0.03), at: at(0, 0, 0)))
    // 낮은 언덕(납작한 바위)과 길가 바위.
    let hills: [(Double, Double, Double, Double, Double, UInt64)] = [
      (40, 6, 34, -32, -30, 31), (46, 5, 40, 36, -52, 32), (34, 4, 30, -26, 22, 33),
      (60, 9, 50, 10, -120, 34),
    ]
    for h in hills { s.append(rock(h.0, h.1, h.2, h.3, 0, h.4, seed: h.5)) }
    // (폭, z, 높이)
    let boulders: [(Double, Double, Double)] = [
      (2.4, 30, 1.6), (1.6, 12, 1.1), (2.0, -6, 1.4), (1.4, -18, 0.9),
      (2.6, -44, 1.8), (1.8, -58, 1.2), (1.2, 4, 0.8), (2.2, -72, 1.5),
    ]
    for (i, b) in boulders.enumerated() {
      let side = i % 2 == 0 ? 1.0 : -1.0
      s.append(rock(b.0, b.2, b.0 * 0.8, pathX(b.1) + side * 2.6, 0, b.1, seed: 41 + UInt64(i)))
    }
    // 길을 가로지른 쓰러진 나무.
    s.append(
      WorldShape(
        .pillar(radius: 0.32, height: 8),
        at: WorldPlacement(pathX(-36) - 4.2, 0.3, -33.5, yaw: 118, tilt: -90)))
    // 나무: 길에서 비켜 서게 흩는다. 추천 구도의 눈 자리 둘레도 비운다.
    let keepClear: [(Double, Double)] = [
      (pathX(36), 36), (pathX(-12) + 9.5, -12), (pathX(-46) + 0.6, -46), (-22, -28),
    ]
    // 올려다보는 구도의 주인공 나무 두 그루.
    let heroes = [(pathX(-54) - 3.6, -54.0), (pathX(-50) + 4.5, -51.0)]
    s += conifer(heroes[0].0, heroes[0].1, size: 1.7)
    s += broadleaf(heroes[1].0, heroes[1].1, size: 1.5, seed: 77)
    // (눈 x, 눈 z, 바라보는 곳 x, z) — 나무를 심지 않을 길목.
    let sightLines: [(Double, Double, Double, Double)] = [
      (pathX(-12) + 9.5, -12, pathX(-24), -24), (-22, -28, pathX(-40), -40),
    ]
    var rng = SplitMix64(2024)
    var placed: [(Double, Double)] = heroes
    var attempts = 0
    while placed.count < 78, attempts < 4000 {
      attempts += 1
      let z = rng.range(-95, 48)
      let x = rng.range(-48, 48)
      let gap = abs(x - pathX(z))
      guard gap > 3.6, gap < 34 else { continue }
      guard keepClear.allSatisfy({ hypot($0.0 - x, $0.1 - z) > 4.5 }) else { continue }
      // 언덕 한가운데에 서면 줄기가 묻혀 보여서 언덕 가장자리 밖에만 심는다.
      let onHill = hills.contains { h in
        let (u, v) = ((x - h.3) / (h.0 / 2), (z - h.4) / (h.2 / 2))
        return u * u + v * v < 0.55
      }
      guard !onHill else { continue }
      // 추천 구도가 바라보는 길목은 비워 둔다(눈 앞을 줄기가 막지 않게).
      let blocksView = sightLines.contains { line in
        let (ax, az, bx, bz) = (line.0, line.1, line.2, line.3)
        let (dx, dz) = (bx - ax, bz - az)
        let t = clampValue(((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz), 0...1)
        return hypot(ax + dx * t - x, az + dz * t - z) < 2.8
      }
      guard !blocksView else { continue }
      guard placed.allSatisfy({ hypot($0.0 - x, $0.1 - z) > 4.2 }) else { continue }
      placed.append((x, z))
      let size = rng.range(0.8, 1.3)
      if rng.unit() < 0.6 {
        s += conifer(x, z, size: size)
      } else {
        s += broadleaf(x, z, size: size, seed: rng.next())
      }
    }
    let shots = [
      shot(
        "forest-1", "길을 따라 걷는 눈높이", from: (pathX(36), 1.6, 36), to: (pathX(12), 1.4, 12)),
      shot(
        "forest-2", "나무 사이로 보기", from: (pathX(-12) + 9.5, 1.5, -12),
        to: (pathX(-30), 1.2, -30)),
      shot(
        "forest-3", "낮은 시점에서 올려다본 나무", from: (pathX(-46) + 0.6, 0.4, -46),
        to: (heroes[0].0, 7, heroes[0].1), lens: .wide),
      shot("forest-4", "언덕 위에서 길 내려다보기", from: (-22, 7.8, -28), to: (pathX(-48), 0, -48)),
    ]
    return World(
      id: "forestPath", name: "숲길", shapes: s, shots: shots, start: shots[0].camera, ceiling: 40,
      bounds: WorldBounds(minX: -60, maxX: 60, minZ: -100, maxZ: 60), gridCell: 2,
      fadeDistance: 150)
  }()
}

// MARK: - 해안 절벽

extension World {
  /// 높이 38 m의 땅이 북쪽 바다로 끊어진다. 절벽 앞면에 큰 바위가 들쭉날쭉 붙고, 바다에 바위 기둥이 선다.
  /// 바다는 y = 0 평면(격자가 물결 칸이 된다)이고, 멀리 곶이 수평선 한쪽을 막는다.
  public static let coastCliff: World = {
    var s: [WorldShape] = []
    s.append(slab(260, 140, 38, inset: 5, -30, 0, 70, insetZ: 5))
    // 절벽 앞면의 큰 바위.
    var rng = SplitMix64(77)
    var x = -150.0
    var seed: UInt64 = 100
    while x < 95 {
      let w = rng.range(22, 34)
      let h = rng.range(28, 40)
      s.append(
        rock(w, h, rng.range(18, 26), x + w / 2, 0, rng.range(-7, -1), seed: seed, peak: 0.25))
      x += w * rng.range(0.7, 0.9)
      seed += 1
    }
    // 동쪽 끝도 바위로 감싼다.
    for (z, sd) in [(20.0, 140), (48, 141), (78, 142), (110, 143)] as [(Double, UInt64)] {
      s.append(rock(26, rng.range(30, 38), 30, 100, 0, z, seed: sd, peak: 0.2))
    }
    // 바다의 바위 기둥과 절벽 밑 바위.
    s += [
      rock(12, 42, 10, -34, 0, -40, seed: 201, peak: 0.45),
      rock(8, 26, 7, -14, 0, -56, seed: 202, peak: 0.5),
      rock(15, 18, 12, 22, 0, -38, seed: 203, peak: 0.3),
      rock(5, 9, 5, -60, 0, -30, seed: 204, peak: 0.4),
    ]
    let base: [(Double, Double, Double)] = [
      (4, 2.5, -14), (14, 4, -18), (24, 1.8, -12), (-8, 3.2, -15), (-24, 2.2, -19),
      (36, 3.6, -16), (-36, 2.8, -13), (6, 1.4, -24),
    ]
    for (i, b) in base.enumerated() {
      s.append(rock(b.1 * 1.4, b.1, b.1 * 1.2, b.0, 0, b.2, seed: 300 + UInt64(i)))
    }
    // 절벽 위 울타리 말뚝: 사람 크기를 가늠하게.
    for k in 0..<7 { s.append(pillar(0.08, 1.15, 4 + Double(k) * 3, 38, 7)) }
    // 멀리 곶.
    s += [
      rock(320, 80, 200, 430, 0, -320, seed: 401, peak: 0.35),
      rock(420, 110, 260, -640, 0, -520, seed: 402, peak: 0.4),
    ]
    let shots = [
      shot("coast-1", "절벽 끝에서 수평선", eye: (-34, 39.6, 6.6), yaw: -38, pitch: -14, lens: .wide),
      shot("coast-2", "바다에서 절벽 올려다보기", from: (-34, 1.2, -96), to: (-22, 20, 0), lens: .wide),
      shot("coast-3", "바위 사이 낮은 시점", from: (30, 0.6, -21), to: (-30, 6, -8), lens: .wide),
      shot("coast-4", "해안선을 따라 망원", from: (190, 22, -130), to: (-40, 18, -12), lens: .telephoto),
    ]
    return World(
      id: "coastCliff", name: "해안 절벽", shapes: s, shots: shots, start: shots[0].camera,
      ceiling: 120, bounds: WorldBounds(minX: -400, maxX: 400, minZ: -400, maxZ: 200),
      gridCell: 10, fadeDistance: 900)
  }()
}
