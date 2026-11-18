export interface HeightLines {
  heads: number
  chin: number
  shoulder: number
  crotch: number
  knee: number
}

// HeightLines와 나눠 둔다 — 가슴·허리는 그리기 보조선이라 proportions.json의 비교 대상이 아니다.
export interface GuideLines {
  chest: number
  waist: number
}

export function defaultLines(heads: number): HeightLines {
  const chin = heads - 1
  return {
    heads,
    chin,
    shoulder: chin - 0.4,
    crotch: heads / 2,
    knee: heads / 4,
  }
}

export function guideLines(lines: HeightLines): GuideLines {
  const torso = lines.shoulder - lines.crotch
  return {
    chest: lines.shoulder - torso * 0.3,
    waist: lines.shoulder - torso * 0.65,
  }
}

export interface LabeledLine {
  name: string
  height: number
  kind: 'edge' | 'joint' | 'guide'
}

export function labeledLines(lines: HeightLines): LabeledLine[] {
  const guide = guideLines(lines)
  return [
    { name: '머리 끝', height: lines.heads, kind: 'edge' },
    { name: '턱', height: lines.chin, kind: 'joint' },
    { name: '어깨', height: lines.shoulder, kind: 'joint' },
    { name: '가슴', height: guide.chest, kind: 'guide' },
    { name: '허리', height: guide.waist, kind: 'guide' },
    { name: '가랑이', height: lines.crotch, kind: 'joint' },
    { name: '무릎', height: lines.knee, kind: 'joint' },
    { name: '발바닥', height: 0, kind: 'edge' },
  ]
}

export function formatHeight(value: number): string {
  return String(Number(value.toFixed(3)))
}
