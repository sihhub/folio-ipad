# 기초선 가이드 (작업명)

iPad에서 Apple Pencil로 그리는 그림 편집기. 몇 등신을 고르면 정면·옆·뒤 설정화 틀(기초선)이 레이어로 깔리고,
그 위에 직접 그려 칸별 투명 PNG(`front.png`·`side.png`·`back.png`)로 추출한다.

명세는 [docs/spec.md](docs/spec.md).

## 구조

| 경로 | 내용 |
|---|---|
| `Packages/SketchCore` | 플랫폼에 묶이지 않는 계산: 형식 상수, 높이선, 실루엣, 브러시, 획 샘플링, 작업 문서 |
| `SketchGuide/Canvas` | Metal 붓 엔진(`Renderer`), 펜슬 입력(`CanvasView`), 기초선 그리기 |
| `SketchGuide/Editor` | SwiftUI 화면(편집기, 레이어·브러시 패널, 브러시 편집) |
| `SketchGuide/Storage` | 앱 안 저장, 교환 폴더 추출 |

## 개발

Xcode 26 · iPadOS 17 이상. 외부 의존성은 없다.

```sh
open SketchGuide.xcodeproj   # Xcode에서 열기
./scripts/check.sh           # SketchCore 테스트 · swift-format 린트 · 시뮬레이터 빌드
./scripts/format.sh          # swift-format으로 고치기
```

- 셰이더는 앱이 시작할 때 컴파일한다(`SketchGuide/Canvas/ShaderSource.swift`). 그래서 Xcode의 Metal 툴체인을 따로 받지 않아도 빌드된다.
- 시뮬레이터에는 펜슬이 없다. DEBUG 빌드를 `-demo` 인자로 실행하면 같은 엔진 경로로 시연 획을 그리고,
  `-demoExport`를 더하면 앱 문서 폴더의 `DemoExport/`에 칸별 PNG를 추출한다.

## iPad에 설치 (무료 Apple ID)

iPad를 연결한 Mac에서 빌드한다. 다른 Mac에서 하려면 저장소를 그 Mac에 받아(clone) 연다.

1. Xcode › Settings › Accounts에 Apple ID를 추가한다.
2. 프로젝트 › `SketchGuide` 타깃 › Signing & Capabilities › Team에서 Personal Team을 고른다.
   번들 ID가 이미 쓰이고 있다는 오류가 나면 `PRODUCT_BUNDLE_IDENTIFIER`를 다른 값으로 바꾼다.
3. iPad를 케이블로 Mac에 연결하고, iPad에서 「이 컴퓨터를 신뢰」를 누른다.
4. iPad 「설정 › 개인정보 보호 및 보안 › 개발자 모드」를 켠다(재시동된다).
5. Xcode 위쪽 실행 대상에서 iPad를 고르고 ▶︎(⌘R)로 실행한다.
6. 처음 한 번은 iPad 「설정 › 일반 › VPN 및 기기 관리」에서 개발자 앱을 신뢰한다.

- 무료 Apple ID로 설치한 앱은 **7일 뒤 만료**된다. 다시 ⌘R로 설치하면 작업은 그대로 남는다.
- 한 번 케이블로 연결한 뒤에는 Xcode 「Window › Devices and Simulators」에서 「Connect via network」를 켜면 같은 네트워크에서 케이블 없이 설치할 수 있다.

## 쓰는 법

- **그리기**: 펜슬로 그린다. 손가락으로 그리기는 ⚙︎ 메뉴에서 켠다.
- **확대·이동**: 두 손가락으로 벌리고 끈다. ↖︎↘︎ 버튼은 화면에 맞추기.
- **기초선**: 위쪽에서 등신을 고르고 「기초선」으로 보이기·숨기기. 추출에는 들어가지 않는다.
- **레이어**: 오른쪽 위 패널. 눈 아이콘으로 보이기, 줄을 길게 눌러 이름·순서·삭제.
- **브러시**: 오른쪽 아래 패널. 슬라이더 아이콘으로 지금 브러시의 값(크기·필압·흐름·간격·경도·손떨림 보정·끝 모양)을 고치고, ＋로 복사해 새 브러시를 만든다.
- **추출**: 처음 한 번 교환 폴더(예: iCloud Drive 안)를 고르면, 그 뒤로는 바로 `<교환 폴더>/<캐릭터 id>/`에 칸별 PNG를 쓴다.
- 작업은 캐릭터별로 앱 안에 자동 저장된다. 캐릭터는 왼쪽 위 메뉴에서 바꾸거나 새로 만든다.
