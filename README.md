# 기초선 가이드 (작업명)

iPad에서 쓰는 그림 기초선 도구. 몇 등신을 고르면 정면·옆·뒤 설정화 틀을 깔아 주고, 투명 PNG로 내보내 그리기 앱에서 레이어로 얹어 쓴다.

명세는 [docs/spec.md](docs/spec.md).

## 개발

Node 24 · npm 11 기준.

```sh
npm install
npm run dev        # 개발 서버 (LAN에도 열림, 포트 5173)
npm run build      # 타입 검사 + 빌드 → dist/
npm run preview    # 빌드 결과를 서빙 (LAN에도 열림, 포트 4173)
npm run check      # typecheck · lint · format:check · test 를 한 번에
```

| 스크립트 | 하는 것 |
|---|---|
| `typecheck` | `tsc -b` (TypeScript 7) |
| `lint` | oxlint |
| `format` / `format:check` | Prettier로 고치기 / 검사만 (`*.md`는 제외) |
| `test` / `test:watch` | Vitest |

`public/icons/`의 PNG는 자리표시 아이콘이다. 바꿀 때는 같은 이름·크기로 덮어쓴다.

## iPad에서 열기

### 같은 와이파이에서

1. Mac과 iPad를 같은 와이파이에 둔다.
2. Mac에서 `npm run dev`를 실행한다.
3. iPad Safari에서 `http://<맥 이름>.local:5173`을 연다.
   - `<맥 이름>`은 Mac에서 `scutil --get LocalHostName`으로 확인한다.
   - 터미널의 `Network:` 줄에 나오는 IP 주소로 열어도 된다. 다만 IP는 바뀔 수 있다.
     홈 화면 앱과 저장된 데이터는 주소(호스트+포트)에 묶이므로, 바뀌지 않는 `.local` 이름을 쓴다.
   - Mac 방화벽이 켜져 있으면 node의 들어오는 연결을 허용해야 한다.

### 홈 화면에 설치

Safari 공유 버튼 → 「홈 화면에 추가」.

- `npm run dev`에는 manifest와 서비스 워커가 붙지 않는다(vite-plugin-pwa 기본값).
  이때는 `index.html`의 `apple-*` 태그로 이름과 아이콘만 잡힌다.
- 실제 PWA 결과물(manifest·서비스 워커 포함)은 `npm run build && npm run preview`로 띄우고,
  `http://<맥 이름>.local:4173`으로 연다.

### HTTPS가 필요한가

서비스 워커와 Web Share(공유 시트로 파일 보내기)는 **보안 컨텍스트**(HTTPS 또는 `localhost`)에서만 동작한다.
같은 와이파이에서 `http://…local` 또는 `http://<IP>`로 열면 보안 컨텍스트가 아니다.

| | HTTP (LAN 주소) | HTTPS / `localhost` |
|---|---|---|
| 화면 열기 | 된다 | 된다 |
| 홈 화면에 추가 | 된다 (Safari 기능) | 된다 |
| 서비스 워커 (오프라인 실행) | **안 된다** — `navigator.serviceWorker`가 없다 | 된다 |
| 공유 시트로 PNG 보내기 (`navigator.share`) | **안 된다** | 된다 |
| 다운로드 링크로 PNG 저장 | 된다 | 된다 |

HTTPS는 브라우저가 신뢰하는 인증서여야 한다. 자체 서명 인증서로 경고를 넘기고 들어가면 서비스 워커 등록이 거부된다.
LAN에서 HTTPS로 열 방법(아직 설정하지 않음):

- **mkcert 로컬 인증서** — Mac에서 로컬 인증 기관을 만들고 iPad에 그 루트 인증서를 프로필로 설치한 뒤,
  「설정 › 일반 › 정보 › 인증서 신뢰 설정」에서 켠다. 밖으로 나가는 것이 없다.
- **Tailscale Serve** — tailnet 안에서만 `*.ts.net` 인증서로 HTTPS를 연다. iPad도 같은 tailnet에 있어야 한다.
  (Funnel은 인터넷에 공개되므로 쓰지 않는다.)
