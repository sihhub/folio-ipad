#!/bin/sh
# 커밋 전에 한 번에: 계산 로직 테스트 · 포맷/린트 · 시뮬레이터 빌드.
set -eu
cd "$(dirname "$0")/.."

SOURCES="SketchGuide Packages/SketchCore/Sources Packages/SketchCore/Tests Packages/SketchCore/Package.swift"
DESTINATION="${DESTINATION:-platform=iOS Simulator,OS=26.5,name=iPad Pro 13-inch (M5)}"

echo "== 테스트 (SketchCore)"
(cd Packages/SketchCore && swift test --quiet)

echo "== 린트 (swift-format)"
# shellcheck disable=SC2086
xcrun swift-format lint --recursive --strict $SOURCES

echo "== 빌드 (시뮬레이터)"
xcodebuild -project SketchGuide.xcodeproj -scheme SketchGuide -destination "$DESTINATION" \
  -derivedDataPath build/DerivedData build CODE_SIGNING_ALLOWED=NO -quiet

echo "모두 통과"
