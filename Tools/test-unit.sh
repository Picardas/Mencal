#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${HARNESS_DIR:-$REPO/.build/harness}"

if [[ -z "${DEVELOPER_DIR:-}" ]]; then
    ACTIVE_DEV="$(xcode-select -p 2>/dev/null || true)"
    if [[ "$ACTIVE_DEV" != *.app/* && -d /Applications/Xcode.app/Contents/Developer ]]; then
        export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
    fi
fi

HARNESS_DIR="$OUT" "$REPO/Tools/harness/link.sh" "$REPO"
exec swift test --package-path "$OUT" "$@"
