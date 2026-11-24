#!/bin/bash
# 시뮬레이터에서 손대지 않고 Folio 화면을 찍는다. 앱(Debug)은 실행 인자 `-demo…`로 화면을 고르고, 고른 화면이 다 뜨고
# 가져오기·뒤에서 읽기·그림 불러오기가 끝나면 앱 문서 폴더에 `DemoExport/ready.txt`를 쓴다. 이 스크립트는 그 신호를 기다렸다가 찍는다.
#
# 쓰는 법:
#   scripts/sim-shots.sh [옵션] setup <그림 폴더>     시뮬레이터를 켜고, 앱을 지운 뒤 Debug로 빌드해 깔고, 그림을 앱의
#                                                   Documents/가져오기/에 넣어 한 번 띄운다. 가져오기와 읽기가 끝날 때까지 기다린다.
#                                                   맨 위 그림은 앱이 읽어 탭을 나누고, 「미술」·「물건」 같은 탭 폴더(옛 「메카」·「소품」 포함)는 하위 폴더째 그 탭으로 간다.
#                                                   시뮬레이터는 Vision 사람 뼈대·그림 분류를 돌리지 못해, 같은 그림을 Mac에서
#                                                   읽어(scripts/sim-vision.swift) 앱이 대신 쓰게 넣어 둔다.
#   scripts/sim-shots.sh [옵션] build                 다시 빌드해 깐다. 앱 데이터(담은 그림·읽은 결과)는 그대로다.
#   scripts/sim-shots.sh [옵션] shot <이름> [인자…]    그 인자로 앱을 다시 띄워, 준비 신호를 기다렸다가 <이름>.png로 찍고 경로를 출력한다.
#                                                   준비 신호에 적힌 내용(카드 수 등)은 <이름>.txt로 함께 둔다.
#   scripts/sim-shots.sh [옵션] shutdown              시뮬레이터를 끈다.
#
# 옵션(환경 변수로도 준다):
#   --device <UDID 또는 이름>   SIM_SHOTS_DEVICE   기본: 「Folio iPad Air 11-inch (M2)」(없으면 가장 새 iOS로 만든다)
#   --build <폴더>              SIM_SHOTS_BUILD    빌드 폴더. 기본: ~/Library/Caches/FolioSimShots (저장소 밖)
#   --out <폴더>                SIM_SHOTS_OUT      찍은 그림 폴더. 기본: $TMPDIR/folio-sim-shots
#   --timeout <초>              SIM_SHOTS_TIMEOUT  shot이 준비 신호를 기다리는 시간. 기본 180 (setup은 SIM_SHOTS_SETUP_TIMEOUT, 기본 5400)
#
# 앱 실행 인자(Debug 빌드에서만 읽는다). shot은 늘 `-demoReady`를 붙여 준비 신호를 받는다:
#   -demoLandscape                         가로로 세운다. 시뮬레이터의 iPadOS 26 창 모드는 앱이 방향을 바꾸지 못하게 해서
#                                          앱이 창을 90° 돌려 가로 크기로 놓고, shot이 찍은 그림을 바로 세운다(기기는 세로라
#                                          시스템 상태 막대가 그림 왼쪽 가장자리에 세로로 남는다).
#   -demoBook <책 이름>                     그 책을 연다(없으면 첫 책).
#   -demoTab character|world|object|scene|story  탭을 고른다(world는 미술 설정, object는 물건 설정 — 옛 mecha·prop도 같다,
#                                          scene은 스토리 탭의 장면 모음).
#   -demoReferences                        「참고 스케치」 쪽을 보인다.
#   -demoScrollTo <n>                      화면 순서(담은 순서)로 n번째 카드(0부터)가 맨 위에 오게 내린다.
#   -demoReference <참고 그림 이름>           그 그림의 큰 그림 보기를 연다. -demoTab이 없으면 그 그림의 탭으로 간다.
#   -demoSketch <스케치 이름>                지금 탭의 내 스케치(모작 문서 포함)를 편집 화면으로 연다.
#   모작(명세 11단계):
#   -demoStudy <참고 그림 이름>              그 그림으로 「트레이싱」·「모작하기」를 누른 것처럼 모작 문서를 만들어 연다. 같은 이름의
#                                          앞 시연 모작 문서는 먼저 지운다.
#   -demoStudyMode trace|copy              -demoStudy로 만들 상태(기본 trace). -demoSketch로 연 모작 문서면 그 상태로 바꾼다.
#   -demoStudyStrokes                      연 모작 문서에 정해 둔 획(머리 둘레·몸통·팔)을 긋는다.
#   -demoStudyOriginal on|off              트레이싱의 「원본」을 켜고 끈다(문서에 저장된다).
#   -demoStory example|empty               스토리를 예시 파일로(또는 빈 스토리로) 확인 없이 바꾼다(명세 7단계). 저장된다.
#   -demoStoryLink <파일 이름>               앱 Documents 안의 그 글 파일을 「글 파일 가져오기」처럼 가져온다(포인트가 있으면 확인 창).
#   -demoStoryView mindmap|flow|scenes     스토리 보기를 고른다.
#   -demoStorySelect <포인트 제목>            그 포인트의 상세를 화면 전체로 연다. -demoSketch와 함께 주면 그 상세에서 장면을 연 것처럼
#                                          편집 화면의 「‹」가 그 포인트로 돌아간다.
#   -demoClearReferences <탭,…|all>        모든 책에서 그 탭들(character,world,object,story — 옛 mecha·prop은 object)의 참고 그림을
#                                          「모두 지우기」처럼 지운다. 지운 수는 Documents/DemoExport/cleared.txt. 실제 기기 정리에도 쓴다(devicectl process launch).
#   -demoVisionCheck                       준비 신호에 Vision 검사 결과를 적는다: 앱이 쓰는 요청마다 시뮬레이터에서 되는지,
#                                          CPU로는 되는지, Mac에서 읽어 둔 결과가 있는지(-demoReference 그림, 없으면 첫 그림).
#   -demoDrawSheet                         -demoReference로 연 큰 그림에서 「이 그림으로 그리기」 창을 바로 띄운다(명세 9단계).
#   -demoDraw <참고 그림 이름>               그 그림으로 「이 그림으로 그리기」를 창의 처음 값(이름은 그림 이름)으로 해서 새 스케치를
#                                          만들고 놓기 상태로 연다. -demoTab이 있으면 그 탭의 스케치. 캐릭터 참고에는 없다(-demoStudy).
#                                          같은 이름의 앞 시연 스케치는 먼저 지운다.
#   -demoInsertReference <참고 그림 이름>    -demoSketch로 연 스케치에 「그림 넣기 ▾ › 참고 스케치에서」처럼 그 그림을 넣는다.
#   -demoPlaceAdjust                       놓기에서 두 손가락으로 줄이고 돌린 것처럼 옮긴 뒤 좌우로 뒤집는다.
#   -demoPlace                             「놓기」를 누른다(레이어 「그림 · <이름>」이 생긴다).
#   -demoLasso open|inside|outside         놓은 뒤 정해 둔 모양으로 올가미를 두른다(open은 막대까지, inside·outside는 지운 뒤).
#   -demoTracingCheck                      -demoLasso inside·outside 뒤에 되돌리기 두 번·다시 하기 두 번으로 올가미와 그림 넣기가
#                                          한 칸씩 돌아가는지 확인해 준비 신호에 적는다.
#   -demoHelper <시연>                      -demoDraw로 연 스케치에서 그리기 도우미(명세 10단계)를 정해 둔 값으로 해 보인다.
#                                          -demoPlace가 없으면 넣은 그림을 취소하고 빈 스케치에서 한다(옮기기·복제는 놓는다).
#                                          region(올가미 → 「이 안에만 그리기」 → 그림 레이어 지우개 + 새 레이어 붓, 영역은 남김) ·
#                                          region:live(마지막 획을 떼지 않고 그리는 중으로 남김) ·
#                                          shapes(흔들린 직선·사각형·타원·꺾은선·낙서를 멈춘 것처럼 모양으로 바꿈) · shapesRaw(바꾸지 않은 같은 획) ·
#                                          mirror(좌우 대칭을 켜고 획을 긋는다. 미술·장면은 축을 손잡이로 옮긴 것처럼 옮겨 저장) ·
#                                          move · duplicate(그림 가운데를 둘러 떼어 옆으로 옮긴 놓기 상태) · moved · duplicated(그리고 「놓기」).
#   -demoHelperCheck                       -demoHelper 뒤에 되돌리기 한 번·다시 하기 한 번으로 맞게 돌아가는지 확인해 준비 신호에 적는다.
#   -demoRemoveSketch <스케치 이름>          -demoTab 탭에서 그 이름의 스케치를 지운다(시연이 만든 스케치 정리, 캐릭터면 서재 밖 폴더도).
#   그림 레이어와 세 가지 보기(명세 9단계). -demoDraw(-demoPlace)나 -demoSketch로 연 스케치에서:
#   -demoPictureMarks                      골라진 그림 레이어에 붓 · 지우개 · 지운 자리 붓 · 대칭 획을 긋고, 새 레이어에도 긋는다.
#   -demoPictureView edited|pencil|original  보기를 고친 그림 · 내 펜슬만 · 원본+내 펜슬로 바꾼다(문서에 저장된다).
#   -demoPictureCheck                      되돌리기 · 다시 하기에 펜슬 자리가 같이 도는지, ② 추출이 CPU 합성과 같은지, 저장하고 다시 열어도
#                                          같은지 준비 신호에 적는다. 추출 PNG는 Documents/DemoExport/PictureExport/.
#   물건 설정(명세 8단계). 분류는 vehicle|tool|placed(옛 mecha·prop, 「탈것·메카」 같은 한국어 이름도 받는다):
#   -demoObjectFilter <분류>               물건 설정 탭의 칩으로 그 분류만 거른다.
#   -demoNewSheet                          지금 탭의 「새로 만들기」 창을 띄운다(물건 설정은 칩의 분류가 처음 값).
#   -demoCategory <분류>                   -demoSketch로 연 물건의 「⋯ › 분류 바꾸기」. -demoDraw로 만드는 물건의 분류.
#   -demoTogglePlace <미술 이름,…>          -demoSketch로 연 물건의 놓이는 곳에서 그 미술 설정들을 켜고 끈다(저장까지).
#   -demoPlaces                            -demoSketch로 연 물건의 「⋯ › 놓이는 곳」 창을 띄운다.
#   -demoPlaced <미술 이름>                 그 미술 설정의 「이 장소의 물건」 창을 띄운다. -demoSketch로 그 미술 설정을 열었으면
#                                          편집 화면 「⋯」에서, 아니면 미술 설정 탭의 카드에서 띄운 것과 같다.
#   -demoPlacedCreate                      「이 장소의 물건」 창을 「＋ 새 물건」 쪽으로 띄운다.
#   -demoOpenPlaced <물건 이름>              그 창에서 그 물건을 누른다(편집 화면 「‹ 미술 설정 이름」).
#   -demoBack                              그 뒤 「‹」를 누른다(창을 띄운 곳으로 돌아가 창을 다시 띄운다).
#   편집 화면 시연(-demo, -demoScene, -demoSceneSetup …, -demoPopover <이름>)도 그대로 받는다.
#
# 예:
#   scripts/sim-shots.sh setup ~/Pictures/참고
#   scripts/sim-shots.sh shot 캐릭터-맨위 -demoLandscape -demoReferences -demoTab character
#   scripts/sim-shots.sh shot 캐릭터-30 -demoLandscape -demoReferences -demoTab character -demoScrollTo 30
#   scripts/sim-shots.sh shot 바다 -demoLandscape -demoReference "인물 · 바다가 들린다 23"
#   scripts/sim-shots.sh shot 모작 -demoLandscape -demoStudy "인물 · 바다가 들린다 23" -demoStudyMode copy -demoStudyStrokes
#   scripts/sim-shots.sh shutdown
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUNDLE=io.github.sihhub.sketchguide
DEVICE_NAME="Folio iPad Air 11-inch (M2)"
DEVICE_TYPE=com.apple.CoreSimulator.SimDeviceType.iPad-Air-11-inch-M2

DEVICE="${SIM_SHOTS_DEVICE:-}"
BUILD_DIR="${SIM_SHOTS_BUILD:-$HOME/Library/Caches/FolioSimShots}"
OUT_DIR="${SIM_SHOTS_OUT:-${TMPDIR:-/tmp}/folio-sim-shots}"
TIMEOUT="${SIM_SHOTS_TIMEOUT:-180}"
SETUP_TIMEOUT="${SIM_SHOTS_SETUP_TIMEOUT:-5400}"

usage() {
  sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//' >&2
  exit 64
}

while [[ $# -gt 0 && $1 == --* ]]; do
  [[ $# -ge 2 ]] || usage
  case $1 in
    --device) DEVICE=$2 ;;
    --build) BUILD_DIR=$2 ;;
    --out) OUT_DIR=$2 ;;
    --timeout) TIMEOUT=$2 ;;
    *) usage ;;
  esac
  shift 2
done
[[ $# -ge 1 ]] || usage
COMMAND=$1
shift

APP="$BUILD_DIR/Build/Products/Debug-iphonesimulator/Folio.app"
LOG="$BUILD_DIR/app.log"

say() { echo "sim-shots: $*" >&2; }
fail() {
  say "$*"
  exit 1
}

# 이름 그대로 찾고, 없으면 사용자 iPad와 같은 기종으로 가장 새 iOS에 만든다.
resolve_device() {
  local name=${DEVICE:-$DEVICE_NAME}
  if [[ $name =~ ^[0-9A-F]{8}-([0-9A-F]{4}-){3}[0-9A-F]{12}$ ]]; then
    UDID=$name
    return
  fi
  UDID=$(xcrun simctl list devices available |
    grep -F "    $name (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/' || true)
  if [[ -z $UDID ]]; then
    [[ -z $DEVICE ]] || fail "시뮬레이터 「${name}」이 없습니다"
    local runtime
    runtime=$(xcrun simctl list runtimes available | grep '^iOS' | tail -1 | awk '{print $NF}')
    [[ -n $runtime ]] || fail "iOS 시뮬레이터 런타임이 없습니다"
    say "「${name}」을 $runtime 으로 만듭니다"
    UDID=$(xcrun simctl create "$name" "$DEVICE_TYPE" "$runtime")
  fi
}

boot() {
  local others
  others=$(xcrun simctl list devices booted | grep -E '\(Booted\)' | grep -vF "$UDID" || true)
  [[ -z $others ]] || say "다른 시뮬레이터가 켜져 있습니다(끄지 않음):"$'\n'"$others"
  xcrun simctl bootstatus "$UDID" -b >/dev/null
}

build_app() {
  say "빌드: $BUILD_DIR"
  xcodebuild -project "$ROOT/Folio.xcodeproj" -scheme Folio -configuration Debug \
    -destination "platform=iOS Simulator,id=$UDID,arch=$(uname -m)" -derivedDataPath "$BUILD_DIR" build CODE_SIGNING_ALLOWED=NO -quiet
  [[ -d $APP ]] || fail "빌드한 앱이 없습니다: $APP"
}

install_app() {
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  xcrun simctl install "$UDID" "$APP"
}

container() {
  xcrun simctl get_app_container "$UDID" "$BUNDLE" data
}

# 띄우고 준비 신호를 기다린다. 신호의 내용을 ${READY_TEXT}에 둔다.
launch_and_wait() {
  local timeout=$1
  shift
  local ready
  ready="$(container)/Documents/DemoExport/ready.txt"
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  rm -f "$ready"
  mkdir -p "$BUILD_DIR"
  local start=$SECONDS
  xcrun simctl launch --stdout="$LOG" --stderr="$LOG" "$UDID" "$BUNDLE" -demoReady "$@" >/dev/null
  until [[ -s $ready ]]; do
    if ((SECONDS - start >= timeout)); then
      say "준비 신호를 ${timeout}초 안에 받지 못했습니다. 앱 로그: $LOG"
      tail -20 "$LOG" >&2 || true
      return 1
    fi
    sleep 0.5
  done
  WAITED=$((SECONDS - start))
  READY_TEXT=$(cat "$ready")
}

shoot() {
  local name=$1
  shift
  mkdir -p "$OUT_DIR"
  local png="$OUT_DIR/$name.png"
  local ok=0
  launch_and_wait "$TIMEOUT" "$@" || ok=1
  xcrun simctl io "$UDID" screenshot --type=png "$png" >/dev/null 2>&1
  if ((ok == 0)); then
    # 앱이 창을 시계 방향으로 돌려 가로로 놓았으면(기기는 세로) 반대로 돌려 바로 세운다.
    if grep -q '^돌린 창: 시계 방향 90°' <<<"$READY_TEXT"; then
      sips -r 270 "$png" >/dev/null
    fi
    printf '%s\n준비까지 %s초\n' "$READY_TEXT" "$WAITED" >"$OUT_DIR/$name.txt"
    sed 's/^/  /' "$OUT_DIR/$name.txt" >&2
  else
    say "준비 신호 없이 찍었습니다"
  fi
  echo "$png"
  return $ok
}

case $COMMAND in
  setup)
    [[ $# -eq 1 && -d $1 ]] || usage
    pictures=$1
    resolve_device
    boot
    build_app
    # 담은 그림·읽은 결과가 그림 폴더와 꼭 맞게 새로 깐다.
    xcrun simctl uninstall "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
    install_app
    inbox="$(container)/Documents/가져오기"
    mkdir -p "$inbox"
    find "$pictures" -maxdepth 1 -type f ! -name '.*' -exec cp {} "$inbox/" \;
    # 탭 폴더(「캐릭터」 · 「미술」 · 「물건」 · 「장면」, 옛 「메카」 · 「소품」)는 하위 폴더째 넣는다 — 앱이 그 탭으로 담는다.
    find "$pictures" -mindepth 1 -maxdepth 1 -type d ! -name '.*' -exec cp -R {} "$inbox/" \;
    # 시뮬레이터는 사람 뼈대 등 Vision 모델을 돌리지 못해, Mac에서 같은 크기로 읽어 둔 결과를 앱에 넣는다.
    side=$(sed -nE 's/^public let compositionAnalysisSide = ([0-9]+).*/\1/p' \
      "$ROOT/Packages/FolioCore/Sources/FolioCore/CompositionReading.swift")
    xcrun swift "$ROOT/scripts/sim-vision.swift" "$pictures" "$(container)/Documents/DemoExport/Vision" \
      "${side:?compositionAnalysisSide를 찾지 못했습니다}" >&2
    say "그림 $(find "$inbox" -type f ! -name '.*' | wc -l | tr -d ' ')장을 넣었습니다. 가져오기와 읽기를 기다립니다(최대 ${SETUP_TIMEOUT}초)"
    launch_and_wait "$SETUP_TIMEOUT" -demoReferences -demoTab character
    mkdir -p "$OUT_DIR"
    printf '%s\n띄운 뒤 다 읽기까지 %s초\n' "$READY_TEXT" "$WAITED" | tee "$OUT_DIR/setup.txt" >&2
    ;;
  build)
    [[ $# -eq 0 ]] || usage
    resolve_device
    boot
    build_app
    install_app
    ;;
  shot)
    [[ $# -ge 1 ]] || usage
    resolve_device
    boot
    shoot "$@"
    ;;
  shutdown)
    resolve_device
    xcrun simctl shutdown "$UDID" 2>/dev/null || true
    ;;
  *) usage ;;
esac
