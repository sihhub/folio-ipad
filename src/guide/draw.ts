import {
  CANVAS_HEIGHT,
  CANVAS_WIDTH,
  HEAD_TOP_Y,
  LABEL_GUTTER,
  PANELS,
  SOLE_Y,
  headPx,
  heightToY,
  type Panel,
} from './format.ts'
import {
  defaultLines,
  formatHeight,
  labeledLines,
  type HeightLines,
} from './proportions.ts'
import { silhouette, type Pt, type Shape } from './silhouette.ts'

const LINE = '#2f5d8a'
const GUIDE = 'rgba(47, 93, 138, 0.55)'
const PANEL_LINE = 'rgba(47, 93, 138, 0.22)'
const FIGURE_FILL = 'rgba(150, 140, 125, 0.16)'
const FIGURE_LINE = 'rgba(105, 95, 85, 0.7)'
const FONT = '-apple-system, "Apple SD Gothic Neo", system-ui, sans-serif'

// 배경은 칠하지 않는다 — 그리기 앱에서 레이어로 얹는 투명 PNG여야 한다.
export function drawGuide(ctx: CanvasRenderingContext2D, heads: number): void {
  const lines = defaultLines(heads)
  for (const panel of PANELS) drawFigure(ctx, panel, lines)
  drawPanelFrames(ctx)
  drawHeightLines(ctx, lines)
}

function drawPanelFrames(ctx: CanvasRenderingContext2D) {
  ctx.save()
  ctx.strokeStyle = PANEL_LINE
  ctx.lineWidth = 2
  for (const p of PANELS) {
    ctx.setLineDash([])
    vertical(ctx, p.left, 0, CANVAS_HEIGHT)
    ctx.setLineDash([12, 12])
    vertical(ctx, p.centerX, HEAD_TOP_Y, SOLE_Y)
  }
  ctx.setLineDash([])
  ctx.fillStyle = LINE
  ctx.font = `600 40px ${FONT}`
  ctx.textBaseline = 'alphabetic'
  for (const p of PANELS) ctx.fillText(p.label, p.left + 24, 70)
  ctx.restore()
}

function drawHeightLines(ctx: CanvasRenderingContext2D, lines: HeightLines) {
  ctx.save()
  ctx.textBaseline = 'alphabetic'
  for (const line of labeledLines(lines)) {
    const y = heightToY(line.height, lines.heads)
    const guide = line.kind === 'guide'
    ctx.strokeStyle = guide ? GUIDE : LINE
    ctx.lineWidth = line.kind === 'edge' ? 6 : guide ? 3 : 4
    ctx.setLineDash(guide ? [20, 14] : [])
    ctx.beginPath()
    ctx.moveTo(0, y)
    ctx.lineTo(CANVAS_WIDTH, y)
    ctx.stroke()
    ctx.fillStyle = guide ? GUIDE : LINE
    ctx.font = `${guide ? 400 : 600} 32px ${FONT}`
    ctx.fillText(
      `${line.name} ${formatHeight(line.height)}`,
      16,
      y - 10,
      LABEL_GUTTER - 24,
    )
  }
  ctx.restore()
}

function drawFigure(
  ctx: CanvasRenderingContext2D,
  panel: Panel,
  lines: HeightLines,
) {
  const unit = headPx(lines.heads)
  const toPx = ([x, y]: Pt): Pt => [
    panel.centerX + x * unit,
    heightToY(y, lines.heads),
  ]
  const shapes = silhouette(panel.view, lines)

  const fill = new Path2D()
  for (const s of shapes) addShape(fill, s, toPx)

  const head = shapes.find((s) => s.kind === 'ellipse')
  const headPath = new Path2D()
  if (head) addShape(headPath, head, toPx)
  const body = new Path2D()
  for (const s of shapes) if (s.kind === 'polygon') addShape(body, s, toPx)

  ctx.save()
  ctx.fillStyle = FIGURE_FILL
  // 겹친 도형을 한 번에 칠해야 반투명 색이 겹친 곳에서 진해지지 않는다(감는 방향을 맞춰 둠).
  ctx.fill(fill, 'nonzero')
  ctx.strokeStyle = FIGURE_LINE
  ctx.lineWidth = 4
  ctx.lineJoin = 'round'
  ctx.stroke(headPath)
  // 목 윗부분 윤곽이 얼굴 안에 보이지 않게 머리 안쪽을 가린 채 몸 윤곽을 긋는다.
  const outsideHead = new Path2D()
  outsideHead.rect(0, 0, CANVAS_WIDTH, CANVAS_HEIGHT)
  outsideHead.addPath(headPath)
  ctx.clip(outsideHead, 'evenodd')
  ctx.stroke(body)
  ctx.restore()
}

function addShape(path: Path2D, shape: Shape, toPx: (p: Pt) => Pt) {
  if (shape.kind === 'ellipse') {
    const [cx, cy] = toPx([shape.cx, shape.cy])
    const [ex] = toPx([shape.cx + shape.rx, shape.cy])
    const [, ey] = toPx([shape.cx, shape.cy + shape.ry])
    path.moveTo(cx + (ex - cx), cy)
    path.ellipse(
      cx,
      cy,
      Math.abs(ex - cx),
      Math.abs(ey - cy),
      0,
      0,
      Math.PI * 2,
    )
    path.closePath()
    return
  }
  smoothClosed(path, clockwise(shape.points.map(toPx)))
}

/** 화면 좌표(y 아래로)에서 시계 방향 — ellipse()의 기본 방향과 맞춘다. */
function clockwise(points: Pt[]): Pt[] {
  let area = 0
  for (let i = 0; i < points.length; i++) {
    const [x1, y1] = points[i]
    const [x2, y2] = points[(i + 1) % points.length]
    area += x1 * y2 - x2 * y1
  }
  return area >= 0 ? points : points.toReversed()
}

/** 점 사이 중점을 지나는 2차 곡선 — 점들의 볼록 껍질을 벗어나지 않아 발바닥 0을 넘지 않는다. */
function smoothClosed(path: Path2D, points: Pt[]) {
  const n = points.length
  const mid = (a: Pt, b: Pt): Pt => [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2]
  const start = mid(points[n - 1], points[0])
  path.moveTo(start[0], start[1])
  for (let i = 0; i < n; i++) {
    const p = points[i]
    const m = mid(p, points[(i + 1) % n])
    path.quadraticCurveTo(p[0], p[1], m[0], m[1])
  }
  path.closePath()
}

function vertical(
  ctx: CanvasRenderingContext2D,
  x: number,
  y0: number,
  y1: number,
) {
  ctx.beginPath()
  ctx.moveTo(x, y0)
  ctx.lineTo(x, y1)
  ctx.stroke()
}
