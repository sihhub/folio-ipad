import { useEffect, useState } from 'react'
import GuidePreview from './GuidePreview.tsx'
import { HEADS_DEFAULT, HEADS_OPTIONS } from './guide/format.ts'
import { renderGuidePng, saveFile, saveMethod } from './guide/export.ts'
import { formatHeight } from './guide/proportions.ts'

type Prepared = { heads: number; file: File } | { heads: number; error: string }

export default function App() {
  const [heads, setHeads] = useState(HEADS_DEFAULT)
  const [prepared, setPrepared] = useState<Prepared | null>(null)
  const [message, setMessage] = useState('')

  // 공유 시트는 탭 직후에만 열리므로 PNG를 미리 만들어 둔다.
  useEffect(() => {
    let current = true
    const timer = setTimeout(() => {
      renderGuidePng(heads).then(
        (file) => current && setPrepared({ heads, file }),
        (e: unknown) => current && setPrepared({ heads, error: String(e) }),
      )
    }, 200)
    return () => {
      current = false
      clearTimeout(timer)
    }
  }, [heads])

  const ready = prepared?.heads === heads ? prepared : null
  const file = ready && 'file' in ready ? ready.file : null

  const onExport = () => {
    if (!file) return
    setMessage('')
    saveFile(file).then(
      (result) => {
        if (result === 'downloaded')
          setMessage(`${file.name}을 다운로드했습니다`)
      },
      (e: unknown) => setMessage(`저장하지 못했습니다: ${String(e)}`),
    )
  }

  return (
    <div className="app">
      <header className="app-header">
        <h1>기초선 가이드</h1>
      </header>
      <div className="toolbar">
        <div className="heads" role="group" aria-label="등신">
          {HEADS_OPTIONS.map((h) => (
            <button
              key={h}
              type="button"
              aria-pressed={h === heads}
              onClick={() => {
                setHeads(h)
                setMessage('')
              }}
            >
              {formatHeight(h)}
            </button>
          ))}
          <span className="heads-unit">등신</span>
        </div>
        <div className="export">
          <button
            type="button"
            className="primary"
            disabled={!file}
            onClick={onExport}
          >
            {file ? 'PNG 내보내기' : '준비 중…'}
          </button>
          <p className="hint" role="status">
            {ready && 'error' in ready
              ? `PNG를 만들지 못했습니다: ${ready.error}`
              : message ||
                (file &&
                  (saveMethod(file) === 'share'
                    ? '공유 시트로 저장합니다'
                    : '다운로드로 저장합니다 (공유 시트는 HTTPS에서만 열립니다)'))}
          </p>
        </div>
      </div>
      <main className="stage">
        <div className="frame">
          <GuidePreview heads={heads} />
        </div>
      </main>
    </div>
  )
}
