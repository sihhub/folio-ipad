import { useEffect, useRef } from 'react'
import { drawGuide } from './guide/draw.ts'
import { CANVAS_WIDTH } from './guide/format.ts'

export default function GuidePreview({ heads }: { heads: number }) {
  const ref = useRef<HTMLCanvasElement>(null)

  useEffect(() => {
    const canvas = ref.current
    if (!canvas) return
    // 화면에 보이는 크기만큼만 그린다 — 6000 px 원본을 그대로 띄우면 iPad 메모리를 크게 쓴다.
    const draw = () => {
      const dpr = window.devicePixelRatio || 1
      const width = Math.round(canvas.clientWidth * dpr)
      const height = Math.round(canvas.clientHeight * dpr)
      if (width === 0 || height === 0) return
      canvas.width = width
      canvas.height = height
      const ctx = canvas.getContext('2d')
      if (!ctx) return
      const scale = width / CANVAS_WIDTH
      ctx.setTransform(scale, 0, 0, scale, 0, 0)
      drawGuide(ctx, heads)
    }
    draw()
    const observer = new ResizeObserver(draw)
    observer.observe(canvas)
    return () => observer.disconnect()
  }, [heads])

  return <canvas ref={ref} className="canvas" aria-label={`${heads}등신 틀`} />
}
