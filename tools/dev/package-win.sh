#!/usr/bin/env bash
# package-win.sh <version>   builds the release version and packs a portable zip into build/
# Only committed files of game/ are packed, never the config, scores or songs of a test copy.
set -e
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DLL_DIR="${DLL_DIR:-/d/Games/UltraStar Deluxe}"
NAME="UltraStarDeluxe-Encore-${1:?version missing}-win64-portable"
cd "$ROOT"
[ -z "$(git status --porcelain)" ] || { echo "commit your changes first"; exit 1; }
STAGE="$ROOT/build/package/$NAME"
rm -rf "$ROOT/build/package"; mkdir -p "$STAGE"
rm -rf "$ROOT/build/fpc-x86_64-win64"
OUT_DIR="$ROOT/build/release" bash tools/dev/build-win.sh
git archive HEAD:game | tar -x -C "$STAGE"
cp "$ROOT/build/release/ultrastardx.exe" "$DLL_DIR"/*.dll "$STAGE"
cp -n "$DLL_DIR"/LICENSE.*.txt "$STAGE" # licenses of the DLLs, some are not in game/
cp README.md ChangeLog.txt LICENSE COPYRIGHT.txt ASSETS.md "$STAGE"
rm -f "$ROOT/build/$NAME.zip"
cd "$ROOT/build/package" && "$(cygpath -u "$SYSTEMROOT")/System32/tar.exe" -a -cf "$(cygpath -m "$ROOT/build/$NAME.zip")" "$NAME"
echo "packed build/$NAME.zip"
