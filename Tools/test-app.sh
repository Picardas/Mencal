#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="${DERIVED_DATA_DIR:-$REPO/.build/test-derived}"

TEST_CONFIG="${TEST_CONFIG:-Default}"
ARGS=()
for arg in "$@"; do
    if [[ "$arg" == "--tsan" ]]; then
        TEST_CONFIG="Thread Sanitizer"
    else
        ARGS+=("$arg")
    fi
done

if [[ -z "${DEVELOPER_DIR:-}" ]]; then
    ACTIVE_DEV="$(xcode-select -p 2>/dev/null || true)"
    if [[ "$ACTIVE_DEV" != *.app/* && -d /Applications/Xcode.app/Contents/Developer ]]; then
        export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
    fi
fi

exec xcodebuild test \
    -project "$REPO/Mencal.xcodeproj" \
    -scheme Mencal \
    -testPlan Mencal \
    -only-test-configuration "$TEST_CONFIG" \
    -destination 'platform=macOS' \
    -derivedDataPath "$DERIVED" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="-" \
    DEVELOPMENT_TEAM="" \
    ${ARGS[@]+"${ARGS[@]}"}
