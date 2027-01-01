#!/usr/bin/env bash
# build-win-like-github.sh [libs|game|all]
# Repeats the job "Build for Windows" of .github/workflows/main.yml on this machine:
#   libs  builds the DLLs from source (slow, only needed when dists/windows/tasks.sh changes)
#   game  builds the committed state of the game, the installer and the portable zip
# The result is put into build/dist. Works in its own checkout (build/gh), started from Git Bash.
# Needs MSYS2 with the packages listed in the workflow, FPC 3.2.4 (i386 and x86_64) and NSIS 3.05.
set -e
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TOOLS="${TOOLS:-/d/dev/tools}"
MSYS2="${MSYS2:-$TOOLS/msys64}"
FPC="${FPC:-$TOOLS/fpc}"
NSIS="${NSIS:-$TOOLS/nsis}"
WORK="$ROOT/build/gh"
DIST="$ROOT/build/dist"
STEP="${1:-all}"

# Git Bash passes hardly any environment variables to the bash of MSYS2 (cmake then does not know the CPU),
# a Windows program in between avoids that
ucrt() {
	printf "set -e\ncd '%s'\n%s\n" "$WORK" "$1" > "$ROOT/build/gh-step.sh"
	# the git of MSYS2 has its own settings, without this one it takes all line ends for changes
	GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.autocrlf GIT_CONFIG_VALUE_0=true \
	MSYSTEM=UCRT64 cmd //d //c "$(cygpath -w "$MSYS2/usr/bin/bash.exe") -l $(cygpath -m "$ROOT/build/gh-step.sh")"
}

[ -z "$(git -C "$ROOT" status --porcelain)" ] || { echo "commit your changes first, only the committed state is built"; exit 1; }
REV="$(git -C "$ROOT" rev-parse HEAD)"
[ -e "$WORK/.git" ] || git -C "$ROOT" worktree add --detach "$WORK" "$REV"
# start as clean as a new checkout, but keep the libraries
git -C "$WORK" checkout -q --force --detach "$REV"
git -C "$WORK" clean -qfdx -e dists/windows/deps -e dists/windows/prefix
VNAME="$(tr -d '\r' < "$WORK/VERSION" | sed "s/+dev$/+dev-$(git -C "$ROOT" rev-parse --short HEAD)/")"

if [ "$STEP" = libs ] || [ "$STEP" = all ]; then
	ucrt "make -C dists/windows"
fi
[ "$STEP" = libs ] && exit 0

ucrt "touch -d @0 dists/windows/tasks.sh; make -C dists/windows install"
ucrt "
	export PATH=\"\$PATH:$FPC/bin/i386-win32\"
	export FPCCFG='$FPC/bin/i386-win32/fpc.cfg' FPCDIR='$FPC' FPCMAKE='$FPC/bin/i386-win32/fpcmake'
	./autogen.sh
	./configure --with-opencv --with-libprojectM
	make"

cd "$WORK"
find game -maxdepth 1 -name '*.debug' -delete
cp game/*.dll installer/dependencies/dll/
"$NSIS/makensis.exe" -V2 "installer/UltraStar Deluxe.nsi"
mkdir -p "$DIST"
mv installer/dist/UltraStar.Deluxe_*_installer.exe "$DIST/UltraStarDeluxe-windows-installer-$VNAME.exe"
"$(cygpath -u "$SYSTEMROOT")/System32/tar.exe" -a -cf "$(cygpath -m "$DIST/UltraStarDeluxe-windows-portable-$VNAME.zip")" -C "$(cygpath -m "$WORK/game")" .
ls -la "$DIST"
