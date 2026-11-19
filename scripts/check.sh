#!/bin/sh
# 커밋 전에 한 번에: 계산 로직 테스트 · 포맷/린트 · 시뮬레이터 빌드.
set -eu
cd "$(dirname "$0")/.."

SOURCES="Folio Packages/FolioCore/Sources Packages/FolioCore/Tests Packages/FolioCore/Package.swift"
DESTINATION="${DESTINATION:-platform=iOS Simulator,OS=26.5,name=iPad Pro 13-inch (M5)}"

echo "== 테스트 (FolioCore)"
(cd Packages/FolioCore && swift test --quiet)

echo "== 린트 (swift-format)"
# shellcheck disable=SC2086
xcrun swift-format lint --recursive --strict $SOURCES

echo "== 빌드 (시뮬레이터)"
xcodebuild -project Folio.xcodeproj -scheme Folio -destination "$DESTINATION" \
  -derivedDataPath build/DerivedData build CODE_SIGNING_ALLOWED=NO -quiet

echo "모두 통과"
