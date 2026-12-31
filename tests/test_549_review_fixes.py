"""5.4.9 review fixes: Reality fingerprint left as-is (5.4.8 / upstream), custom JSON
Vision/Mux/xudp, plain Vision guard_failed state consistency, cron staggering,
dead-core QUIC fallback, secure update helpers with direct retry & SS_TOOL_END,
and Hy2/AnyTLS preflight checks.
"""
import json
import os
from pathlib import Path
import shlex
import shutil
import socket
import stat
import subprocess
import sys
import tempfile
import textwrap
import unittest

import test_routing as routing
from xray_udp_support import HELPER, ROOT, packaged_jq_prefix, write_manual_config

SCRIPTS = ROOT / "shadowsocks/scripts"


def write_exec(path, content):
    path.write_text(content, encoding="utf-8")
    path.chmod(path.stat().st_mode | stat.S_IEXEC)


class Review549FixesTests(unittest.TestCase):
    def test_reality_empty_none_or_whitespace_fingerprint_written_as_is(self):
        for raw_fp in ("", "none", "   "):
            with self.subTest(fingerprint=raw_fp), tempfile.TemporaryDirectory() as tmp:
                out = Path(tmp) / "v2ray.json"
                cfg = write_manual_config(out, extra={"ss_basic_fingerprint": raw_fp}, quic_auto="1")
                self.assertEqual(cfg["outbounds"][0]["streamSettings"]["realitySettings"]["fingerprint"], raw_fp)
                self.assertEqual(cfg["outbounds"][1]["streamSettings"]["realitySettings"]["fingerprint"], raw_fp)

    def test_tls_empty_or_none_fingerprint_still_omitted(self):
        for raw_fp in ("", "none"):
            with self.subTest(fingerprint=raw_fp), tempfile.TemporaryDirectory() as tmp:
                out = Path(tmp) / "v2ray.json"
                cfg = write_manual_config(
                    out,
                    extra={
                        "ss_basic_v2ray_network_security": "tls",
                        "ss_basic_v2ray_network_flow": "",
                        "ss_basic_quic_auto": "0",
                        "ss_basic_fingerprint": raw_fp,
                    },
                    quic_auto="0",
                )
                tls = cfg["outbounds"][0]["streamSettings"]["tlsSettings"]
                self.assertNotIn("fingerprint", tls)

    def test_custom_json_vision_mux_stripped_xudp_injected_and_reality_fp_kept_as_is(self):
        with tempfile.TemporaryDirectory() as tmp:
            raw = Path(tmp) / "raw.json"
            out = Path(tmp) / "out.json"
            raw.write_text(json.dumps({
                "outbounds": [{
                    "tag": "proxy",
                    "protocol": "vless",
                    "mux": {"enabled": True, "concurrency": 8},
                    "settings": {"vnext": [{
                        "address": "node.example",
                        "port": 443,
                        "users": [{"id": "11111111-1111-4111-8111-111111111111", "encryption": "none", "flow": "xtls-rprx-vision"}]
                    }]},
                    "streamSettings": {
                        "network": "tcp",
                        "security": "reality",
                        "realitySettings": {
                            "serverName": "www.apple.com",
                            "fingerprint": "none",
                            "publicKey": "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
                            "shortId": "a1b2"
                        }
                    }
                }]
            }), encoding="utf-8")
            script = packaged_jq_prefix() + f". {shlex.quote(str(HELPER))}\n"
            script += 'echo_date(){ echo "$*" >&2; }\n'
            script += f"ss_xray_write_custom {shlex.quote(str(raw))} {shlex.quote(str(out))} 23456 1 1 '' 1 23461 23462\n"
            res = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=30)
            self.assertEqual(res.returncode, 0, res.stderr)
            cfg = json.loads(out.read_text(encoding="utf-8"))
            self.assertNotIn("mux", cfg["outbounds"][0])
            self.assertEqual(cfg["outbounds"][0]["streamSettings"]["realitySettings"]["fingerprint"], "none")
            self.assertEqual(cfg["outbounds"][0]["settings"]["vnext"][0]["users"][0]["packetEncoding"], "xudp")
            self.assertEqual(cfg["outbounds"][1]["settings"]["vnext"][0]["users"][0]["packetEncoding"], "xudp")
            self.assertEqual(cfg["outbounds"][1]["streamSettings"]["realitySettings"]["fingerprint"], "none")

    def test_custom_json_tls_ws_host_fallback_and_whitespace_sni_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            ws_ok = Path(tmp) / "ws_ok.json"
            ws_ok.write_text(json.dumps({
                "outbounds": [{
                    "protocol": "vless",
                    "settings": {"vnext": [{"address": "node.example", "port": 443, "users": [{"id": "u", "encryption": "none"}]}]},
                    "streamSettings": {"network": "ws", "security": "tls", "tlsSettings": {"serverName": "  "}, "wsSettings": {"headers": {"Host": "ws.example"}}}
                }]
            }), encoding="utf-8")
            bad_sni = Path(tmp) / "bad_sni.json"
            bad_sni.write_text(json.dumps({
                "outbounds": [{
                    "protocol": "vless",
                    "settings": {"vnext": [{"address": "node.example", "port": 443, "users": [{"id": "u", "encryption": "none"}]}]},
                    "streamSettings": {"network": "tcp", "security": "tls", "tlsSettings": {"serverName": "   "}}
                }]
            }), encoding="utf-8")
            script = packaged_jq_prefix() + f". {shlex.quote(str(HELPER))}\n"
            script += f"ss_xray_validate_custom_outbounds {shlex.quote(str(ws_ok))} || exit 11\n"
            script += f"ss_xray_validate_custom_outbounds {shlex.quote(str(bad_sni))} && exit 12\n"
            script += 'printf "ERR=%s\\n" "$SS_XRAY_CUSTOM_ERR"\n'
            res = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=30)
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            self.assertIn("SNI", res.stdout)

    def test_plain_vision_guard_failed_mode5_avoids_contradictory_text_and_false_forward_claim(self):
        out, _ = routing.run_shell('''
ss_basic_type=3
ss_basic_v2ray_use_json=0
ss_basic_v2ray_protocol=vless
ss_basic_v2ray_network=tcp
ss_basic_v2ray_headtype_tcp=none
ss_basic_v2ray_network_security=reality
ss_basic_v2ray_network_flow=xtls-rprx-vision
ss_basic_mode=5
ss_basic_udp_sync=2
ss_basic_quic_auto=0
ss_acl_default_mode=5
ss_acl_default_port=all
ip_prefix_hex=0xc0a80100/0xffffff00
initialize_runtime
load_tproxy(){ return 0; }
setup_udp_route(){ return 0; }
apply_ipv6_leak_guard(){ return 0; }
FAIL_RULE='-I FORWARD 1 -i br+ -p udp --dport 443 -j SHADOWSOCKS_QUIC_GUARD'
apply_nat_rules || exit 1
printf 'UDP_TEXT=%s\\n' "$(dbus get ss_runtime_udp_text)"
''')
        self.assertIn("当前模式无 FORWARD 兜底", out)
        self.assertNotIn("保留UDP/443接管", out)

    def test_cron_schedules_are_staggered_across_minutes(self):
        out, _ = routing.run_shell('''
ss_basic_rule_update=0
SS_QUIC_AUTO_ACTIVE=1
mangle=1
cru(){ printf 'CRU %s\\n' "$*"; }
write_cron_job
''')
        self.assertIn("CRU a ssudpstat */5 * * * *", out)
        self.assertIn("CRU a ss_exit_ip 1-56/5 * * * *", out)
        self.assertIn("CRU a ss_quic_probe 2-57/5 * * * *", out)

    def test_quic_probe_dead_core_restores_udp443_return_and_sets_core_down(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            bin_dir = base / "bin"
            bin_dir.mkdir()
            for cmd in ("awk", "cat", "cut", "date", "dirname", "flock", "grep", "mkdir", "mv", "rm", "sed", "tr"):
                found = shutil.which(cmd)
                if found:
                    (bin_dir / cmd).symlink_to(found)
            db_file = base / "db.json"
            ipt_file = base / "mangle.json"
            rules_file = base / "rules.expected"
            guard_file = base / "guard.expected"
            owner_file = base / "owner"
            uptime_file = base / "uptime"
            uptime_file.write_text("1200.00 100.00\n", encoding="utf-8")
            mangle_open = [
                "-N SHADOWSOCKS", "-N SHADOWSOCKS_GLO",
                "-A PREROUTING -i br+ -p udp -j SHADOWSOCKS",
                "-A SHADOWSOCKS -p udp --dport 53 -j RETURN",
                "-A SHADOWSOCKS -p udp -j SHADOWSOCKS_GLO",
                "-A SHADOWSOCKS_GLO -p udp -j TPROXY --on-port 3333 --tproxy-mark 0x07",
            ]
            ipt_file.write_text(json.dumps(mangle_open), encoding="utf-8")
            canonical = subprocess.run(
                ["awk", "-f", str(SCRIPTS / "ss_udp_rules.awk")],
                input="\n".join(mangle_open) + "\n", text=True, capture_output=True, check=True
            ).stdout
            rules_file.write_text(canonical, encoding="utf-8")
            guard_file.write_text("ok\n", encoding="utf-8")
            db_file.write_text(json.dumps({
                "ss_basic_enable": "1",
                "ss_runtime_exit_generation": "700-1",
                "ss_runtime_config_revision": "rev7",
                "ss_runtime_udp_token": "active-700-1-1",
                "ss_runtime_quic_policy": "quic_allowed",
                "ss_runtime_quic_state": "passed",
            }), encoding="utf-8")
            # Dead PID (guaranteed nonexistent / wrong start time)
            owner_file.write_text("700-1 rev7 999999 123456 23461 23462\n", encoding="utf-8")

            write_exec(bin_dir / "dbus", f"""#!{sys.executable}
import json, sys
from pathlib import Path
p = Path({str(db_file)!r})
db = json.loads(p.read_text())
if sys.argv[1] == "get":
    sys.stdout.write(str(db.get(sys.argv[2], "")))
elif sys.argv[1] == "set":
    k, v = sys.argv[2].split("=", 1)
    db[k] = v
    p.write_text(json.dumps(db))
""")
            write_exec(bin_dir / "iptables", f"""#!{sys.executable}
import json, sys
from pathlib import Path
args = sys.argv[1:]
p = Path({str(ipt_file)!r})
rules = json.loads(p.read_text())
gate = "-A SHADOWSOCKS -p udp --dport 443 -j RETURN"
if args[:2] == ["-t", "mangle"]:
    if args[2] == "-S":
        print("\\n".join(rules))
        sys.exit(0)
    if args[2] == "-I" and args[3] == "SHADOWSOCKS":
        pos = next(i for i, r in enumerate(rules) if r.startswith("-A SHADOWSOCKS ")) + 1
        rules.insert(pos, gate)
        p.write_text(json.dumps(rules))
        sys.exit(0)
sys.exit(1)
""")
            guard_helper = base / "guard_helper.sh"
            guard_helper.write_text("ss_quic_guard_ensure(){ return 0; }\n", encoding="utf-8")
            env = {
                "PATH": str(bin_dir),
                "SS_QUIC_OWNER_FILE": str(owner_file),
                "SS_QUIC_PROBE_LOCK": str(base / "qprobe.lock"),
                "SS_LIFECYCLE_LOCK": str(base / "koolss.lock"),
                "SS_UDP_STATE_LOCK": str(base / "udp_state.lock"),
                "SS_UDP_RULES_FILE": str(rules_file),
                "SS_QUIC_GUARD_FILE": str(guard_file),
                "SS_QUIC_GUARD_HELPER": str(guard_helper),
                "SS_UDP_RULES_AWK": str(SCRIPTS / "ss_udp_rules.awk"),
                "SS_UPTIME_FILE": str(uptime_file),
            }
            res = subprocess.run(["/bin/sh", str(SCRIPTS / "ss_quic_probe.sh")], env=env, text=True, capture_output=True, timeout=15)
            self.assertEqual(res.returncode, 0, res.stderr)
            db = json.loads(db_file.read_text())
            mangle = json.loads(ipt_file.read_text())
            self.assertEqual(db["ss_runtime_quic_policy"], "prefer_tcp")
            self.assertEqual(db["ss_runtime_quic_state"], "core_down")
            self.assertIn("reason=core_process_down", db["ss_runtime_quic_meta"])
            self.assertIn("-A SHADOWSOCKS -p udp --dport 443 -j RETURN", mangle)
            self.assertIn("--dport 443 -j RETURN", rules_file.read_text())

    def test_proc_status_displays_vless_packet_encoding(self):
        status_text = (SCRIPTS / "ss_proc_status.sh").read_text(encoding="utf-8")
        self.assertIn('packetEncoding=[', status_text)

    def test_updaters_drop_insecure_curl_k_and_emit_tool_end_and_retry_direct_on_dead_proxy(self):
        import re
        for rel in ("ss_update.sh", "ss_v2ray_xray.sh", "ss_rule_update.sh"):
            text = (SCRIPTS / rel).read_text(encoding="utf-8")
            self.assertIsNone(re.search(r'(?<!ss-)\bcurl\b[^\n]*\s-k\b', text), rel)
            self.assertNotIn("alias curlxx", text, rel)
            self.assertIn("ss_tool_emit_exit", text, rel)

        # Simulate dead local proxy (port 23456 listening, curl returns rc=7 with --socks5-hostname, succeeds direct).
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            ksroot = folder / "koolshare"
            extract = folder / "extract"
            logs = folder / "upload"
            tools = folder / "tools"
            for d in (ksroot / "bin", ksroot / "ss", ksroot / "scripts", extract, logs, tools):
                d.mkdir(parents=True)
            (ksroot / "ss/version").write_text("5.4.8\n", encoding="utf-8")
            shutil.copy(SCRIPTS / "ss_compat.sh", ksroot / "scripts/ss_compat.sh")
            shutil.copy(SCRIPTS / "ss_socket.sh", ksroot / "scripts/ss_socket.sh")
            shutil.copy(SCRIPTS / "ss_lifecycle.sh", ksroot / "scripts/ss_lifecycle.sh")
            write_exec(tools / "dbus", "#!/bin/sh\nexit 0\n")
            write_exec(ksroot / "bin" / "curl", textwrap.dedent(f"""\
                #!/bin/sh
                out=""; proxy=0
                printf 'CALL %s\\n' "$*" >> "{folder / 'calls.log'}"
                while [ $# -gt 0 ]; do
                  case "$1" in
                    -o) out="$2"; shift 2 ;;
                    --socks5-hostname) proxy=1; shift 2 ;;
                    -H|--cacert|--connect-timeout|--max-time|--retry) shift 2 ;;
                    *) shift ;;
                  esac
                done
                if [ "$proxy" = 1 ]; then exit 7; fi
                case "$out" in
                  *release.json) printf '{{"tag_name":"5.4.8","draft":false,"prerelease":false,"assets":[]}}\\n' > "$out" ;;
                  *) printf '5.4.8\\n' > "$out" ;;
                esac
            """))
            sock = socket.socket()
            try:
                sock.bind(("127.0.0.1", 23456))
                sock.listen(1)
            except OSError:
                sock.close()
                self.skipTest("port 23456 already in use")
            try:
                env = {
                    **os.environ,
                    "PATH": f"{tools}:/usr/bin:/bin",
                    "SS_UPDATE_KSROOT": str(ksroot),
                    "SS_UPDATE_EXTRACT_ROOT": str(extract),
                    "SS_UPDATE_LOG_DIR": str(logs),
                    "SS_LIFECYCLE_LOCK": str(folder / "koolss.lock"),
                    "SS_UPDATE_VERSION_URL": "https://offline.invalid/version",
                    "SS_UPDATE_RELEASE_API": "https://offline.invalid/releases/latest",
                    "SS_UPDATE_DOWNLOAD_PREFIX": "https://offline.invalid/releases/download",
                }
                res = subprocess.run(["/bin/sh", str(SCRIPTS / "ss_update.sh")], env=env, text=True, capture_output=True, timeout=20)
                self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
                self.assertIn("改用直连重试", res.stdout)
                self.assertIn("SS_TOOL_END 0", res.stdout)
                calls = (folder / "calls.log").read_text(encoding="utf-8")
                self.assertIn("-f", calls)
                self.assertIn("--max-time", calls)
            finally:
                sock.close()

    def test_precheck_blocks_empty_sni_hy2_anytls_and_ipv6_before_kill_process(self):
        cases = [
            ("hy2_empty_sni", 'ss_basic_type=4\nss_basic_trojan_binary=Hysteria2\nss_basic_server=node.example\nss_basic_trojan_sni=""\n', "Hysteria2 需要填写 SNI"),
            ("anytls_empty_sni", 'ss_basic_type=4\nss_basic_trojan_binary=AnyTLS\nss_basic_server=node.example\nss_basic_trojan_sni="   "\n', "AnyTLS 需要填写 SNI"),
            ("hy2_ipv6", 'ss_basic_type=4\nss_basic_trojan_binary=Hysteria2\nss_basic_server="[2001:db8::1]"\nss_basic_trojan_sni=node.example\n', "不支持 IPv6"),
        ]
        for label, vars_block, expect in cases:
            with self.subTest(case=label):
                out, _ = routing.run_shell(vars_block + '''
echo_date(){ printf 'LOG: %s\\n' "$*"; }
ss_firewall_hold_begin(){ echo HOLD_CALLED; return 0; }
kill_process(){ echo KILL_CALLED; return 0; }
apply_ss 2>&1
printf 'APPLY_RC=%s\\n' "$?"
''')
                self.assertIn("APPLY_RC=1", out)
                self.assertIn(expect, out)
                self.assertNotIn("HOLD_CALLED", out)
                self.assertNotIn("KILL_CALLED", out)


if __name__ == "__main__":
    unittest.main(verbosity=2)
