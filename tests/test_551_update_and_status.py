"""5.5.1 regression tests: proxy-first 3x retry + direct fallback with API vs network error
distinction, router-side ss_update_check.sh, kernel-only core telemetry, DNS mode publication,
mangle session traffic accounting, and udp.sh core runtime sampling.
"""
import json
import os
from pathlib import Path
import socket
import stat
import subprocess
import sys
import tempfile
import textwrap
import unittest

import test_routing as routing


ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / "shadowsocks/scripts"
COMPAT = SCRIPTS / "ss_compat.sh"
CHECK_SCRIPT = SCRIPTS / "ss_update_check.sh"
UDP_SCRIPT = ROOT / "shadowsocks/ss/cru/udp.sh"
INSTALL_SH = (ROOT / "shadowsocks/install.sh").read_text(encoding="utf-8")
UNINSTALL_SH = (ROOT / "shadowsocks/uninstall.sh").read_text(encoding="utf-8")


def write_exec(path, content):
    path.write_text(content, encoding="utf-8")
    path.chmod(path.stat().st_mode | stat.S_IEXEC)


def bind_port(port):
    sock = socket.socket()
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
        sock.bind(("127.0.0.1", port))
        sock.listen(1)
        return sock
    except OSError:
        sock.close()
        return None


def parse_kv(text):
    out = {}
    for token in (text or "").split():
        if "=" in token:
            k, v = token.split("=", 1)
            out[k] = v
    return out


class UpdateFetchPolicy551Tests(unittest.TestCase):
    def run_fetch_case(self, url, use_proxy, curl_script):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            ksroot = base / "koolshare"
            (ksroot / "bin").mkdir(parents=True)
            calls_log = base / "calls.log"
            events_log = base / "events.log"
            out_file = base / "out.txt"
            stub_bin = ksroot / "bin/fake-curl"
            write_exec(stub_bin, curl_script.format(calls_log=str(calls_log)))
            script = textwrap.dedent(f"""\
                SS_CURL_BIN="{stub_bin}"
                export SS_CURL_BIN
                . "{COMPAT}"
                on_ev(){{ printf '%s %s %s\\n' "$1" "$2" "$3" >> "{events_log}"; }}
                SS_PROXY_RETRY_DELAY=0
                ss_fetch_proxy_first "{out_file}" "{url}" {use_proxy} "test-ua" 5 10 "{ksroot}" on_ev
                rc=$?
                printf 'RC=%s KIND=%s HTTP=%s CURL_RC=%s FB=%s\\n' "$rc" "$SS_CURL_ERR_KIND" "$SS_CURL_HTTP_CODE" "$SS_CURL_RC" "$SS_FETCH_FALLBACK_DIRECT"
            """)
            res = subprocess.run(["/bin/sh", "-c", script], text=True, capture_output=True, timeout=15)
            calls = calls_log.read_text(encoding="utf-8").splitlines() if calls_log.exists() else []
            events = events_log.read_text(encoding="utf-8").splitlines() if events_log.exists() else []
            out = out_file.read_text(encoding="utf-8") if out_file.exists() else ""
            return res, parse_kv(res.stdout), calls, events, out

    def test_transport_error_retries_proxy_3_times_then_falls_back_direct(self):
        curl_stub = """#!/bin/sh
out=""; proxy=0; write_code=0
printf '%s\\n' "$*" >> "{calls_log}"
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    -w) write_code=1; shift 2 ;;
    --socks5-hostname) proxy=1; shift 2 ;;
    -H|--cacert|--connect-timeout|--max-time|--retry) shift 2 ;;
    *) shift ;;
  esac
done
if [ "$proxy" = 1 ]; then
  [ "$write_code" = 1 ] && printf '000'
  exit 7
fi
printf '5.5.1\\n' > "$out"
[ "$write_code" = 1 ] && printf '200'
exit 0
"""
        res, kv, calls, events, out = self.run_fetch_case(
            "https://raw.githubusercontent.com/guijianchou/v2ray_bin_lite/main/shadowsocks/ss/version",
            1, curl_stub,
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(kv["RC"], "0")
        self.assertEqual(kv["FB"], "1")
        self.assertEqual(out.strip(), "5.5.1")
        proxy_calls = [c for c in calls if "--socks5-hostname" in c]
        direct_calls = [c for c in calls if "--socks5-hostname" not in c]
        self.assertEqual(len(proxy_calls), 3)
        self.assertEqual(len(direct_calls), 1)
        self.assertEqual(events, [
            "proxy_try 1 3",
            "proxy_fail 1 3",
            "proxy_try 2 3",
            "proxy_fail 2 3",
            "proxy_try 3 3",
            "proxy_fail 3 3",
            "direct_fallback 7 3",
        ])

    def test_github_api_error_never_retries_or_falls_back_to_direct(self):
        for status in ("403", "429", "500", "404"):
            with self.subTest(http_status=status):
                curl_stub = f"""#!/bin/sh
write_code=0
printf '%s\\n' "$*" >> "{{calls_log}}"
while [ $# -gt 0 ]; do
  case "$1" in
    -w) write_code=1; shift 2 ;;
    -o|--socks5-hostname|-H|--cacert|--connect-timeout|--max-time|--retry) shift 2 ;;
    *) shift ;;
  esac
done
[ "$write_code" = 1 ] && printf '{status}'
exit 22
"""
                res, kv, calls, events, _ = self.run_fetch_case(
                    "https://api.github.com/repos/guijianchou/v2ray_bin_lite/releases/latest",
                    1, curl_stub,
                )
                self.assertEqual(kv["RC"], "22")
                self.assertEqual(kv["KIND"], "github_api")
                self.assertEqual(kv["HTTP"], status)
                self.assertEqual(kv["FB"], "0")
                self.assertEqual(len(calls), 1)
                self.assertIn("--socks5-hostname", calls[0])
                self.assertEqual(events, ["proxy_try 1 3"])

    def test_github_raw_http_error_does_not_fallback_direct(self):
        curl_stub = """#!/bin/sh
write_code=0
printf '%s\\n' "$*" >> "{calls_log}"
while [ $# -gt 0 ]; do
  case "$1" in
    -w) write_code=1; shift 2 ;;
    -o|--socks5-hostname|-H|--cacert|--connect-timeout|--max-time|--retry) shift 2 ;;
    *) shift ;;
  esac
done
[ "$write_code" = 1 ] && printf '503'
exit 22
"""
        res, kv, calls, events, _ = self.run_fetch_case(
            "https://raw.githubusercontent.com/guijianchou/v2ray_bin_lite/main/shadowsocks/ss/version",
            1, curl_stub,
        )
        self.assertEqual(kv["RC"], "22")
        self.assertEqual(kv["KIND"], "github_http")
        self.assertEqual(kv["HTTP"], "503")
        self.assertEqual(kv["FB"], "0")
        self.assertEqual(len(calls), 1)
        self.assertIn("--socks5-hostname", calls[0])
        self.assertEqual(events, ["proxy_try 1 3"])


class RouterUpdateCheckScript551Tests(unittest.TestCase):
    def run_check(self, scenario, local_ver="5.5.0", listen_proxy=True):
        sock = bind_port(23456) if listen_proxy else None
        if listen_proxy and sock is None:
            self.skipTest("port 23456 already in use")
        try:
            with tempfile.TemporaryDirectory() as tmp:
                base = Path(tmp)
                ksroot = base / "koolshare"
                tools = base / "tools"
                for d in (ksroot / "bin", ksroot / "ss", ksroot / "scripts", tools):
                    d.mkdir(parents=True)
                (ksroot / "ss/version").write_text(f"{local_ver}\n", encoding="utf-8")
                (ksroot / "scripts/base.sh").write_text("", encoding="utf-8")
                for name in ("ss_compat.sh", "ss_socket.sh"):
                    (ksroot / "scripts" / name).write_text((SCRIPTS / name).read_text(encoding="utf-8"), encoding="utf-8")

                db_file = base / "db.json"
                history_file = base / "history.log"
                calls_log = base / "calls.log"
                db_file.write_text(json.dumps({"ss_update_check_req": "req-551"}), encoding="utf-8")

                write_exec(tools / "dbus", f"""#!{sys.executable}
import json, sys
from pathlib import Path
p = Path({str(db_file)!r})
h = Path({str(history_file)!r})
db = json.loads(p.read_text())
cmd = sys.argv[1]
if cmd == "get":
    sys.stdout.write(str(db.get(sys.argv[2], "")))
elif cmd == "set":
    k, v = sys.argv[2].split("=", 1)
    db[k] = v
    p.write_text(json.dumps(db))
    if k == "ss_runtime_update_check":
        with h.open("a", encoding="utf-8") as fh:
            fh.write(v + "\\n")
elif cmd == "remove":
    db.pop(sys.argv[2], None)
    p.write_text(json.dumps(db))
""")
                write_exec(ksroot / "bin/curl", f"""#!{sys.executable}
import json, sys
from pathlib import Path
args = sys.argv[1:]
Path({str(calls_log)!r}).open("a", encoding="utf-8").write(" ".join(args) + "\\n")
out = None; proxy = False; write_code = False; url = ""
i = 0
while i < len(args):
    a = args[i]
    if a == "-o":
        out = args[i+1]; i += 2
    elif a == "-w":
        write_code = True; i += 2
    elif a == "--socks5-hostname":
        proxy = True; i += 2
    elif a in ("-H", "--cacert", "--connect-timeout", "--max-time", "--retry"):
        i += 2
    elif a.startswith("http"):
        url = a; i += 1
    else:
        i += 1
scenario = {scenario!r}
is_api = "api.github.com" in url

def finish(code, http_code, body=None):
    if body is not None and out:
        Path(out).write_text(body, encoding="utf-8")
    if write_code:
        sys.stdout.write(str(http_code))
    sys.exit(code)

if scenario == "latest_proxy":
    finish(0, 200, "5.5.0\\n")
elif scenario == "ahead_proxy":
    finish(0, 200, "5.4.9\\n")
elif scenario == "update_with_sha":
    if not is_api:
        finish(0, 200, "5.5.2\\n")
    finish(0, 200, json.dumps({{
        "tag_name": "v5.5.2", "draft": False, "prerelease": False,
        "assets": [
            {{"name": "shadowsocks-5.5.2.tar.gz", "size": 100, "state": "uploaded"}},
            {{"name": "shadowsocks-5.5.2.tar.gz.sha256", "size": 90, "state": "uploaded"}},
        ]
    }}))
elif scenario == "update_without_sha":
    if not is_api:
        finish(0, 200, "5.5.2\\n")
    finish(0, 200, json.dumps({{
        "tag_name": "v5.5.2", "draft": False, "prerelease": False,
        "assets": [{{"name": "shadowsocks-5.5.2.tar.gz", "size": 100, "state": "uploaded"}}]
    }}))
elif scenario == "fallback_direct_latest":
    if proxy:
        finish(7, "000")
    finish(0, 200, "5.5.0\\n")
elif scenario == "network_all_fail":
    finish(7, "000")
elif scenario == "api_rate_limit":
    if not is_api:
        finish(0, 200, "5.5.2\\n")
    finish(22, 403)
elif scenario == "api_invalid_json":
    if not is_api:
        finish(0, 200, "5.5.2\\n")
    finish(0, 200, "not-json")
elif scenario == "raw_503_api_429":
    if not is_api:
        finish(22, 503)
    finish(22, 429)
elif scenario == "no_release_404":
    if not is_api:
        finish(0, 200, "5.5.2\\n")
    finish(22, 404)
finish(7, "000")
""")
                env = {
                    **os.environ,
                    "PATH": f"{tools}:/usr/bin:/bin",
                    "SS_UPDATE_KSROOT": str(ksroot),
                    "SS_UPDATE_CHECK_LOCK": str(base / "check.lock"),
                    "SS_UPDATE_CHECK_TMP": str(base / "check_tmp"),
                    "SS_PROXY_RETRY_DELAY": "0",
                }
                res = subprocess.run(["/bin/sh", str(CHECK_SCRIPT)], env=env, text=True, capture_output=True, timeout=20)
                db = json.loads(db_file.read_text(encoding="utf-8"))
                history = history_file.read_text(encoding="utf-8").splitlines() if history_file.exists() else []
                calls = calls_log.read_text(encoding="utf-8").splitlines() if calls_log.exists() else []
                return res, db, history, calls
        finally:
            if sock is not None:
                sock.close()

    def test_latest_ahead_update_available_and_no_release(self):
        res, db, history, calls = self.run_check("latest_proxy")
        self.assertEqual(res.returncode, 0, res.stderr)
        kv = parse_kv(db["ss_runtime_update_check"])
        self.assertEqual(kv["state"], "latest")
        self.assertEqual(kv["via"], "proxy")
        self.assertEqual(kv["req"], "req-551")
        self.assertNotIn("ss_update_check_req", db)
        self.assertEqual(len(calls), 1)
        self.assertIn("--socks5-hostname 127.0.0.1:23456", calls[0])

        _, db, _, _ = self.run_check("ahead_proxy")
        self.assertEqual(parse_kv(db["ss_runtime_update_check"])["state"], "ahead")

        _, db, _, _ = self.run_check("update_with_sha")
        kv = parse_kv(db["ss_runtime_update_check"])
        self.assertEqual(kv["state"], "update_available")
        self.assertEqual(kv["release"], "5.5.2")
        self.assertEqual(kv["asset"], "shadowsocks-5.5.2.tar.gz")
        self.assertEqual(kv["sha"], "1")

        _, db, _, _ = self.run_check("update_without_sha")
        self.assertEqual(parse_kv(db["ss_runtime_update_check"])["sha"], "0")

        _, db, _, _ = self.run_check("no_release_404")
        self.assertEqual(parse_kv(db["ss_runtime_update_check"])["state"], "no_release")

    def test_proxy_transport_failure_retries_3x_then_falls_back_to_direct(self):
        res, db, history, calls = self.run_check("fallback_direct_latest")
        self.assertEqual(res.returncode, 0, res.stderr)
        kv = parse_kv(db["ss_runtime_update_check"])
        self.assertEqual(kv["state"], "latest")
        self.assertEqual(kv["via"], "fallback_direct")
        proxy_calls = [c for c in calls if "--socks5-hostname" in c]
        direct_calls = [c for c in calls if "--socks5-hostname" not in c]
        self.assertEqual(len(proxy_calls), 3)
        self.assertEqual(len(direct_calls), 1)
        states = [parse_kv(line)["state"] for line in history]
        self.assertIn("checking_proxy", states)
        self.assertIn("fallback_direct", states)
        self.assertEqual(states[-1], "latest")

    def test_network_all_fail_reports_fallback_exhausted(self):
        _, db, _, calls = self.run_check("network_all_fail")
        kv = parse_kv(db["ss_runtime_update_check"])
        self.assertEqual(kv["state"], "err_network")
        self.assertEqual(kv["fallback"], "1")
        self.assertEqual(len([c for c in calls if "--socks5-hostname" in c]), 3)

    def test_github_api_and_raw_http_errors_never_fallback_to_direct(self):
        for scen, code in (("api_rate_limit", "403"), ("api_invalid_json", "invalid_json"), ("raw_503_api_429", "429")):
            with self.subTest(scenario=scen):
                _, db, _, calls = self.run_check(scen)
                kv = parse_kv(db["ss_runtime_update_check"])
                self.assertEqual(kv["state"], "err_api")
                self.assertEqual(kv["code"], code)
                self.assertEqual(kv["via"], "proxy")
                direct_calls = [c for c in calls if "--socks5-hostname" not in c]
                self.assertEqual(direct_calls, [], calls)

    def test_proxy_down_goes_direct_immediately(self):
        _, db, history, calls = self.run_check("latest_proxy", listen_proxy=False)
        kv = parse_kv(db["ss_runtime_update_check"])
        self.assertEqual(kv["state"], "latest")
        self.assertEqual(kv["via"], "direct")
        self.assertEqual(len(calls), 1)
        self.assertNotIn("--socks5-hostname", calls[0])
        self.assertIn("checking_direct", [parse_kv(line)["state"] for line in history])


class CoreTelemetryAndTrafficStats551Tests(unittest.TestCase):
    def test_dns_mode_labels_and_kernel_only_core_identity(self):
        out, _ = routing.run_shell("""
for m in 1 2 3 4 5 6 7 8 9 10; do
  printf 'DNS_%s=%s\\n' "$m" "$(ss_dns_mode_label "$m")"
done
ss_basic_mode=6
printf 'DNS_HOM=%s\\n' "$(ss_dns_mode_label 3)"
ss_basic_mode=2

ss_basic_type=3; ss_basic_trojan_binary=""; ss_core_identity; printf 'ID_V2=%s:%s\\n' "$SS_CORE_LABEL" "$SS_CORE_BIN"
ss_basic_type=4; ss_basic_trojan_binary=Hysteria2; ss_core_identity; printf 'ID_HY2=%s:%s\\n' "$SS_CORE_LABEL" "$SS_CORE_BIN"
ss_basic_type=4; ss_basic_trojan_binary=AnyTLS; ss_core_identity; printf 'ID_ANY=%s:%s\\n' "$SS_CORE_LABEL" "$SS_CORE_BIN"
ss_basic_type=4; ss_basic_trojan_binary=Trojan; ss_core_identity; printf 'ID_TRJ=%s:%s\\n' "$SS_CORE_LABEL" "$SS_CORE_BIN"
ss_basic_type=0; ss_basic_trojan_binary=""; ss_core_identity; printf 'ID_SS=%s:%s\\n' "$SS_CORE_LABEL" "$SS_CORE_BIN"
ss_basic_type=1; ss_core_identity; printf 'ID_SSR=%s:%s\\n' "$SS_CORE_LABEL" "$SS_CORE_BIN"
ss_basic_type=5; ss_core_identity; printf 'ID_NAIVE=%s:%s\\n' "$SS_CORE_LABEL" "$SS_CORE_BIN"
""")
        self.assertIn("DNS_1=cdns", out)
        self.assertIn("DNS_3=dns2socks", out)
        self.assertIn("DNS_9=SmartDNS", out)
        self.assertIn("DNS_10=ChinaDNS-NG", out)
        self.assertIn("DNS_HOM=直连DNS", out)
        self.assertIn("ID_V2=Xray:xray", out)
        self.assertIn("ID_HY2=HY2:hysteria", out)
        self.assertIn("ID_ANY=AnyTLS:anytls", out)
        self.assertIn("ID_TRJ=Xray:xray", out)
        self.assertIn("ID_SS=SS:ss-redir", out)
        self.assertIn("ID_SSR=SSR:rss-redir", out)
        self.assertIn("ID_NAIVE=Naive:naive", out)

    def test_mangle_traffic_stats_for_xray_hy2_port_hopping_and_flush_cleanup(self):
        out, _ = routing.run_shell("""
ss_basic_type=3
ss_basic_v2ray_use_json=0
ss_basic_server_ip=203.0.113.10
ss_basic_port=443
apply_traffic_stats
printf '===XRAY===\\n'
cat "$LOG"
: > "$LOG"

ss_basic_type=4
ss_basic_trojan_binary=Hysteria2
ss_basic_server_ip=198.51.100.20
ss_basic_port="443,20000-50000"
apply_traffic_stats
printf '===HY2===\\n'
cat "$LOG"
: > "$LOG"

clear_traffic_stats
printf '===CLEAR===\\n'
cat "$LOG"
""")
        xray_log = out.split("===XRAY===")[1].split("===HY2===")[0]
        hy2_log = out.split("===HY2===")[1].split("===CLEAR===")[0]
        clear_log = out.split("===CLEAR===")[1]

        self.assertIn("-t mangle -N SHADOWSOCKS_STAT_OUT", xray_log)
        self.assertIn("-t mangle -N SHADOWSOCKS_STAT_IN", xray_log)
        self.assertIn("-t mangle -A SHADOWSOCKS_STAT_OUT -d 203.0.113.10 -p tcp --dport 443 -j RETURN", xray_log)
        self.assertIn("-t mangle -A SHADOWSOCKS_STAT_IN -s 203.0.113.10 -p tcp --sport 443 -j RETURN", xray_log)
        self.assertIn("-t mangle -A SHADOWSOCKS_STAT_OUT -d 203.0.113.10 -p udp --dport 443 -j RETURN", xray_log)
        self.assertIn("-t mangle -I OUTPUT 1 -j SHADOWSOCKS_STAT_OUT", xray_log)
        self.assertIn("-t mangle -I INPUT 1 -j SHADOWSOCKS_STAT_IN", xray_log)

        self.assertIn("-t mangle -A SHADOWSOCKS_STAT_OUT -d 198.51.100.20 -p udp --dport 443 -j RETURN", hy2_log)
        self.assertIn("-t mangle -A SHADOWSOCKS_STAT_IN -s 198.51.100.20 -p udp --sport 443 -j RETURN", hy2_log)
        self.assertIn("-t mangle -A SHADOWSOCKS_STAT_OUT -d 198.51.100.20 -p udp --dport 20000:50000 -j RETURN", hy2_log)
        self.assertIn("-t mangle -A SHADOWSOCKS_STAT_IN -s 198.51.100.20 -p udp --sport 20000:50000 -j RETURN", hy2_log)

        self.assertIn("-t mangle -D OUTPUT -j SHADOWSOCKS_STAT_OUT", clear_log)
        self.assertIn("-t mangle -D INPUT -j SHADOWSOCKS_STAT_IN", clear_log)
        self.assertIn("-t mangle -X SHADOWSOCKS_STAT_OUT", clear_log)
        self.assertIn("-t mangle -X SHADOWSOCKS_STAT_IN", clear_log)

    def run_udp_core_sample(self, *, udp_state="disabled", core_name="Xray", core_ver="26.6.1",
                            limit_mb=60, alive=True, tcp3333_ok=True, free_kb=88064,
                            log_nonempty=False, tx_b=104857600, rx_b=2362232012, tcp_pkts=1428):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            tools = base / "tools"
            tools.mkdir()
            db_file = base / "db.json"
            db_file.write_text(json.dumps({
                "ss_basic_enable": "1",
                "ss_runtime_udp_state": udp_state,
                "ss_runtime_udp_token": "active-900-1-1",
                "ss_runtime_udp_text": "test",
            }), encoding="utf-8")

            pid = os.getpid() if alive else 999999
            stat_text = Path(f"/proc/{os.getpid()}/stat").read_text(encoding="utf-8")
            start_time = stat_text.rsplit(") ", 1)[1].split()[19] if alive else "12345"

            err_log = base / "core_err.log"
            err_log.write_text("ERR failed\n" if log_nonempty else "", encoding="utf-8")
            uptime_file = base / "uptime"
            uptime_file.write_text("224200.50 100.00\n", encoding="utf-8")
            meminfo_file = base / "meminfo"
            meminfo_file.write_text(
                f"MemTotal:       256000 kB\nMemFree:        {free_kb // 2} kB\n"
                f"Buffers:        {free_kb // 4} kB\nCached:         {free_kb - free_kb // 2 - free_kb // 4} kB\n",
                encoding="utf-8",
            )
            meta_file = base / "ss_core_meta.owner"
            meta_file.write_text(
                f"900-1 {pid} {start_time} {core_name} {core_ver} {limit_mb} 1000 {err_log} 23456\n",
                encoding="utf-8",
            )

            write_exec(tools / "dbus", f"""#!{sys.executable}
import json, sys
from pathlib import Path
p = Path({str(db_file)!r})
db = json.loads(p.read_text())
cmd = sys.argv[1]
if cmd == "get":
    sys.stdout.write(str(db.get(sys.argv[2], "")))
elif cmd == "set":
    k, v = sys.argv[2].split("=", 1)
    db[k] = v
    p.write_text(json.dumps(db))
elif cmd == "remove":
    db.pop(sys.argv[2], None)
    p.write_text(json.dumps(db))
""")
            write_exec(tools / "iptables", f"""#!/bin/sh
if [ "$1" = "-t" ] && [ "$2" = "nat" ] && [ "$3" = "-nvxL" ]; then
  cat <<'EOF'
Chain SHADOWSOCKS_CHN (1 references)
    pkts      bytes target     prot opt in     out     source               destination
    {tcp_pkts}   100000 REDIRECT   tcp  --  *      *       0.0.0.0/0            0.0.0.0/0            redir ports 3333
EOF
  exit 0
fi
if [ "$1" = "-t" ] && [ "$2" = "mangle" ] && [ "$3" = "-nvxL" ]; then
  cat <<'EOF'
Chain SHADOWSOCKS_STAT_OUT (1 references)
    pkts      bytes target     prot opt in     out     source               destination
     500  {tx_b} RETURN     tcp  --  *      *       0.0.0.0/0            203.0.113.10         tcp dpt:443

Chain SHADOWSOCKS_STAT_IN (1 references)
    pkts      bytes target     prot opt in     out     source               destination
     900  {rx_b} RETURN     tcp  --  *      *       203.0.113.10         0.0.0.0/0            tcp spt:443
EOF
  exit 0
fi
exit 0
""")
            socket_stub = base / "ss_socket_stub.sh"
            socket_stub.write_text(
                (SCRIPTS / "ss_socket.sh").read_text(encoding="utf-8") + "\n"
                + f"ss_process_ports_ready(){{ return {0 if tcp3333_ok else 1}; }}\n"
                + "ss_tcp_listening(){ return 0; }\n",
                encoding="utf-8",
            )
            udp_copy = base / "udp_run.sh"
            src = UDP_SCRIPT.read_text(encoding="utf-8")
            src = src.replace("source /koolshare/scripts/base.sh", "")
            src = src.replace("/koolshare/scripts/ss_socket.sh", str(socket_stub))
            udp_copy.write_text(src, encoding="utf-8")

            env = {
                **os.environ,
                "PATH": f"{tools}:/usr/bin:/bin",
                "SS_CORE_META_FILE": str(meta_file),
                "SS_UPTIME_FILE": str(uptime_file),
                "SS_MEMINFO_FILE": str(meminfo_file),
                "SS_UDP_PROBE_STAMP": str(base / "stamp"),
                "SS_UDP_PROBE_LOCK": str(base / "probe.lock"),
                "SS_UDP_STATE_LOCK": str(base / "state.lock"),
                "SS_UDP_SKIP_DNS_RECHECK": "1",
            }
            res = subprocess.run(["/bin/sh", str(udp_copy)], env=env, text=True, capture_output=True, timeout=15)
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            db = json.loads(db_file.read_text(encoding="utf-8"))
            return parse_kv(db.get("ss_runtime_core_snapshot", ""))

    def test_udp_sh_samples_core_and_session_traffic_even_when_udp_tproxy_disabled(self):
        # HY2 has UDP TPROXY disabled, yet core runtime + session traffic must still be sampled.
        kv = self.run_udp_core_sample(udp_state="disabled", core_name="HY2", core_ver="2.14.1", limit_mb=0)
        self.assertEqual(kv["v"], "1")
        self.assertEqual(kv["gen"], "900-1")
        self.assertEqual(kv["core"], "HY2")
        self.assertEqual(kv["ver"], "2.14.1")
        self.assertEqual(kv["state"], "ok")
        self.assertEqual(kv["alive"], "1")
        self.assertEqual(kv["tcp3333"], "1")
        self.assertEqual(kv["up_s"], "223200")
        self.assertEqual(kv["free_kb"], "88064")
        self.assertEqual(kv["tcp_pkts"], "1428")
        self.assertEqual(kv["tx_b"], "104857600")
        self.assertEqual(kv["rx_b"], "2362232012")
        self.assertTrue(kv["rss_kb"].isdigit() and int(kv["rss_kb"]) > 0)

    def test_udp_sh_detects_warn_and_crit_core_states(self):
        warn_log = self.run_udp_core_sample(log_nonempty=True)
        self.assertEqual(warn_log["state"], "warn")
        self.assertEqual(warn_log["log_err"], "1")

        warn_mem = self.run_udp_core_sample(free_kb=20480)
        self.assertEqual(warn_mem["state"], "warn")

        crit_dead = self.run_udp_core_sample(alive=False)
        self.assertEqual(crit_dead["state"], "crit")
        self.assertEqual(crit_dead["alive"], "0")
        self.assertEqual(crit_dead["tcp3333"], "0")

        crit_port = self.run_udp_core_sample(alive=True, tcp3333_ok=False)
        self.assertEqual(crit_port["state"], "crit")
        self.assertEqual(crit_port["alive"], "1")
        self.assertEqual(crit_port["tcp3333"], "0")

    def test_install_uninstall_cleanup_covers_551_runtime_keys_and_files(self):
        for key in ("ss_runtime_core_snapshot", "ss_runtime_dns_mode", "ss_runtime_update_check",
                    "ss_update_check_req", "/tmp/ss_core_meta.owner", "/tmp/ss_update_check.lock"):
            self.assertIn(key, INSTALL_SH)
            self.assertIn(key, UNINSTALL_SH)


if __name__ == "__main__":
    unittest.main(verbosity=2)
