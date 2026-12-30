#!/usr/bin/env bash
# Fast local Windows x64 build without MSYS2/autotools (CI uses the real one).
#   FPC_DIR   Free Pascal 3.2.4 incl. the win64 cross compiler
#   DLL_DIR   folder with the DLLs of an official USDX release (read only)
#   OUT_DIR   runnable copy of the game (assets + exe + DLLs)
# usage: build-win.sh [debug|dev]   (dev adds the test driver, see UDevDriver.pas)
set -e
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
FPC_DIR="${FPC_DIR:-/d/dev/tools/fpc}"
DLL_DIR="${DLL_DIR:-/d/Games/UltraStar Deluxe}"
OUT_DIR="${OUT_DIR:-$ROOT/build/play}"
UNITS="$ROOT/build/fpc-x86_64-win64"
MODE="-WG"; [ "$1" = debug ] && MODE="-dDEBUG_MODE"
[ "$1" = dev ] && { MODE="-WC -dDEVDRIVER"; UNITS="$UNITS-dev"; }
mkdir -p "$UNITS" "$OUT_DIR"
cmp -s "$ROOT/tools/dev/config-win-prebuilt.inc" "$ROOT/src/config-win.inc" || cp "$ROOT/tools/dev/config-win-prebuilt.inc" "$ROOT/src/config-win.inc"
BIN="$FPC_DIR/bin/i386-win32"
W() { cygpath -m "$1"; }
cd "$ROOT/src"
export MSYS2_ARG_CONV_EXCL="*"  # D:/ paths are already native
compile() {
  PATH="$BIN:$PATH" "$BIN/ppcrossx64.exe" -n "@$(W "$BIN/fpc.cfg")" -Twin64 -Si -Sg- -Sc- -v0Bewn -Ciro -gl -Xs- -O2 -OoNOSTACKFRAME $MODE "$@" \
    -Fu. -Fubase -Fumedia -Fumenu -Fuscreens -Fuscreens/controllers -Fuscreens/views -FuwebSDK -Fulua -Fuplugins "-Fl$(W "$DLL_DIR")" "-FU$(W "$UNITS")" "-o$(W "$OUT_DIR")/ultrastardx.exe" ultrastardx.dpr > "$ROOT/build/fpc.log" 2>&1
}
# FPC sometimes crashes on incremental builds of circular units: build from scratch then
if ! compile && { grep -qE "(Error|Fatal): " "$ROOT/build/fpc.log" && ! grep -q "Incompatible types: got .T\|raised exception internally\|Internal error\|Can't find unit" "$ROOT/build/fpc.log" || ! { rm -f "$UNITS"/*.ppu "$UNITS"/*.o; compile; }; }; then
  grep -E " (Error|Fatal): " "$ROOT/build/fpc.log" | head -40; tail -5 "$ROOT/build/fpc.log"; exit 1
fi
unset MSYS2_ARG_CONV_EXCL
cp -ru "$ROOT/game/." "$OUT_DIR"
cp -u "$DLL_DIR"/*.dll "$OUT_DIR"
echo "built $OUT_DIR/ultrastardx.exe"
