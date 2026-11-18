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
| `cert` | LAN HTTPS용 개발 인증서 만들기 (아래 「LAN에서 HTTPS로 열기」) |

`public/icons/`의 PNG는 자리표시 아이콘이다. 바꿀 때는 같은 이름·크기로 덮어쓴다.

## iPad에서 열기

### 같은 와이파이에서

1. Mac과 iPad를 같은 와이파이에 둔다.
2. Mac에서 `npm run dev`를 실행한다.
3. iPad Safari에서 `http://<맥 이름>.local:5173`을 연다. (`.cert/`에 인증서가 있으면 `https://`. 아래 「LAN에서 HTTPS로 열기」)
   - `<맥 이름>`은 Mac에서 `scutil --get LocalHostName`으로 확인한다.
   - 터미널의 `Network:` 줄에 나오는 IP 주소로 열어도 된다. 다만 IP는 바뀔 수 있다.
     홈 화면 앱과 저장된 데이터는 주소(호스트+포트)에 묶이므로, 바뀌지 않는 `.local` 이름을 쓴다.
   - Mac 방화벽이 켜져 있으면 node의 들어오는 연결을 허용해야 한다.

### 홈 화면에 설치

Safari 공유 버튼 → 「홈 화면에 추가」.

- `npm run dev`에는 manifest와 서비스 워커가 붙지 않는다(vite-plugin-pwa 기본값).
  이때는 `index.html`의 `apple-*` 태그로 이름과 아이콘만 잡힌다.
- 실제 PWA 결과물(manifest·서비스 워커 포함)은 `npm run build && npm run preview`로 띄우고,
  `<맥 이름>.local:4173`으로 연다. 서비스 워커까지 확인하려면 HTTPS여야 한다.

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

### LAN에서 HTTPS로 열기

밖으로 나가는 것 없이, Mac에서 만든 로컬 인증 기관(CA)을 iPad가 신뢰하게 한다.

1. Mac에서 `npm run cert`를 실행한다 (macOS 기본 `openssl`만 쓴다).
   - CA는 저장소 밖 `~/Library/Application Support/sketch-guide/dev-ca/`에 한 번만 만든다. CA 개인 키는 이곳을 벗어나지 않는다.
   - CA에는 이름 제약이 걸려 있어 `.local`·`localhost`·사설 IP·Tailscale IP(`100.64.0.0/10`) 말고는
     이 CA로 서명해도 신뢰되지 않는다.
   - 서버 인증서는 `.cert/`(git 제외)에 만든다. 지금 Mac 이름·사설 IP·Tailscale IP가 들어가므로, IP가 바뀌면 다시 실행한다.
2. `.cert/sketch-guide-dev-ca.pem`을 AirDrop으로 iPad에 보낸다.
3. iPad 「설정 › 일반 › VPN 및 기기 관리」에서 받은 프로필을 설치한다.
4. iPad 「설정 › 일반 › 정보 › 인증서 신뢰 설정」에서 「sketch-guide dev CA」를 켠다.
5. `.cert/`에 인증서가 있으면 `npm run dev`·`npm run preview`가 HTTPS로 뜬다.
   iPad Safari에서 `https://<맥 이름>.local:4173`(preview) 또는 `:5173`(dev)을 연다.

HTTP로 돌아가려면 `.cert/`를 지운다. iPad에서 신뢰를 거두려면 3번의 프로필을 삭제한다.

### Tailscale로 열기 (같은 와이파이가 아닐 때)

Mac과 iPad가 같은 tailnet에 있으면 서로 다른 네트워크에서도 열린다. Tailscale 계정 설정은 바꾸지 않는다.

1. iPad에 Tailscale 앱을 설치하고 Mac과 같은 계정으로 로그인한다.
2. 위 「LAN에서 HTTPS로 열기」 1~4를 한다. 인증서에는 Mac의 Tailscale IP가 이미 들어 있다.
3. Mac에서 `npm run preview`를 띄우고, iPad Safari에서 `https://<Mac의 Tailscale IP>:4173`을 연다.
   IP는 Mac에서 `tailscale ip -4`로 확인한다.

MagicDNS 이름(`*.ts.net`)은 인증서에 넣지 않으므로 IP로 연다.
