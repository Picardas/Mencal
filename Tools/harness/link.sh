#!/bin/bash
# Sets up the unit-test harness in ${HARNESS_DIR:-<repo>/.build/harness} (Package.swift, Sources/ and Tests/
# symlinks, and swift's .build), and points it at a source folder:
#   link.sh [folder with Mencal/ and MencalTests/]     default: the repository holding this script
# Then: swift test --package-path "$OUT"   (Tools/test-unit.sh does both)
# The test target's module is all of Mencal/ except App/MencalMain.swift, the app's @main entry point.
# Every file in MencalTests is linked except APP_ONLY, so a new test file runs here by default; if it needs the
# app, the harness's build fails loudly rather than skipping it, and it goes in APP_ONLY with its reason.
# Each APP_ONLY name must exist, or this script fails. Those files run in Xcode (Tools/test-app.sh).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$(dirname "$HERE")")"
SRC="$(cd "${1:-$REPO}" && pwd)"
OUT="${HARNESS_DIR:-$REPO/.build/harness}"
# Test files that need the app, with why. Sorted. None do now; the array may be empty.
APP_ONLY=(
)
mkdir -p "$OUT"
cp "$HERE/Package.swift" "$OUT/Package.swift"
rm -rf "$OUT/Sources" "$OUT/Tests" "$OUT/Tools"
mkdir -p "$OUT/Sources/Mencal" "$OUT/Tests/MencalTests" "$OUT/Tools/fixtures"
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
# The committed test calendars, where ICSFixture looks for them (walking up from its own file).
ln -sfn "$SRC/Tools/fixtures/calendars" "$OUT/Tools/fixtures/calendars"
for name in ${APP_ONLY[@]+"${APP_ONLY[@]}"}; do
    [[ -n "$(find "$SRC/MencalTests" -type f -name "$name.swift" -print -quit)" ]] || { echo "link.sh: APP_ONLY names $name, which isn't in MencalTests" >&2; exit 1; }
done
linked=0
while IFS= read -r -d '' file; do
    rel="${file#"$SRC/MencalTests/"}"
    name="$(basename "$file" .swift)"
    [[ " ${APP_ONLY[*]-} " == *" $name "* ]] && continue
    mkdir -p "$(dirname "$OUT/Tests/MencalTests/$rel")"
    ln -sfn "$file" "$OUT/Tests/MencalTests/$rel"
    linked=$((linked + 1))
done < <(find "$SRC/MencalTests" -type f -name '*.swift' -print0 | sort -z)
echo "Linked $linked test files; ${#APP_ONLY[@]} need the app (APP_ONLY)"
echo "Harness in $OUT, linked to $SRC. Run: cd \"$OUT\" && swift test"
