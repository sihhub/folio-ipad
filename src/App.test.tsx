import { renderToStaticMarkup } from 'react-dom/server'
import { describe, expect, it } from 'vitest'
import App from './App.tsx'

describe('App', () => {
  it('앱 이름, 등신 버튼 9개, 캔버스 한 장을 그린다', () => {
    const html = renderToStaticMarkup(<App />)
    expect(html).toContain('기초선 가이드')
    expect(html.match(/aria-pressed/g)).toHaveLength(9)
    expect(html).toContain('aria-pressed="true">7<')
    expect(html.match(/<canvas/g)).toHaveLength(1)
  })
})
