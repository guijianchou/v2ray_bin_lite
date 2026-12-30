#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
CACHE=${EMU_CACHE:-"$ROOT/tests/emu/.cache"}
STAGE="$CACHE/root"
rm -rf "$STAGE"
mkdir -p "$STAGE"
tar -xzf "$CACHE/alpine-minirootfs-armv7.tar.gz" -C "$STAGE"

# Alpine ipset + libmnl
mkdir -p "$CACHE/apk-ipset" "$CACHE/apk-mnl"
tar -xzf "$CACHE/apks/ipset.apk" -C "$CACHE/apk-ipset"
tar -xzf "$CACHE/apks/libmnl.apk" -C "$CACHE/apk-mnl"
cp -a "$CACHE/apk-ipset/usr/sbin/ipset" "$STAGE/sbin/ipset" 2>/dev/null || cp -a "$CACHE/apk-ipset/usr/sbin/ipset" "$STAGE/usr/sbin/ipset"
mkdir -p "$STAGE/usr/lib" "$STAGE/lib"
cp -a "$CACHE/apk-mnl/usr/lib/libmnl.so"* "$STAGE/usr/lib/" 2>/dev/null || true

# uClibc runtime for the packaged Merlin binaries
cp -a "$CACHE/runtime/lib/." "$STAGE/lib/"

# Guest kernel modules for ipset
KREL=6.1.0-50-armmp
mkdir -p "$STAGE/lib/modules"
for m in nfnetlink ip_set ip_set_hash_net; do
	src=$(find "$CACHE/deb/lib/modules/$KREL" -name "${m}.ko" | head -n 1)
	[ -n "$src" ] && cp "$src" "$STAGE/lib/modules/${m}.ko"
done

mkdir -p "$STAGE/emu/bin" "$STAGE/emu/plugin/rules" "$STAGE/emu/maps"
cp "$CACHE/emu_net" "$STAGE/emu/bin/emu_net"
cp "$ROOT/shadowsocks/bin/chinadns-ng" "$ROOT/shadowsocks/bin/dns2socks" "$ROOT/shadowsocks/bin/dnsmasq" "$STAGE/emu/bin/"
cp "$ROOT/shadowsocks/ss/ssconfig.sh" "$STAGE/emu/plugin/ssconfig.sh"
cp "$ROOT/shadowsocks/ss/rules/cdn.txt" "$ROOT/shadowsocks/ss/rules/gfwlist.conf" "$ROOT/shadowsocks/ss/rules/chnroute.txt" "$STAGE/emu/plugin/rules/"
cp "$ROOT/tests/emu/maps/"*.map "$STAGE/emu/maps/"
cp "$ROOT/tests/emu/guest/launch_stack.sh" "$ROOT/tests/emu/guest/stop_stack.sh" "$ROOT/tests/emu/guest/run_matrix.sh" "$STAGE/emu/"
cp "$ROOT/tests/emu/guest/init" "$STAGE/init"
chmod +x "$STAGE/init" "$STAGE/emu/"*.sh "$STAGE/emu/bin/"*

( cd "$STAGE" && find . | cpio -o -H newc 2>/dev/null | gzip -9 ) > "$CACHE/initramfs.cpio.gz"
echo "rootfs $CACHE/initramfs.cpio.gz"
