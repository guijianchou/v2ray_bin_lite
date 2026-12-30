#!/bin/sh
# Download the ARM guest artifacts used by tests/emu/run.sh.
# Artifacts stay under tests/emu/.cache and are not committed.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
CACHE=${EMU_CACHE:-"$ROOT/tests/emu/.cache"}
mkdir -p "$CACHE/apks" "$CACHE/tc" "$CACHE/deb" "$CACHE/root"

need() { command -v "$1" >/dev/null 2>&1 || { echo "missing $1" >&2; exit 1; }; }
need curl
need tar
need qemu-system-arm

TC_URL=https://toolchains.bootlin.com/downloads/releases/toolchains/armv7-eabihf/tarballs/armv7-eabihf--uclibc--stable-2024.02-1.tar.bz2
KREL=6.1.0-50-armmp
KDEB=linux-image-${KREL}_6.1.176-1_armhf.deb
KURL=https://deb.debian.org/debian/pool/main/l/linux/$KDEB
ALPINE=https://dl-cdn.alpinelinux.org/alpine/v3.20/releases/armv7/alpine-minirootfs-3.20.10-armv7.tar.gz
APK=https://dl-cdn.alpinelinux.org/alpine/v3.20/main/armv7

fetch() {
	url=$1 dest=$2
	[ -s "$dest" ] && return 0
	echo "fetch $url"
	curl -fL --retry 4 --retry-delay 2 -o "$dest.part" "$url"
	mv "$dest.part" "$dest"
}

fetch "$TC_URL" "$CACHE/toolchain.tar.bz2"
fetch "$KURL" "$CACHE/$KDEB"
fetch "$ALPINE" "$CACHE/alpine-minirootfs-armv7.tar.gz"
fetch "$APK/ipset-7.21-r2.apk" "$CACHE/apks/ipset.apk"
fetch "$APK/libmnl-1.0.5-r2.apk" "$CACHE/apks/libmnl.apk"

if [ ! -x "$CACHE/tc/bin/arm-linux-gcc" ] && [ ! -x "$CACHE/gcc" ]; then
	tar -xjf "$CACHE/toolchain.tar.bz2" -C "$CACHE/tc"
fi
GCC=$(find "$CACHE/tc" -name 'arm-buildroot-linux-uclibcgnueabihf-gcc' | head -n 1)
SYSROOT=$(find "$CACHE/tc" -type d -name sysroot | head -n 1)
[ -n "$GCC" ] && [ -x "$GCC" ] && [ -n "$SYSROOT" ]

mkdir -p "$CACHE/runtime/lib"
# Copy real loader/libc, not dangling soname links alone.
cp -L "$SYSROOT/lib/ld-uClibc.so.0" "$CACHE/runtime/lib/ld-uClibc.so.0"
cp -L "$SYSROOT/lib/libc.so.0" "$CACHE/runtime/lib/libc.so.0"
# dns2socks asks for libpthread.so.0; this uClibc build exports pthread from libc.
ln -sfn libc.so.0 "$CACHE/runtime/lib/libpthread.so.0"

"$GCC" -O2 -static -o "$CACHE/emu_net" "$ROOT/tests/emu/helper/emu_net.c"

if [ ! -f "$CACHE/vmlinuz" ]; then
	dpkg-deb -x "$CACHE/$KDEB" "$CACHE/deb"
	cp "$CACHE/deb/boot/vmlinuz-$KREL" "$CACHE/vmlinuz"
fi

echo "setup ok cache=$CACHE"
