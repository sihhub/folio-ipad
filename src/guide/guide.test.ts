import { describe, expect, it } from 'vitest'
import {
  ARM_ANGLE_DEG,
  CANVAS_HEIGHT,
  CANVAS_WIDTH,
  HEAD_TOP_Y,
  HEADS_OPTIONS,
  LABEL_GUTTER,
  PANELS,
  PANEL_WIDTH,
  SOLE_Y,
  headPx,
  heightToY,
} from './format.ts'
import { guideFileName } from './export.ts'
import {
  defaultLines,
  formatHeight,
  guideLines,
  labeledLines,
} from './proportions.ts'
import { armLine, shapeBounds, silhouette } from './silhouette.ts'

describe('형식 (명세 「캔버스」 version 1)', () => {
  it('세 칸이 선 이름 칸 뒤로 빈틈없이 이어져 캔버스 끝에 닿는다', () => {
    expect(PANELS.map((p) => p.view)).toEqual(['front', 'side', 'back'])
    PANELS.forEach((p, i) => {
      expect(p.left).toBe(LABEL_GUTTER + i * PANEL_WIDTH)
      expect(p.centerX).toBe(p.left + PANEL_WIDTH / 2)
    })
    expect(LABEL_GUTTER + PANELS.length * PANEL_WIDTH).toBe(CANVAS_WIDTH)
  })

  it('iPad Safari 캔버스 최대 면적 안에 든다', () => {
    expect(CANVAS_WIDTH * CANVAS_HEIGHT).toBeLessThanOrEqual(4096 * 4096)
  })

  it('머리 끝과 발바닥의 y는 등신과 상관없이 고정이다', () => {
    for (const h of HEADS_OPTIONS) {
      expect(heightToY(h, h)).toBeCloseTo(HEAD_TOP_Y)
      expect(heightToY(0, h)).toBe(SOLE_Y)
    }
  })

  it('등신은 5~9를 0.5 단위로 고른다', () => {
    expect(HEADS_OPTIONS).toEqual([5, 5.5, 6, 6.5, 7, 7.5, 8, 8.5, 9])
  })
})

describe('기본 높이선', () => {
  it('7등신은 명세 표의 값과 같다', () => {
    const l = defaultLines(7)
    expect(l.heads).toBe(7)
    expect(l.chin).toBeCloseTo(6)
    expect(l.shoulder).toBeCloseTo(5.6)
    expect(l.crotch).toBeCloseTo(3.5)
    expect(l.knee).toBeCloseTo(1.75)
    const g = guideLines(l)
    expect(g.chest).toBeCloseTo(4.97)
    expect(g.waist).toBeCloseTo(4.235)
  })

  it.each(HEADS_OPTIONS)('%s등신에서도 선이 위에서 아래 순서를 지킨다', (h) => {
    const heights = labeledLines(defaultLines(h)).map((l) => l.height)
    for (let i = 1; i < heights.length; i++) {
      expect(heights[i]).toBeLessThan(heights[i - 1])
    }
  })
})

describe('실루엣', () => {
  const margin = 40

  it.each(HEADS_OPTIONS)(
    '%s등신 실루엣이 머리 끝~발바닥에 정확히 닿고 칸 안에 든다',
    (h) => {
      const lines = defaultLines(h)
      for (const panel of PANELS) {
        const b = shapeBounds(silhouette(panel.view, lines))
        expect(b.maxY).toBeCloseTo(h)
        expect(b.minY).toBe(0)
        const unit = headPx(h)
        expect(panel.centerX + b.minX * unit).toBeGreaterThan(
          panel.left + margin,
        )
        expect(panel.centerX + b.maxX * unit).toBeLessThan(
          panel.left + PANEL_WIDTH - margin,
        )
      }
    },
  )

  it('정면 팔은 어깨 관절에서 몸통 세로선과 명세의 각도로 벌어진다', () => {
    const { shoulder, wrist } = armLine('front', defaultLines(7))
    expect(shoulder[1]).toBeCloseTo(5.6)
    const deg =
      (Math.atan2(wrist[0] - shoulder[0], shoulder[1] - wrist[1]) * 180) /
      Math.PI
    expect(deg).toBeCloseTo(ARM_ANGLE_DEG)
  })
})

describe('내보내기', () => {
  it('파일 이름에 등신이 들어간다', () => {
    expect(guideFileName(7)).toBe('guide-7heads.png')
    expect(guideFileName(7.5)).toBe('guide-7.5heads.png')
  })
})

describe('라벨 값', () => {
  it('명세 표의 값과 같은 자릿수로 보인다', () => {
    const g = guideLines(defaultLines(7))
    expect(formatHeight(g.waist)).toBe('4.235')
    expect(formatHeight(g.chest)).toBe('4.97')
    expect(formatHeight(defaultLines(7.5).knee)).toBe('1.875')
  })
})
