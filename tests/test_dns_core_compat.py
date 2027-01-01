"""Run production DNS startup with core/helper launches recorded, not executed."""
from pathlib import Path
import re
import shlex
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "shadowsocks/ss/ssconfig.sh").read_text()


def function(name):
    return re.search(r"(?ms)^" + re.escape(name) + r"\(\)\s*\{.*?^\}", SOURCE)[0]


class DnsCoreCompatibilityTests(unittest.TestCase):
    def start(self, node_type, ss2022="", dns="7", mode="2", extra_env=None, wait_rc=0):
        script = "\n".join(function(name) for name in (
            "ss_dns_normalize_mode", "ss_dns_mode_label", "ss_dns_launch", "start_dns", "start_sslocal", "get_type_name",
        ))
        script += r'''
declare -A DB
dbus(){
  case "$1" in
    set) DB[${2%%=*}]=${2#*=} ;;
    get) printf '%s' "${DB[$2]}" ;;
    *) echo "Unexpected DBus action: $*" >&2; return 99 ;;
  esac
}
echo_date(){ :; }
ss_process_start_time(){ echo 100; }
ss_wait_core_ready(){ return "${WAIT_RC:-0}"; }
dns2socks(){ printf 'dns2socks %s\n' "$*" >> "$LOG"; }
ss-local(){ printf 'ss-local %s\n' "$*" >> "$LOG"; }
rss-local(){ printf 'rss-local %s\n' "$*" >> "$LOG"; }
ss-tunnel(){ printf 'ss-tunnel %s\n' "$*" >> "$LOG"; }
rss-tunnel(){ printf 'rss-tunnel %s\n' "$*" >> "$LOG"; }
naive(){ printf 'naive %s\n' "$*" >> "$LOG"; }
DNSF_PORT=7913
DNSC_PORT=53
ss_dns_china=1
ss_dns2socks_user=8.8.8.8:53
ss_sstunnel_user=8.8.8.8:53
CONFIG_FILE=/tmp/test-ss.json
NAIVE2_CONFIG_FILE=/tmp/test-naive2.json
'''
        settings = {"ss_basic_type": node_type, "SS2022": ss2022, "ss_foreign_dns": dns,
                    "ss_basic_mode": mode, "ss_basic_trojan_binary": "Trojan", "WAIT_RC": str(wait_rc)}
        if extra_env:
            settings.update(extra_env)
        script += "\n".join(f"{key}={shlex.quote(value)}" for key, value in settings.items())
        with tempfile.TemporaryDirectory() as temporary:
            log = Path(temporary, "commands")
            script += f"\nLOG={shlex.quote(str(log))}\n"
            script += 'start_dns; rc=$?\nwait\nprintf "RC=%s\\nRUNTIME=%s\\nSAVED=%s\\n" "$rc" "$ss_foreign_dns" "${DB[ss_foreign_dns]}"\n'
            result = subprocess.run(["bash"], input=script, capture_output=True, text=True, timeout=5)
            commands = log.read_text().splitlines() if log.exists() else []
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, "")
        state = dict(line.split("=", 1) for line in result.stdout.splitlines())
        return state, commands

    def test_ss2022_with_old_dns_seven_starts_fallback_on_existing_socks(self):
        state, commands = self.start("3", ss2022="Y")
        self.assertEqual(state, {"RC": "0", "RUNTIME": "3", "SAVED": "3"})
        self.assertEqual(commands, ["dns2socks 127.0.0.1:23456 8.8.8.8:53 127.0.0.1:7913"])

    def test_ordinary_xray_keeps_its_generated_internal_dns(self):
        for ss2022 in ("", "N"):
            with self.subTest(ss2022=ss2022):
                state, commands = self.start("3", ss2022=ss2022)
                self.assertEqual(state, {"RC": "0", "RUNTIME": "7", "SAVED": ""})
                self.assertEqual(commands, [])

    def test_trojan_keeps_existing_dns2socks_fallback(self):
        state, commands = self.start("4")
        self.assertEqual(state, {"RC": "0", "RUNTIME": "3", "SAVED": "3"})
        self.assertEqual(commands, ["dns2socks 127.0.0.1:23456 8.8.8.8:53 127.0.0.1:7913"])

    def test_ss2022_already_using_dns2socks_starts_exactly_once(self):
        state, commands = self.start("3", ss2022="Y", dns="3")
        self.assertEqual(state["RUNTIME"], "3")
        self.assertEqual(commands, ["dns2socks 127.0.0.1:23456 8.8.8.8:53 127.0.0.1:7913"])

    def test_home_mode_preserves_direct_dns(self):
        state, commands = self.start("3", ss2022="Y", mode="6")
        self.assertEqual(state, {"RC": "0", "RUNTIME": "8", "SAVED": "8"})
        self.assertEqual(commands, [])

    def test_ss_tunnel_falls_back_for_ssr_naive_and_simple_obfs_and_runs_for_plain_ss(self):
        state, commands = self.start("1", dns="4")
        self.assertEqual(state, {"RC": "0", "RUNTIME": "3", "SAVED": "3"})
        self.assertFalse(any("rss-tunnel" in c for c in commands))
        self.assertTrue(any(c.startswith("rss-local ") for c in commands))
        self.assertTrue(any(c.startswith("dns2socks ") for c in commands))

        state, commands = self.start("5", dns="4")
        self.assertEqual(state, {"RC": "0", "RUNTIME": "3", "SAVED": "3"})
        self.assertTrue(any(c.startswith("naive ") for c in commands))
        self.assertTrue(any(c.startswith("dns2socks ") for c in commands))

        state, commands = self.start("0", dns="4", extra_env={"ss_basic_ss_v2ray_plugin": "2"})
        self.assertEqual(state, {"RC": "0", "RUNTIME": "3", "SAVED": "3"})
        self.assertFalse(any(c.startswith("ss-tunnel ") for c in commands))

        state, commands = self.start("0", dns="4", extra_env={"ss_basic_ss_v2ray_plugin": "0"})
        self.assertEqual(state, {"RC": "0", "RUNTIME": "4", "SAVED": ""})
        self.assertTrue(any(c.startswith("ss-tunnel ") for c in commands))

    def test_dns_listener_readiness_failure_aborts_start_dns(self):
        state, _ = self.start("3", dns="3", wait_rc=1)
        self.assertEqual(state["RC"], "1")


if __name__ == "__main__":
    unittest.main(verbosity=2)
