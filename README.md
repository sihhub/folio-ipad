# Folio

[![verify](https://github.com/sihhub/folio-ipad/actions/workflows/verify.yml/badge.svg)](https://github.com/sihhub/folio-ipad/actions/workflows/verify.yml)

iPad에서 Apple Pencil로 참고 그림을 직접 고쳐 그리는 앱입니다. 그림을 캔버스에 넣어 지우고 덧그린 다음, 내가 그린 선만 따로 보거나 원본과 겹쳐 볼 수 있습니다. 게임에 쓸 그림을 그리려고 AI 도구와 함께 만든 개인 프로젝트이고, App Store에는 올리지 않았습니다.

![서재, 참고 그림 모음, 그림을 오려 고치는 편집 화면](docs/screens.png)

## 직접 만든 부분

- **Metal 붓 엔진**: 한 획을 따로 그려 둔 뒤 레이어에 합칩니다. 그래서 한 획이 겹쳐도 정한 불투명도를 넘지 않습니다.
- **펜슬 입력**: 화면이 갱신되는 사이에 들어온 점까지 모두 쓰고, 좌표를 반올림하지 않습니다.
- **원본과 내 선 나누기**: 불러온 그림과 펜슬로 그린 픽셀을 따로 저장합니다. 그래서 「고친 그림」, 「내 펜슬만」, 「원본+내 펜슬」을 바로 바꿔 볼 수 있습니다.
- **그리기 도우미**: 올가미로 지우고 옮기기, 좌우 대칭, 흔들린 선을 반듯한 모양으로 바꾸기가 있습니다.

SwiftUI로 화면을, UIKit으로 펜슬 입력을, Metal로 그리기를 맡겼습니다. 외부 라이브러리는 쓰지 않습니다.

| 경로 | 내용 |
|---|---|
| `Packages/FolioCore` | 문서 형식, 브러시, 획 계산, 모양 알아보기. 화면과 나눠 두어 따로 시험합니다 |
| `Folio/Canvas` | 붓 엔진과 펜슬 입력 |
| `Folio/Editor` | 편집 화면, 레이어, 그리기 도우미 |
| `Folio/Library`, `Folio/Reference` | 서재와 참고 그림 |
| `Folio/Storage` | 저장과 썸네일 |

## 빌드

Xcode 26, iPadOS 17 이상에서 빌드합니다.

```sh
open Folio.xcodeproj
./scripts/check.sh   # 테스트, 린트, 시뮬레이터 빌드
```

iPad에 설치하는 방법과 자세한 사용법은 [docs/guide.md](docs/guide.md)에, 설계와 없앤 기능의 기록은 [docs/spec.md](docs/spec.md)에 있습니다.

화면 속 그림은 모두 저작권이 끝난 작품이고, Wikimedia Commons에서 받았습니다.
