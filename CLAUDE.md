# 기초선 가이드 (작업명 sketch-guide)

iPad에서 Apple Pencil로 그리는 그림 편집기. 설정화 틀·자세·구도 선(기초선)을 깔고 그 위에 직접 그려, 칸별 투명 PNG로 추출한다.

**명세: [docs/spec.md](docs/spec.md)** — 코드보다 먼저 이 문서를 고친다.

## 꼭 지킬 것

- 형태는 **네이티브 iPad 앱** · Swift · SwiftUI(화면) + UIKit(캔버스 입력) · Metal(붓 엔진).
- 펜슬 입력은 정밀도가 먼저다. 합쳐진 터치(coalesced)를 모두 받고, 좌표를 반올림하지 않는다.
- `docs/spec.md`의 「형식」(높이선 기준·캔버스·추출 PNG·`proportions.json`·폴더·뼈대 이름)은 **게임 프로젝트(fantasia)와의 약속**이다.
  바꿀 때는 명세를 먼저 고치고 `version`을 올린다.
- 유료 서비스·배포(외부에 올리는 것)는 먼저 묻는다. 설치는 무료 Apple ID + Xcode로 한다.
- 의존성은 라이선스를 확인하고 넣는다.
- 범위를 늘리는 제안은 하지 않는다.
- 단계마다 iPad에서 실제로 열어 보고 끝낸다.

## 구조

- `Packages/SketchCore` — 플랫폼에 묶이지 않는 계산(형식 상수·높이선·실루엣·브러시·획 샘플링). `swift test`로 검사한다.
- `SketchGuide/` — 앱(SwiftUI 화면, UIKit 캔버스, Metal 렌더러).

## 관례

- UI 문구는 한국어. 주석은 "왜"만.
- README·커밋 메시지·코드 주석·이 파일에 개인 맥락(작업 동기·일정의 배경 등)을 쓰지 않는다.
