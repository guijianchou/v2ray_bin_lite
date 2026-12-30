#!/bin/sh
# One-click ARM guest DNS matrix. Manual / optional CI: downloads a kernel and rootfs.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
CACHE=${EMU_CACHE:-"$ROOT/tests/emu/.cache"}
OUT=${EMU_OUT:-"$ROOT/tests/emu/results"}
mkdir -p "$OUT"

if [ "${1:-}" = "--setup-only" ]; then
	"$ROOT/tests/emu/setup.sh"
	exit 0
fi

"$ROOT/tests/emu/setup.sh"
"$ROOT/tests/emu/build_rootfs.sh"

LOG="$OUT/serial.log"
rm -f "$LOG"
# No KVM required. Guest kernel is Debian armmp 6.1, not Merlin 2.6.36.4.
timeout 900 qemu-system-arm -M virt -cpu cortex-a15 -m 512 -smp 1 \
	-nographic -no-reboot \
	-kernel "$CACHE/vmlinuz" \
	-initrd "$CACHE/initramfs.cpio.gz" \
	-append 'console=ttyAMA0 rdinit=/init panic=1' \
	> "$LOG" 2>&1 || true

grep -E '^EMU_' "$LOG" > "$OUT/matrix.txt" || true
echo "wrote $OUT/matrix.txt"
cat "$OUT/matrix.txt"
grep -q '^EMU_DONE' "$LOG"
