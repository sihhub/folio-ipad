import { ARM_ANGLE_DEG, type View } from './format.ts'
import { guideLines, type HeightLines } from './proportions.ts'

export type Pt = readonly [xFromCenter: number, height: number]

export type Shape =
  | { kind: 'ellipse'; cx: number; cy: number; rx: number; ry: number }
  | { kind: 'polygon'; points: Pt[] }

// 키에 대한 팔 마디 길이 비율 — 사람 평균에 가깝게 잡은 그리기 보조값.
const UPPER_ARM = 0.186
const FOREARM = 0.146
const HAND = 0.108

export interface ArmLine {
  shoulder: Pt
  wrist: Pt
}

export function armLine(view: View, lines: HeightLines): ArmLine {
  const rad = (ARM_ANGLE_DEG * Math.PI) / 180
  const reach = (UPPER_ARM + FOREARM) * lines.heads
  // 옆에서 보면 팔은 정면 평면 안에서 벌어지므로 세로로 줄어든 길이만 보인다.
  const shoulder: Pt =
    view === 'side' ? [0.04, lines.shoulder] : [0.75, lines.shoulder]
  const dx = view === 'side' ? 0 : Math.sin(rad) * reach
  const dy = Math.cos(rad) * reach
  return { shoulder, wrist: [shoulder[0] + dx, shoulder[1] - dy] }
}

function arm(view: View, lines: HeightLines, mirror: boolean): Pt[] {
  const rad = (ARM_ANGLE_DEG * Math.PI) / 180
  const h = lines.heads
  const { shoulder } = armLine(view, lines)
  const along: Pt =
    view === 'side' ? [0, -Math.cos(rad)] : [Math.sin(rad), -Math.cos(rad)]
  const across: Pt = [-along[1], along[0]]
  const upper = UPPER_ARM * h
  const wrist = (UPPER_ARM + FOREARM) * h
  const stations: [along: number, halfWidth: number][] = [
    [-0.1, 0.17],
    [upper, 0.12],
    [wrist, 0.085],
    [wrist + HAND * h * 0.4, 0.12],
    [wrist + HAND * h, 0.03],
  ]
  const at = (t: number, w: number): Pt => [
    shoulder[0] + along[0] * t + across[0] * w,
    shoulder[1] + along[1] * t + across[1] * w,
  ]
  const points = [
    ...stations.map(([t, w]) => at(t, w)),
    ...stations.toReversed().map(([t, w]) => at(t, -w)),
  ]
  return mirror ? points.map(([x, y]) => [-x, y] as const) : points
}

function mirrored(rightHalf: Pt[], middle: Pt): Pt[] {
  return [
    ...rightHalf,
    middle,
    ...rightHalf.toReversed().map(([x, y]) => [-x, y] as const),
  ]
}

function frontBody(lines: HeightLines): Pt[] {
  const { heads, chin: c, shoulder: s, crotch: cr, knee: k } = lines
  const { chest, waist } = guideLines(lines)
  const ankle = heads * 0.04
  return mirrored(
    [
      [0.16, c + 0.04],
      [0.18, s + 0.22],
      [0.7, s + 0.12],
      [0.93, s - 0.02],
      [0.85, s - (s - chest) * 0.5],
      [0.72, chest],
      [0.58, waist],
      [0.75, cr + 0.15],
      [0.68, cr - 0.5],
      [0.5, k],
      [0.5, k * 0.65],
      [0.36, ankle],
      [0.42, 0],
      [0.14, 0],
      [0.17, ankle],
      [0.2, k * 0.65],
      [0.17, k],
      [0.1, cr - 0.5],
    ],
    [0, cr],
  )
}

function sideBody(lines: HeightLines): Pt[] {
  const { heads, chin: c, shoulder: s, crotch: cr, knee: k } = lines
  const { chest, waist } = guideLines(lines)
  const ankle = heads * 0.04
  const heel = 0.24
  const toe = heel - heads * 0.15
  return [
    [-0.12, c + 0.05],
    [-0.14, s + 0.12],
    [-0.42, chest + 0.15],
    [-0.5, chest],
    [-0.38, waist],
    [-0.44, cr + 0.3],
    [-0.32, cr],
    [-0.36, cr - 0.6],
    [-0.26, k],
    [-0.2, k * 0.5],
    [-0.14, ankle],
    [toe + 0.25, ankle * 0.45],
    [toe, 0.04],
    [toe + 0.05, 0],
    [heel - 0.04, 0],
    [heel + 0.02, 0.08],
    [0.12, ankle + 0.15],
    [0.3, k * 0.7],
    [0.2, k],
    [0.3, cr - 0.6],
    [0.4, cr - 0.15],
    [0.5, cr + 0.15],
    [0.3, waist],
    [0.42, chest + 0.1],
    [0.42, s - 0.1],
    [0.22, s + 0.3],
    [0.18, c + 0.2],
  ]
}

// 명세의 맨몸 기준대로 머리 끝·발바닥에 정확히 닿아야 실루엣과 높이선이 같은 뜻이 된다.
export function silhouette(view: View, lines: HeightLines): Shape[] {
  const h = lines.heads
  if (view === 'side') {
    return [
      { kind: 'ellipse', cx: 0.06, cy: h - 0.5, rx: 0.46, ry: 0.5 },
      { kind: 'polygon', points: sideBody(lines) },
      { kind: 'polygon', points: arm('side', lines, false) },
    ]
  }
  return [
    { kind: 'ellipse', cx: 0, cy: h - 0.5, rx: 0.4, ry: 0.5 },
    { kind: 'polygon', points: frontBody(lines) },
    { kind: 'polygon', points: arm(view, lines, false) },
    { kind: 'polygon', points: arm(view, lines, true) },
  ]
}

export interface Bounds {
  minX: number
  maxX: number
  minY: number
  maxY: number
}

export function shapeBounds(shapes: Shape[]): Bounds {
  const b = { minX: Infinity, maxX: -Infinity, minY: Infinity, maxY: -Infinity }
  for (const s of shapes) {
    const pts: Pt[] =
      s.kind === 'ellipse'
        ? [
            [s.cx - s.rx, s.cy - s.ry],
            [s.cx + s.rx, s.cy + s.ry],
          ]
        : s.points
    for (const [x, y] of pts) {
      b.minX = Math.min(b.minX, x)
      b.maxX = Math.max(b.maxX, x)
      b.minY = Math.min(b.minY, y)
      b.maxY = Math.max(b.maxY, y)
    }
  }
  return b
}
