// docs/spec.md 「캔버스」 version 1의 고정값. 게임 프로젝트와의 약속이므로 명세를 먼저 고친다.

export const FORMAT_VERSION = 1

export const CANVAS_WIDTH = 6000
export const CANVAS_HEIGHT = 2400
export const LABEL_GUTTER = 240
export const PANEL_WIDTH = 1920

export const HEAD_TOP_Y = 120
export const SOLE_Y = 2280
export const FIGURE_HEIGHT = SOLE_Y - HEAD_TOP_Y

export const ARM_ANGLE_DEG = 30

export type View = 'front' | 'side' | 'back'

export interface Panel {
  view: View
  label: string
  left: number
  centerX: number
}

export const PANELS: readonly Panel[] = [
  { view: 'front', label: '정면', left: 240, centerX: 1200 },
  { view: 'side', label: '옆', left: 2160, centerX: 3120 },
  { view: 'back', label: '뒤', left: 4080, centerX: 5040 },
]

export const HEADS_MIN = 5
export const HEADS_MAX = 9
export const HEADS_STEP = 0.5
export const HEADS_DEFAULT = 7

export const HEADS_OPTIONS: readonly number[] = Array.from(
  { length: (HEADS_MAX - HEADS_MIN) / HEADS_STEP + 1 },
  (_, i) => HEADS_MIN + i * HEADS_STEP,
)

export function headPx(heads: number): number {
  return FIGURE_HEIGHT / heads
}

export function heightToY(height: number, heads: number): number {
  return SOLE_Y - height * headPx(heads)
}
