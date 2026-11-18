import { existsSync, readFileSync } from 'node:fs'
import react from '@vitejs/plugin-react'
import { VitePWA } from 'vite-plugin-pwa'
import { defineConfig } from 'vitest/config'

// scripts/dev-cert.sh로 만든 인증서가 있으면 HTTPS로 연다.
// 서비스 워커와 공유 시트는 보안 컨텍스트에서만 동작해서, iPad에서 확인하려면 필요하다.
const cert = new URL('./.cert/dev.pem', import.meta.url)
const key = new URL('./.cert/dev-key.pem', import.meta.url)
const https =
  existsSync(cert) && existsSync(key)
    ? { cert: readFileSync(cert), key: readFileSync(key) }
    : undefined

export default defineConfig({
  // iPad에서 같은 와이파이로 열어야 하므로 LAN에 연다.
  // 홈 화면 앱은 주소에 묶이므로, 바뀌는 IP 대신 Bonjour 이름(<맥 이름>.local)도 받는다.
  server: { host: true, allowedHosts: ['.local'], https },
  preview: { host: true, allowedHosts: ['.local'], https },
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
