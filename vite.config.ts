import react from '@vitejs/plugin-react'
import { VitePWA } from 'vite-plugin-pwa'
import { defineConfig } from 'vitest/config'

export default defineConfig({
  // iPad에서 같은 와이파이로 열어야 하므로 LAN에 연다.
  // 홈 화면 앱은 주소에 묶이므로, 바뀌는 IP 대신 Bonjour 이름(<맥 이름>.local)도 받는다.
  server: { host: true, allowedHosts: ['.local'] },
  preview: { host: true, allowedHosts: ['.local'] },
  plugins: [
    react(),
    VitePWA({
      registerType: 'autoUpdate',
      manifest: {
        name: '기초선 가이드',
        short_name: '기초선 가이드',
        description: '그림 기초선을 깔아 투명 PNG로 내보내는 도구',
        lang: 'ko',
        start_url: '/',
        scope: '/',
        display: 'standalone',
        background_color: '#f4f1ea',
        theme_color: '#f4f1ea',
        icons: [
          { src: 'icons/icon-192.png', sizes: '192x192', type: 'image/png' },
          { src: 'icons/icon-512.png', sizes: '512x512', type: 'image/png' },
          {
            src: 'icons/icon-maskable-512.png',
            sizes: '512x512',
            type: 'image/png',
            purpose: 'maskable',
          },
        ],
      },
      workbox: {
        globPatterns: ['**/*.{js,css,html,png,svg}'],
      },
    }),
  ],
  test: {
    environment: 'node',
  },
})
