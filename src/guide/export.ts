import { CANVAS_HEIGHT, CANVAS_WIDTH } from './format.ts'
import { drawGuide } from './draw.ts'
import { formatHeight } from './proportions.ts'

export function guideFileName(heads: number): string {
  return `guide-${formatHeight(heads)}heads.png`
}

export async function renderGuidePng(heads: number): Promise<File> {
  const canvas = document.createElement('canvas')
  canvas.width = CANVAS_WIDTH
  canvas.height = CANVAS_HEIGHT
  try {
    const ctx = canvas.getContext('2d')
    if (!ctx) throw new Error('캔버스를 만들 수 없습니다')
    drawGuide(ctx, heads)
    const blob = await new Promise<Blob | null>((resolve) =>
      canvas.toBlob(resolve, 'image/png'),
    )
    if (!blob) throw new Error('PNG를 만들 수 없습니다')
    return new File([blob], guideFileName(heads), { type: 'image/png' })
  } finally {
    // iPad Safari는 큰 캔버스 메모리를 늦게 돌려줘서, 여러 번 만들면 한도에 걸린다.
    canvas.width = 0
    canvas.height = 0
  }
}

export type SaveMethod = 'share' | 'download'

export function saveMethod(file: File): SaveMethod {
  return typeof navigator.canShare === 'function' &&
    navigator.canShare({ files: [file] })
    ? 'share'
    : 'download'
}

/**
 * 탭 이벤트 안에서 기다림 없이 불러야 한다 — Safari는 사용자 동작 직후가 아니면 공유 시트를 막는다.
 * 그래서 파일은 미리 만들어 두고 넘겨받는다.
 */
export async function saveFile(
  file: File,
): Promise<'shared' | 'downloaded' | 'cancelled'> {
  if (saveMethod(file) === 'share') {
    try {
      await navigator.share({ files: [file] })
      return 'shared'
    } catch (e) {
      if (e instanceof DOMException && e.name === 'AbortError')
        return 'cancelled'
      throw e
    }
  }
  const url = URL.createObjectURL(file)
  const a = document.createElement('a')
  a.href = url
  a.download = file.name
  document.body.append(a)
  a.click()
  a.remove()
  setTimeout(() => URL.revokeObjectURL(url), 60_000)
  return 'downloaded'
}
