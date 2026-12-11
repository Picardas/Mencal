#!/bin/bash
# Sets up the unit-test harness in ${HARNESS_DIR:-<repo>/.build/harness} (Package.swift, Sources/ and Tests/
# symlinks, and swift's .build), and points it at a source folder:
#   link.sh [folder with Mencal/ and MencalTests/]     default: the repository holding this script
# Then: swift test --package-path "$OUT"   (Tools/test-unit.sh does both)
# The test target's module is all of Mencal/ except App/MencalMain.swift, the app's @main entry point.
# Every file in MencalTests is linked, so a new test file runs here by default.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$(dirname "$HERE")")"
SRC="$(cd "${1:-$REPO}" && pwd)"
OUT="${HARNESS_DIR:-$REPO/.build/harness}"
mkdir -p "$OUT"
cp "$HERE/Package.swift" "$OUT/Package.swift"
rm -rf "$OUT/Sources" "$OUT/Tests" "$OUT/Tools"
mkdir -p "$OUT/Sources/Mencal" "$OUT/Tests/MencalTests"
# Every source folder of Mencal/ but App/, whose files are linked one by one to leave out the @main entry
# point. Folders without Swift files (AppIcon.icon) aren't sources.
for dir in "$SRC"/Mencal/*/; do
    dir="${dir%/}"
    [[ "$(basename "$dir")" == App ]] && continue
    [[ -n "$(find "$dir" -name '*.swift' -print -quit)" ]] || continue
    ln -sfn "$dir" "$OUT/Sources/Mencal/$(basename "$dir")"
done
mkdir -p "$OUT/Sources/Mencal/App"
for file in "$SRC"/Mencal/App/*.swift; do
    [[ "$(basename "$file")" == MencalMain.swift ]] && continue
    ln -sfn "$file" "$OUT/Sources/Mencal/App/$(basename "$file")"
done
linked=0
while IFS= read -r -d '' file; do
    rel="${file#"$SRC/MencalTests/"}"
    mkdir -p "$(dirname "$OUT/Tests/MencalTests/$rel")"
    ln -sfn "$file" "$OUT/Tests/MencalTests/$rel"
    linked=$((linked + 1))
done < <(find "$SRC/MencalTests" -type f -name '*.swift' -print0 | sort -z)
echo "Linked $linked test files"
echo "Harness in $OUT, linked to $SRC. Run: cd \"$OUT\" && swift test"
