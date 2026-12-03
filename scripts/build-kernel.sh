#!/bin/sh
# Build the patched FreeBSD arm64 GENERIC kernel for NAPI2.
#
# Works on FreeBSD (any arch) and on Linux (via tools/build/make.py, needs
# clang/lld/llvm-ar, bmake dependencies: see the FreeBSD handbook / README).
#
# Usage: scripts/build-kernel.sh [workdir]
# Result: <workdir>/kernel
set -eu

REL=15.1-RELEASE
URL=https://download.freebsd.org/releases/arm64/aarch64/$REL
TOP=$(cd "$(dirname "$0")/.." && pwd)
WRK=${1:-$TOP/work}
JOBS=${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || sysctl -n hw.ncpu)}

mkdir -p "$WRK"
cd "$WRK"

sha() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else sha256 -q "$1"; fi; }
get() { if command -v fetch >/dev/null; then fetch -o "$2" "$1"; else curl -fL -o "$2" "$1"; fi; }

[ -f MANIFEST ] || get "$URL/MANIFEST" MANIFEST
[ -f src.txz ] || get "$URL/src.txz" src.txz
want=$(awk '$1=="src.txz"{print $2}' MANIFEST)
[ "$(sha src.txz)" = "$want" ] || { echo "src.txz: sha256 mismatch" >&2; exit 1; }

if [ ! -d usr/src ]; then
	tar -xJf src.txz
	(cd usr/src && for p in "$TOP"/patches/*.patch; do
		echo "applying $(basename "$p")"
		patch -p1 -s < "$p"
	done)
fi

SRC=$WRK/usr/src
export MAKEOBJDIRPREFIX=$WRK/obj
mkdir -p "$MAKEOBJDIRPREFIX"

if [ "$(uname -s)" = FreeBSD ]; then
	make -C "$SRC" -j"$JOBS" TARGET=arm64 TARGET_ARCH=aarch64 kernel-toolchain
	make -C "$SRC" -j"$JOBS" TARGET=arm64 TARGET_ARCH=aarch64 \
	    KERNCONF=GENERIC buildkernel
else
	# Linux: point CROSS_BINDIR at an LLVM install (clang, ld.lld, llvm-ar).
	CROSS_BINDIR=${CROSS_BINDIR:-$(dirname "$(command -v clang)")}
	MK="$SRC/tools/build/make.py --cross-bindir=$CROSS_BINDIR"
	(cd "$SRC" && $MK TARGET=arm64 TARGET_ARCH=aarch64 -j"$JOBS" kernel-toolchain)
	# Newer clang turns new warnings into errors in unrelated code.
	(cd "$SRC" && $MK TARGET=arm64 TARGET_ARCH=aarch64 -j"$JOBS" \
	    KERNCONF=GENERIC WERROR= NO_WERROR=1 -DNO_MODULES buildkernel)
fi

K=$(find "$MAKEOBJDIRPREFIX" -path '*arm64.aarch64/sys/GENERIC/kernel' -type f | head -1)
cp "$K" "$WRK/kernel"
echo "kernel: $WRK/kernel"
sha "$WRK/kernel"
