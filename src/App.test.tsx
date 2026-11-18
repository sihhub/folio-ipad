import { renderToStaticMarkup } from 'react-dom/server'
import { describe, expect, it } from 'vitest'
import App from './App.tsx'

describe('App', () => {
  it('앱 이름과 캔버스 한 장을 그린다', () => {
    const html = renderToStaticMarkup(<App />)
    expect(html).toContain('기초선 가이드')
    expect(html.match(/<canvas/g)).toHaveLength(1)
  })
})
