#!/usr/bin/env bash
# run-script.sh <game dir> <script> [timeout s] [extra game args]   runs a UDevDriver script and prints its log
D="$(cd "$1" && pwd)"; S="$(cygpath -m "$(realpath "$2")")"; T="${3:-60}"; shift 3 2>/dev/null
rm -f "$S.out"
cd "$D" && USDX_DEV_SCRIPT="$S" timeout "$T" ./ultrastardx.exe "$@"; R=$?
cat "$S.out" 2>/dev/null; echo "exit $R"
grep -iE "error|exception|critical" "$D/Error.log" 2>/dev/null | sort | uniq -c | sort -rn | head -12
