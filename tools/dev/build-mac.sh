#!/usr/bin/env bash
# build-mac.sh   run on a Mac with Apple Silicon, in a clone of this repository
# Repeats the job "Build for MacOS" of .github/workflows/main.yml and puts the disk image into build/dist.
# The compiler and the libraries are only built the first time.
# Needs Xcode and from Homebrew: fpc nasm ninja automake autoconf cmake pkgconf
set -e
cd "$(dirname "$0")/../.."
ROOT="$PWD"
eval "$(/opt/homebrew/bin/brew shellenv)"
export DEPLOYMENT_TARGET_ARM64=11.0 DEPLOYMENT_TARGET_X86_64=10.15
PREFIX="$ROOT/dists/macos/prefix/arm64"
mkdir -p build/dist
VNAME="$(sed "s/+dev$/+dev-$(git rev-parse --short HEAD)/" VERSION)"
step() { echo "### $(date +%H:%M:%S) $*"; }

# meson in an environment of its own, the one of Homebrew brings a python along
if [ ! -x build/venv/bin/meson ]; then
	step meson
	python3 -m venv build/venv
	build/venv/bin/pip install -q meson
fi

step libraries
PATH="$PATH:$ROOT/build/venv/bin" make -C dists/macos ARCH=arm64 MACOSX_DEPLOYMENT_TARGET=$DEPLOYMENT_TARGET_ARM64

if [ ! -f fpc/etc/fpc.cfg ]; then
	step compiler
	SKIP_X86_64=1 INSTALL_PREFIX="$ROOT/fpc" dists/macos/make_fpc.sh
fi

step game
./autogen.sh
./configure \
	--with-fpc="$ROOT/fpc/bin" \
	--with-fpc-cpu-target=aarch64 \
	--with-macos-deployment-target=$DEPLOYMENT_TARGET_ARM64 \
	--with-opencv \
	--with-libprojectM \
	PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig" \
	CMAKE_PREFIX="$PREFIX"
make macos-standalone-app

step "disk image"
OUT="build/dist/UltraStarDeluxe-mac-ARM-$VNAME.dmg"
if [ -d "/Volumes/UltraStar Deluxe" ]; then
	# make macos-dmg needs this name, which is in use: pack the same content without mounting it
	rm -rf build/dmg "$OUT"
	mkdir -p build/dmg/Licenses
	cp -R "UltraStar Deluxe.app" build/dmg/
	ln -s /Applications build/dmg/Applications
	find game -name 'LICENSE.*' -maxdepth 1 -exec cp {} build/dmg/Licenses \;
	hdiutil create -srcfolder build/dmg -fs HFS+ -volname "UltraStar Deluxe" -format UDBZ "$OUT"
else
	make macos-dmg
	mv "UltraStar Deluxe.dmg" "$OUT"
fi
step "done: $OUT"
