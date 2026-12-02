"""Check failed SS/SSR startup and the actual displayed dnsmasq test status.

Runs production shell functions with external actions stubbed. No core, router,
host firewall, mounted filesystem or network service is started or changed.
"""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

from test_retired_features import CLEANUP, STARTUP, function
from test_routing import ROOT, SOURCE, run_shell


class CoreStartupTests(unittest.TestCase):
    def start(self, node_type, udp, core_exit, action="restart", enabled="1"):
        # Keep production apply_ss, start_ss_redir and close_in_five; replace all
        # filesystem/network helpers invoked by apply_ss and its failure cleanup.
        names = set(CLEANUP + STARTUP) - {"start_ss_redir", "load_nat", "start_dns"}
        helpers = "\n".join(f"{name}(){{ :; }}" for name in names)
        # These tests isolate the synchronous launch return-code contract.
        # Real process/socket readiness is exercised by test_core_readiness.
        # Redirect the production PID file before running its stale-file cleanup.
        redir = function("start_ss_redir").replace("/var/run/shadowsocks.pid", '"${LOG}.pid"')
        body = helpers + "\n" + redir + "\n" + function("close_in_five") + r'''
ss_wait_core_ready(){ :; }
echo_date(){ printf '%s\n' "$*"; }
ps(){ :; }
nvram(){ :; }
ss_arg(){ :; }
start_haveged(){ :; }
ss-redir(){ printf 'CORE=ss-redir ARGS=%s EXIT=%s\n' "$*" "$CORE_EXIT" >> "$LOG"; return "$CORE_EXIT"; }
rss-redir(){ printf 'CORE=rss-redir ARGS=%s EXIT=%s\n' "$*" "$CORE_EXIT" >> "$LOG"; return "$CORE_EXIT"; }
load_nat(){ echo LOAD_NAT >> "$LOG"; }
start_dns(){ echo START_DNS >> "$LOG"; }
disable_ss(){ printf 'DISABLE_SS ENABLE=%s\n' "${DB[ss_basic_enable]}" >> "$LOG"; }
set_lock(){ :; }
unset_lock(){ echo UNLOCK >> "$LOG"; }
set_ulimit(){ :; }
write_numbers(){ :; }
logger(){ :; }
LOG_FILE="$LOG"
'''
        body += "(\n" + SOURCE[SOURCE.index("case $ACTION in\n"):] + '\n)\nprintf "CALLER_EXIT=%s\\n" "$?"\n'
        return run_shell(body, values={"ss_basic_type": node_type, "ss_basic_server": "example.com",
                                       "mangle": udp, "CONFIG_FILE": "/tmp/test-ss.json", "CORE_EXIT": core_exit,
                                       "ACTION": action, "ss_basic_enable": enabled})

    def test_failed_ss_and_ssr_never_install_rules_or_report_success(self):
        for node_type in ("0", "1"):
            for udp in ("", "1"):
                with self.subTest(node_type=node_type, udp=udp):
                    output, log = self.start(node_type, udp, "1")
                    self.assertIn("EXIT=1", log)
                    self.assertIn("DISABLE_SS ENABLE=0", log)
                    self.assertNotIn("LOAD_NAT", log)
                    self.assertNotIn("START_DNS", log)
                    self.assertNotIn("启动完毕", output)
                    self.assertIn("CALLER_EXIT=1", output)
                    self.assertEqual(log.splitlines().count("UNLOCK"), 1)

    def test_successful_ss_and_ssr_continue_with_original_tcp_udp_arguments(self):
        for node_type in ("0", "1"):
            for udp in ("", "1"):
                with self.subTest(node_type=node_type, udp=udp):
                    output, log = self.start(node_type, udp, "0")
                    self.assertIn("LOAD_NAT", log)
                    self.assertIn("START_DNS", log)
                    self.assertNotIn("DISABLE_SS", log)
                    self.assertIn("启动完毕", output)
                    self.assertIn("CALLER_EXIT=0", output)
                    core = next(line for line in log.splitlines() if line.startswith("CORE="))
                    self.assertEqual(" -u " in core, udp == "1")

    def test_all_start_entries_propagate_rejected_retired_node(self):
        for action in ("start", "restart", ""):
            with self.subTest(action=action):
                output, log = self.start("2", "", "0", action=action)
                self.assertIn("CALLER_EXIT=1", output)
                self.assertIn("UNLOCK", log)
                self.assertNotIn("LOAD_NAT", log)
                self.assertNotIn("CORE=", log)
                self.assertNotIn("Across the Great Wall", output + log)

    def test_start_and_default_preserve_core_success_or_failure_status(self):
        for action in ("start", ""):
            for code, expected in (("0", "0"), ("127", "1")):
                with self.subTest(action=action, core_exit=code):
                    output, log = self.start("0", "1", code, action=action)
                    self.assertIn(f"CALLER_EXIT={expected}", output)
                    self.assertEqual("LOAD_NAT" in log, code == "0")
                    self.assertEqual(log.splitlines().count("UNLOCK"), 1)

    def test_stop_and_disabled_start_still_return_success(self):
        for action, enabled in (("stop", "1"), ("start", "0"), ("", "0")):
            with self.subTest(action=action, enabled=enabled):
                output, log = self.start("0", "", "0", action=action, enabled=enabled)
                self.assertIn("CALLER_EXIT=0", output)
                self.assertIn("UNLOCK", log)
                self.assertNotIn("LOAD_NAT", log)
                self.assertNotIn("CORE=", log)


class DnsmasqDiagnosticTests(unittest.TestCase):
    def test_enabled_xray_report_reaches_web_log_with_process_and_route_sections(self):
        sources = ROOT / "shadowsocks/scripts"
        with tempfile.TemporaryDirectory() as folder:
            base = Path(folder)
            bin_dir = base / "bin"
            bin_dir.mkdir()
            for tool in ("awk", "cat", "cut", "date", "dirname", "grep", "head", "mkdir",
                         "mv", "rm", "sed", "tee", "wc"):
                (bin_dir / tool).symlink_to(shutil.which(tool))
            def executable(name, content):
                path = bin_dir / name
                path.write_text("#!/bin/sh\n" + content + "\n")
                path.chmod(0o755)
            executable("dbus", """case "$2" in
                ss_runtime_diag_request) echo 12-34;;
                ss_basic_enable) echo 1;;
                ss_basic_type|ss_foreign_dns) echo 3;;
                ss_basic_mode|ss_basic_udp_sync) echo 2;;
                *_version) echo fixture;;
                esac""")
            executable("pidof", '[ "$1" = xray ] && echo 9672')
            for tool in ("iptables", "ip", "netstat", "mount", "ps", "dnsmasq"):
                executable(tool, 'echo "fixture $0 $*"')
            (base / "ss_compat.sh").write_bytes((sources / "ss_compat.sh").read_bytes())
            (base / "version").write_text("test\n")
            (base / "v2ray_log.log").write_text("".join(f"xray-err-line-{i}\n" for i in range(1, 26)))
            script = (sources / "ss_proc_status.sh").read_text().replace(
                "/tmp/", folder + "/").replace("/koolshare/ss/version", str(base / "version")).replace(
                "/koolshare/bin/dnsmasq", str(bin_dir / "dnsmasq"))
            path = base / "ss_proc_status.sh"
            path.write_text(script)
            result = subprocess.run(["/bin/bash", str(path)], cwd=base, env={**os.environ, "PATH": str(bin_dir)},
                                    text=True, capture_output=True, timeout=15)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertNotIn("not found", result.stdout + result.stderr)
            self.assertIn("pid：9672", result.stdout)
            self.assertIn("ip rule / table 310", result.stdout)
            self.assertIn("④ 内核瓶颈与 Xray 运行观测", result.stdout)
            self.assertIn("conntrack 占用：", result.stdout)
            self.assertIn("Broadcom CTF/FA：", result.stdout)
            self.assertIn("xray-err-line-25", result.stdout)
            self.assertNotIn("xray-err-line-5", result.stdout)
            self.assertEqual(result.stdout.splitlines()[-1], "SS_DIAG_END 12-34")

    def test_command_log_stream_on_firmware_without_mktemp_or_cksum(self):
        scripts = ROOT / "shadowsocks/scripts"
        with tempfile.TemporaryDirectory() as folder:
            base = Path(folder)
            stub = base / "bin"
            stub.mkdir()
            for tool in ("dirname", "mkdir", "tee", "mv", "rm"):
                (stub / tool).symlink_to(Path("/usr/bin") / tool)
            (base / "ss_compat.sh").write_bytes((scripts / "ss_compat.sh").read_bytes())
            report = base / "last.log"
            script = (scripts / "ss_proc_status.sh").read_text().replace(
                "/tmp/ss_proc_status.log", str(report)).replace("/tmp/ss_proc_status", str(base / "job"))
            (base / "ss_proc_status.sh").write_text(script)
            (stub / "dbus").write_text("#!/bin/sh\ncase \"$1:$2\" in\n"
                "get:ss_runtime_diag_request) echo 123-4;;\n"
                "get:ss_basic_enable) [ \"$FAIL\" = 0 ] && echo 0;;\n*) exit 1;;\nesac\n")
            (stub / "dbus").chmod(0o755)
            for failure, marker in (("0", "SS_DIAG_END"), ("1", "SS_DIAG_ERROR")):
                result = subprocess.run(["/bin/sh", str(base / "ss_proc_status.sh")], cwd=base,
                    env={**os.environ, "PATH": str(stub), "FAIL": failure}, capture_output=True, text=True)
                self.assertEqual(result.stderr, "")
                self.assertEqual(result.stdout.splitlines()[0], "SS_DIAG 123-4")
                self.assertIn(marker + " 123-4", result.stdout.splitlines())
                self.assertEqual(report.read_text(), result.stdout + "XU6J03M6\n")
                self.assertEqual(report.stat().st_mode & 0o777, 0o600)

    def test_display_keeps_real_success_and_failure_exit_codes(self):
        source = (ROOT / "shadowsocks/scripts/ss_proc_status.sh").read_text(encoding="utf-8")
        start = source.index('\techo "  fastlookup 与当前配置兼容性实测（--test）："')
        end = source.index('\n\techo\n', start)
        fragment = source[start:end].replace("/koolshare/bin/dnsmasq", "mock_dnsmasq")
        for code in (0, 1, 2, 127):
            with self.subTest(code=code):
                script = f"mock_dnsmasq(){{ echo diagnostic-{code} >&2; return {code}; }}\n"
                script += "check_fragment(){\n" + fragment + "\n}\ncheck_fragment\n"
                result = subprocess.run(["sh"], input=script, text=True, capture_output=True, timeout=5)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(f"diagnostic-{code}", result.stdout)
                self.assertIn(f"exit={code} ", result.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
