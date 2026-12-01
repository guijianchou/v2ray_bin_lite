"""Linux/WSL: exercise the complete core update chain without network/router I/O.

Downloads and router commands are mocked. The updater, main stop function and
main startup-failure cleanup execute their production bodies in a temporary tree.
"""

from pathlib import Path
import re
import shlex
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
UPDATER = (ROOT / "shadowsocks/scripts/ss_v2ray_xray.sh").read_text()
MAIN = (ROOT / "shadowsocks/ss/ssconfig.sh").read_text()


def function(source, name):
    return re.search(r"(?ms)^" + re.escape(name) + r"\(\)\s*\{.*?^\}", source)[0]


MOCKS = r'''
declare -A DB
DB[ss_basic_enable]=$ss_basic_enable
DB[ss_binary_update]=2
echo_date(){ :; }
sleep(){ :; }
pidof(){ return 1; }
nvram(){ :; }
unset_lock(){ :; }
dbus(){
    printf 'DBUS %s\n' "$*" >> "$TRACE"
    case "$1" in
        set) DB[${2%%=*}]=${2#*=} ;;
        remove) unset 'DB[$2]' ;;
        *) echo "Unexpected dbus call: $*" >&2; return 97 ;;
    esac
    return 0
}
versioncmp(){ echo 1; }
curlxx(){
    [ "$SCENARIO" != download_failure ] || return 22
    if [ "$1" = -o ]; then
        cp "$DOWNLOAD_BIN" "$2"
    else
        case "$1" in
            */latest.txt) echo v26.6.1 ;;
            */md5sum.txt) md5sum "$DOWNLOAD_BIN" | awk '{print $1 "  xray"}' ;;
            *) echo "Unexpected download: $*" >&2; return 98 ;;
        esac
    fi
}
mv(){
    printf 'REPLACE\n' >> "$TRACE"
    [ "$SCENARIO" != replace_failure ] || return 1
    command mv "$@"
}
flush_nat(){ printf 'FLUSH_NAT\n' >> "$TRACE"; echo direct > "$RULE_STATE"; }
restore_conf(){ printf 'RESTORE_DNS\n' >> "$TRACE"; }
restart_dnsmasq(){ printf 'RESTART_DNS\n' >> "$TRACE"; }
kill_process(){ :; }
remove_ss_trigger_job(){ :; }
remove_ss_reboot_job(){ :; }
umount_dnsmasq_now(){ :; }
kill_cron_job(){ :; }
sh(){
    [ "$1" = /koolshare/ss/ssconfig.sh ] || { echo "Unexpected script: $*" >&2; return 99; }
    printf 'MAIN %s\n' "$2" >> "$TRACE"
    case "$2" in
        stop) ( disable_ss ) ;;
        restart)
            if [ "$SCENARIO" = restart_failure ]; then
                # This is the actual main startup-failure cleanup, in its own process.
                ( close_in_five )
            else
                echo proxy > "$RULE_STATE"
                printf 'MAIN_STARTED\n' >> "$TRACE"
            fi
            ;;
        *) return 99 ;;
    esac
}
'''


class CoreUpdateLifecycleTests(unittest.TestCase):
    def run_update(self, scenario, *, enabled=True):
        names = ("get_bin_version", "refresh_bin_version", "get_latest_version", "get_latest_version_backup",
                 "update_now", "check_md5sum", "install_binary", "move_binary")
        body = "\n".join(function(UPDATER, name) for name in names)
        tail = UPDATER[UPDATER.index('\necho_date "====', UPDATER.index('\nmove_binary(){')):]
        cleanup = "\n".join(function(MAIN, name) for name in ("disable_ss", "close_in_five"))
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            (folder / "installed").mkdir()
            old = folder / "installed/xray"
            old.write_text('#!/bin/sh\necho "Xray 0.0.1"\n')
            old.chmod(0o755)
            download = folder / "new-core"
            download.write_text('#!/bin/sh\necho "Xray 26.6.1"\n')
            (folder / "rules").write_text("proxy\n" if enabled else "direct\n")
            body = body.replace("/koolshare/bin", str(folder / "installed"))
            body = body.replace("/tmp/${core_bin}", str(folder / "work") + "/${core_bin}")
            (folder / "work").mkdir()
            settings = {
                "TRACE": str(folder / "trace"), "RULE_STATE": str(folder / "rules"),
                "DOWNLOAD_BIN": str(download), "SCENARIO": scenario,
                "ss_basic_enable": "1" if enabled else "0", "core_bin": "xray", "url_main": "mock://xray",
            }
            source = "\n".join(f"{key}={shlex.quote(value)}" for key, value in settings.items())
            source += "\n" + cleanup + "\n" + MOCKS + "\n" + body + tail
            result = subprocess.run(["bash"], input=source, text=True, capture_output=True, timeout=10)
            self.assertEqual(result.stderr, "")
            trace = (folder / "trace").read_text().splitlines()
            rules = (folder / "rules").read_text().strip()
            binary = old.read_text()
        self.assertEqual(result.stdout.count("XU6J03M6"), 1)
        self.assertEqual(trace[-1], "DBUS remove ss_binary_update")
        return result.returncode, trace, rules, binary

    def test_success_restarts_through_main_after_replacing_binary(self):
        code, trace, rules, binary = self.run_update("success")
        self.assertEqual(code, 0)
        self.assertLess(trace.index("MAIN stop"), trace.index("REPLACE"))
        self.assertLess(trace.index("REPLACE"), trace.index("MAIN restart"))
        self.assertIn("MAIN_STARTED", trace)
        self.assertEqual(rules, "proxy")
        self.assertIn("26.6.1", binary)

    def test_failed_restart_runs_real_main_cleanup_and_propagates_failure(self):
        code, trace, rules, _ = self.run_update("restart_failure")
        self.assertEqual(code, 1)
        self.assertIn("MAIN restart", trace)
        self.assertEqual(trace.count("FLUSH_NAT"), 2)
        self.assertEqual(trace.count("RESTORE_DNS"), 2)
        self.assertIn("DBUS set ss_basic_enable=0", trace)
        self.assertNotIn("MAIN_STARTED", trace)
        self.assertEqual(rules, "direct")

    def test_failed_replacement_leaves_stopped_rules_and_does_not_restart(self):
        code, trace, rules, binary = self.run_update("replace_failure")
        self.assertEqual(code, 1)
        self.assertIn("MAIN stop", trace)
        self.assertNotIn("MAIN restart", trace)
        self.assertEqual(rules, "direct")
        self.assertIn("DBUS set ss_basic_enable=0", trace)
        self.assertIn("0.0.1", binary)

    def test_disabled_plugin_stays_disabled_after_successful_update(self):
        code, trace, rules, binary = self.run_update("success", enabled=False)
        self.assertEqual(code, 0)
        self.assertFalse(any(line.startswith("MAIN ") for line in trace))
        self.assertEqual(rules, "direct")
        self.assertIn("26.6.1", binary)

    def test_download_failure_preserves_running_service(self):
        code, trace, rules, binary = self.run_update("download_failure")
        self.assertEqual(code, 1)
        self.assertFalse(any(line.startswith("MAIN ") for line in trace))
        self.assertNotIn("REPLACE", trace)
        self.assertEqual(rules, "proxy")
        self.assertIn("0.0.1", binary)


if __name__ == "__main__":
    unittest.main()
