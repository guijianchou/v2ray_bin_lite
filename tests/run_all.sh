#!/bin/sh
# Single entry point for the offline plugin test suite.
# Usage: tests/run_all.sh [--quick]
#   --quick  run only the Xray/UDP-focused modules added for this suite
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cd "$ROOT"
export PYTHONDONTWRITEBYTECODE=1
export PYTHONPATH="$ROOT/tests${PYTHONPATH:+:$PYTHONPATH}"
if [ -x /tmp/agent-bin/qemu-arm ]; then
	PATH="/tmp/agent-bin:$PATH"
	export PATH
elif command -v qemu-arm-static >/dev/null 2>&1 && ! command -v qemu-arm >/dev/null 2>&1; then
	mkdir -p /tmp/v2ray-qemu-bin
	ln -sf "$(command -v qemu-arm-static)" /tmp/v2ray-qemu-bin/qemu-arm
	PATH="/tmp/v2ray-qemu-bin:$PATH"
	export PATH
fi

QUICK=0
[ "${1:-}" = "--quick" ] && QUICK=1

echo "== static shell =="
python3 -m unittest tests.test_static_shell_busybox -v

if [ "$QUICK" = 1 ]; then
	echo "== Xray / UDP focused modules =="
	python3 -m unittest \
		tests.test_xray_vless_reality_udp \
		tests.test_xray_reality_fields \
		tests.test_udp_chn_apply_teardown \
		tests.test_udp_restart_matrix \
		tests.test_quic_policy_and_stalls \
		tests.test_dns_xray_path \
		tests.test_dns_timeout_and_udp_faults \
		tests.test_xray_local_runtime \
		tests.test_ash_apply_robustness \
		tests.test_dump_replay_detail \
		-v
	exit $?
fi

echo "== python unittest discover =="
python3 -m unittest discover -s tests -v

echo "== UI checks =="
if command -v node >/dev/null 2>&1; then
	node tests/test_ui.cjs
	node tests/test_ui_save.cjs
	node tests/test_ui_socks5.cjs
else
	echo "node not found; skipped UI checks"
fi
