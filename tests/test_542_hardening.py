"""5.4.2 hardening regressions (Batch 1-3): DNS recovery, diagnostics, UDP F04/F05,
socket fast-path, node DNS F01, Xray F02 & pre-stop precheck, H02 cache, F06 repack,
kill_process precision, and webtest memory guard.

All router commands and /proc fixtures are isolated in temporary directories;
no host firewall, route table, or router state is modified.
"""
import base64
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import socket
import subprocess
import sys
import tempfile
import unittest

import test_routing as routing


ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / "shadowsocks/scripts"
SSCONFIG = (ROOT / "shadowsocks/ss/ssconfig.sh").read_text(encoding="utf-8")
REBOOT = (ROOT / "shadowsocks/scripts/ss_reboot_job.sh").read_text(encoding="utf-8")
WEBTEST = (ROOT / "shadowsocks/scripts/ss_webtest.sh").read_text(encoding="utf-8")
STATUS_SH = (ROOT / "shadowsocks/scripts/ss_proc_status.sh").read_text(encoding="utf-8")
PACK_SH = (ROOT / "shadowsocks/scripts/ss_pack.sh").read_text(encoding="utf-8")
UPDATER_SH = (ROOT / "shadowsocks/scripts/ss_v2ray_xray.sh").read_text(encoding="utf-8")
INSTALL_SH = (ROOT / "shadowsocks/install.sh").read_text(encoding="utf-8")
ASP_HTML = (ROOT / "shadowsocks/webs/Main_Ss_Content.asp").read_text(encoding="utf-8")


def extract_fn(source, name):
    match = re.search(r"(?ms)^" + re.escape(name) + r"\(\)\s*\{.*?^\}", source)
    if not match:
        raise AssertionError(f"Missing function: {name}")
    return match[0]


def b64(text):
    return base64.b64encode(text.encode("utf-8")).decode("ascii")


class Hardening542Tests(unittest.TestCase):
    def test_dns_verify_records_source_time_and_recheck_recovers_degraded_with_guard(self):
        with tempfile.TemporaryDirectory() as tmp:
            stamp = Path(tmp) / "dns_recheck.last"
            script = f'''
. {shlex.quote(str(SCRIPTS / "ss_compat.sh"))}
. {shlex.quote(str(SCRIPTS / "ss_dns.sh"))}
declare -A DB=([ss_basic_enable]=1 [ss_runtime_config_revision]=revA [ss_runtime_exit_generation]=genA)
dbus(){{
  case "$1" in
    get) printf '%s' "${{DB[$2]}}" ;;
    set) DB[${{2%%=*}}]=${{2#*=}} ;;
  esac
}}
sleep(){{ :; }}
date(){{ [[ "$1" == +%s ]] && echo "$NOW_S" || echo "12:34:56"; }}
echo_date(){{ :; }}
SS_DNS_RECHECK_STAMP={shlex.quote(str(stamp))}
NOW_S=1000
ss_dns_query_ipv4(){{ return 1; }}
ss_dns_verify_runtime revA genA startup
printf 'START=%s|%s|%s\\n' "${{DB[ss_runtime_dns_query_state]}}" "${{DB[ss_runtime_dns_query_source]}}" "${{DB[ss_runtime_dns_query_time]}}"

# Recheck recovers degraded -> ready and sets source=recheck.
ss_dns_query_ipv4(){{ echo 142.250.1.1; return 0; }}
NOW_S=1005
ss_dns_recheck_runtime 60
printf 'RECOVER=%s|%s|%s\\n' "${{DB[ss_runtime_dns_query_state]}}" "${{DB[ss_runtime_dns_query_source]}}" "${{DB[ss_runtime_dns_query_time]}}"

# Rate-limited within 60s: should NOT run even if query would fail.
ss_dns_query_ipv4(){{ return 1; }}
NOW_S=1020
ss_dns_recheck_runtime 60
printf 'THROTTLED=%s\\n' "${{DB[ss_runtime_dns_query_state]}}"

# After interval expires, stale generation mutation during query must NOT overwrite DBus.
ss_dns_query_ipv4(){{ DB[ss_runtime_exit_generation]=genB; return 1; }}
NOW_S=1070
ss_dns_recheck_runtime 60
printf 'GUARDED=%s\\n' "${{DB[ss_runtime_dns_query_state]}}"
'''
            res = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertIn("START=degraded|startup|12:34:56", res.stdout)
            self.assertIn("RECOVER=ready|recheck|12:34:56", res.stdout)
            self.assertIn("THROTTLED=ready", res.stdout)
            self.assertIn("GUARDED=ready", res.stdout)

    def test_diagnostics_uses_octal_nul_tr_sanitized_xray_summary_and_log_states(self):
        self.assertIn("tr '\\000' '\\n'", STATUS_SH)
        self.assertNotIn("tr '\\0' '\\n'", STATUS_SH)
        # Verify octal NUL tr extracts GOMEMLIMIT & GOGC accurately.
        res_tr = subprocess.run(
            ["sh", "-c", "printf 'PATH=/bin\\000GOGC=50\\000GOMEMLIMIT=80MiB\\000HOME=/tmp\\000' | tr '\\000' '\\n' | grep -E '^(GOMEMLIMIT|GOGC)=' | tr '\\n' ' '"],
            text=True, capture_output=True, timeout=5,
        )
        self.assertEqual(res_tr.returncode, 0)
        self.assertIn("GOGC=50", res_tr.stdout)
        self.assertIn("GOMEMLIMIT=80MiB", res_tr.stdout)

        # Verify full ss_proc_status.sh output: no phantom v2ray-plugin/v2ray, sanitized summary (no secrets),
        # and explicit distinction between missing vs empty /tmp/v2ray_log.log.
        with tempfile.TemporaryDirectory() as folder:
            base = Path(folder)
            bin_dir = base / "bin"
            bin_dir.mkdir()
            for tool in ("awk", "cat", "cut", "date", "dirname", "grep", "head", "mkdir",
                         "mv", "rm", "sed", "tee", "tr", "wc", "jq"):
                found = shutil.which(tool)
                if found:
                    (bin_dir / tool).symlink_to(found)
            def exe(name, body):
                p = bin_dir / name
                p.write_text("#!/bin/sh\n" + body + "\n")
                p.chmod(0o755)
            exe("dbus", """case "$2" in
                ss_runtime_diag_request) echo 88-99;;
                ss_basic_enable) echo 1;;
                ss_basic_type|ss_foreign_dns) echo 3;;
                ss_basic_mode|ss_basic_udp_sync) echo 2;;
                ss_basic_xray_sniffing) echo 1;;
                ss_runtime_dns_query_state) echo ready;;
                ss_runtime_dns_query_source) echo recheck;;
                ss_runtime_dns_query_time) echo 12:00:01;;
                *_version) echo 26.6.1;;
                esac""")
            exe("pidof", '[ "$1" = xray ] && echo 999999')
            for tool in ("iptables", "ip", "netstat", "mount", "ps", "dnsmasq"):
                exe(tool, 'echo "mock $0 $*"')
            (base / "ss_compat.sh").write_bytes((SCRIPTS / "ss_compat.sh").read_bytes())
            (base / "version").write_text("5.4.2\n")
            cfg = base / "v2ray.json"
            cfg.write_text(json.dumps({
                "log": {"loglevel": "error"},
                "inbounds": [{"tag": "in-redir", "port": 3333, "sniffing": {"enabled": True, "destOverride": ["http", "tls"]}}],
                "outbounds": [{
                    "tag": "agentout", "protocol": "vless",
                    "settings": {"vnext": [{"address": "secret-node.example.com", "port": 443,
                                            "users": [{"id": "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee", "flow": "xtls-rprx-vision"}]}]},
                    "streamSettings": {"network": "tcp", "security": "reality",
                                       "realitySettings": {"serverName": "secret-sni.example", "publicKey": "SUPERSECRETPUBKEY12345678901234567890123", "shortId": "deadbeef"}},
                    "mux": {"enabled": False, "concurrency": 8}
                }]
            }))
            patched = (
                STATUS_SH
                .replace("/tmp/", folder + "/")
                .replace("/koolshare/ss/version", str(base / "version"))
                .replace("/koolshare/bin/", str(bin_dir) + "/")
            )
            script_path = base / "ss_proc_status.sh"
            script_path.write_text(patched)
            # Case 1: log file missing
            res_missing = subprocess.run(
                ["/bin/bash", str(script_path)], cwd=base,
                env={**os.environ, "PATH": str(bin_dir), "SS_V2RAY_CONFIG_FILE": str(cfg)},
                text=True, capture_output=True, timeout=15,
            )
            self.assertEqual(res_missing.returncode, 0, res_missing.stderr)
            self.assertNotIn("v2ray-plugin", res_missing.stdout)
            self.assertNotIn("ssrr-tunnel", res_missing.stdout)
            self.assertNotIn("v2ray\t未运行", res_missing.stdout)
            self.assertIn("protocol=[vless]", res_missing.stdout)
            self.assertIn("security=[reality]", res_missing.stdout)
            self.assertIn("flow=[xtls-rprx-vision]", res_missing.stdout)
            self.assertIn("sniffing=[on]", res_missing.stdout)
            for secret in ("secret-node.example.com", "aaaaaaaa-bbbb", "SUPERSECRETPUBKEY", "deadbeef", "secret-sni.example"):
                self.assertNotIn(secret, res_missing.stdout)
            self.assertIn("日志文件不存在", res_missing.stdout)
            self.assertIn("Info 级", res_missing.stdout)
            self.assertIn("source=recheck time=12:00:01", res_missing.stdout)
            # Case 2: log file exists but empty
            (base / "v2ray_log.log").write_text("")
            res_empty = subprocess.run(
                ["/bin/bash", str(script_path)], cwd=base,
                env={**os.environ, "PATH": str(bin_dir), "SS_V2RAY_CONFIG_FILE": str(cfg)},
                text=True, capture_output=True, timeout=15,
            )
            self.assertEqual(res_empty.returncode, 0, res_empty.stderr)
            self.assertIn("文件为空", res_empty.stdout)

    def test_udp_probe_failed_counter_read_does_not_zero_baseline_or_warn(self):
        # F04: TPROXY chain read failure sets unknown, preserves prev baseline, never emits false flow.
        out_tp = routing.ProbeTests().probe(
            db={"ss_runtime_udp_probe_tproxy_prev": "500", "ss_runtime_udp_probe_tproxy_prev_t": "900"},
            extra={"FAIL_RULE": "-nvxL SHADOWSOCKS_CHN", "NOW": "1000"},
        )
        self.assertIn("PROBE=ok", out_tp)
        self.assertIn("UDP_PKTS=unknown", out_tp)
        self.assertIn("读取失败", out_tp)
        self.assertNotIn("PROBE=flow", out_tp)

        # F04: quic_game PREROUTING read failure sets GAME_PKTS=unknown and skips false Game warning even with FWD_COUNT=500.
        hooks_qg = "-A PREROUTING -i br+ -p udp --dport 443 -j SHADOWSOCKS\n-A PREROUTING -i br+ -p udp -m multiport --dports 7777 -j SHADOWSOCKS"
        out_game = routing.ProbeTests().probe(
            state="quic_game", hooks=hooks_qg,
            extra={"FAIL_RULE": "-nvxL PREROUTING", "FWD_COUNT": "500", "NOW": "1000"},
        )
        self.assertIn("PROBE=ok", out_game)
        self.assertIn("GAME_PKTS=unknown", out_game)
        self.assertNotIn("PROBE=warn", out_game)
        self.assertNotIn("请核对真实目的端口", out_game)

        # F04: FWD chain read failure skips false Game warning when GAME_COUNT=0.
        out_fwd = routing.ProbeTests().probe(
            state="quic_game", hooks=hooks_qg,
            extra={"FAIL_RULE": "-nvxL SHADOWSOCKS_FWD_CHN", "GAME_COUNT": "0", "NOW": "1000"},
        )
        self.assertIn("PROBE=ok", out_fwd)
        self.assertIn("GAME_PKTS=0", out_fwd)
        self.assertNotIn("PROBE=warn", out_fwd)

    def test_udp_probe_stale_token_or_rebuilding_cannot_overwrite_dbus(self):
        # F05: Simulate token changing mid-probe (e.g. disable_ss ran while probe was checking).
        udp_src = (ROOT / "shadowsocks/ss/cru/udp.sh").read_text(encoding="utf-8")
        udp_src = udp_src.replace("source /koolshare/scripts/base.sh", "")
        udp_src = udp_src.replace("/koolshare/scripts/ss_udp_", str(ROOT / "shadowsocks/scripts/ss_udp_"))
        udp_src = udp_src.replace("/koolshare/scripts/ss_socket.sh", str(ROOT / "shadowsocks/scripts/ss_socket.sh"))
        # Mutate DBus inside proc_udp_has_3333 to simulate concurrent stop/restart while probe is in flight.
        udp_src = re.sub(
            r"(?ms)^proc_udp_has_3333\(\)\{.*?^\}",
            'proc_udp_has_3333(){ DB[ss_basic_enable]=0; DB[ss_runtime_udp_state]=disabled; DB[ss_runtime_udp_token]=disabled-2000-2-1; DB[ss_runtime_udp_probe]=off; return 0; }',
            udp_src,
        )
        hooks = "-A PREROUTING -i br+ -p udp --dport 443 -j SHADOWSOCKS"
        rules = hooks + "\n-A SHADOWSOCKS -p udp --dport 53 -j RETURN\n-A SHADOWSOCKS_CHN -p udp -j TPROXY --on-port 3333 --tproxy-mark 0x7"
        baseline = subprocess.run(["awk", "-f", str(SCRIPTS / "ss_udp_rules.awk")],
                                  input=rules, text=True, capture_output=True, check=True).stdout
        with tempfile.TemporaryDirectory() as tmp:
            stamp = Path(tmp) / "udp.last"
            lock = Path(tmp) / "udp.lock"
            state_lock = Path(tmp) / "udp_state.lock"
            script_path = Path(tmp) / "udp_stale.sh"
            script_path.write_text(udp_src, encoding="utf-8")
            db = {
                "ss_basic_enable": "1",
                "ss_runtime_udp_state": "quic",
                "ss_runtime_udp_token": "active-1000-1-1",
                "ss_runtime_udp_probe": "off",
            }
            values = {
                "RULES": "100: from all fwmark 0x7 lookup 310",
                "ROUTES": "local default dev lo scope host",
                "HOOKS": hooks, "TP_RULES": rules, "TP_COUNT": "99",
                "SS_UDP_PROBE_STAMP": str(stamp), "SS_UDP_PROBE_LOCK": str(lock),
                "SS_UDP_STATE_LOCK": str(state_lock),
            }
            body = (
                'printf %s ' + shlex.quote(baseline) + ' > "$SS_UDP_RULES_FILE"\n'
                f'(. {shlex.quote(str(script_path))})\n'
                'printf "AFTER_PROBE=%s AFTER_PKTS=%s STAMP_EXISTS=%s\\n" "${DB[ss_runtime_udp_probe]}" "${DB[ss_runtime_udp_pkts]}" "$([ -e "$SS_UDP_PROBE_STAMP" ] && echo yes || echo no)"\n'
            )
            # Run in same shell via function wrapper (without subshell eating DB updates if it had written)
            body_direct = (
                'printf %s ' + shlex.quote(baseline) + ' > "$SS_UDP_RULES_FILE"\n'
                'run_probe(){ ' + udp_src.replace('exit 0', 'return 0') + '\n}\n'
                'run_probe\n'
                'printf "AFTER_PROBE=%s AFTER_PKTS=%s AFTER_PREV=%s STAMP_EXISTS=%s\\n" '
                '"${DB[ss_runtime_udp_probe]}" "${DB[ss_runtime_udp_pkts]}" "${DB[ss_runtime_udp_probe_tproxy_prev]}" '
                '"$([ -e "$SS_UDP_PROBE_STAMP" ] && echo yes || echo no)"\n'
            )
            out, _ = routing.run_shell(body_direct, db=db, values=values)
            self.assertIn("AFTER_PROBE=off AFTER_PKTS= AFTER_PREV= STAMP_EXISTS=no", out)

    def test_udp_owner_caches_fd_inode_and_handles_legacy_2field_and_ipv6_wildcard(self):
        child = subprocess.Popen(
            [sys.executable, "-c", '''
import os, socket, sys, time
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("0.0.0.0", 3333))
print(os.getpid(), flush=True)
time.sleep(20)
'''],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )
        try:
            pid = int(child.stdout.readline().strip())
            with tempfile.TemporaryDirectory() as tmp:
                owner = Path(tmp) / "owner"
                helper = shlex.quote(str(SCRIPTS / "ss_socket.sh"))
                res = subprocess.run(
                    ["sh", "-c", f'. {helper}; SS_UDP_OWNER_FILE={shlex.quote(str(owner))}; ss_udp_record_core {pid} "$(ss_process_start_time {pid})" && ss_udp_core_ready'],
                    text=True, capture_output=True, timeout=5,
                )
                self.assertEqual(res.returncode, 0, res.stderr)
                fields = owner.read_text().strip().split()
                self.assertEqual(len(fields), 4, fields)
                # Legacy 2-field format must still succeed via fallback scan.
                owner.write_text(f"{fields[0]} {fields[1]}\n")
                res2 = subprocess.run(
                    ["sh", "-c", f'. {helper}; SS_UDP_OWNER_FILE={shlex.quote(str(owner))}; ss_udp_core_ready'],
                    text=True, capture_output=True, timeout=5,
                )
                self.assertEqual(res2.returncode, 0, res2.stderr)
                # Malformed 3-field or 5-field owner file must be rejected.
                for bad in (f"{fields[0]} {fields[1]} {fields[2]}\n", f"{fields[0]} {fields[1]} {fields[2]} {fields[3]} 9\n"):
                    owner.write_text(bad)
                    res_bad = subprocess.run(
                        ["sh", "-c", f'. {helper}; SS_UDP_OWNER_FILE={shlex.quote(str(owner))}; ss_udp_core_ready'],
                        text=True, capture_output=True, timeout=5,
                    )
                    self.assertNotEqual(res_bad.returncode, 0)
        finally:
            if child.poll() is None:
                child.terminate()
            child.communicate(timeout=5)

    def test_bootstrap_fallback_resolver_propagates_to_server_conf_and_all_ips_to_whitelist(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            server_conf = folder / "ss_server.conf"
            host_conf = folder / "ss_host.conf"
            ipset_file = folder / "ipset.out"
            resolv_fn = extract_fn(SSCONFIG, "resolv_server_ip")
            add_wb_fn = extract_fn(SSCONFIG, "add_white_black_ip")
            script = f'''
. {shlex.quote(str(SCRIPTS / "ss_compat.sh"))}
. {shlex.quote(str(SCRIPTS / "ss_dns.sh"))}
echo_date(){{ echo "$*"; }}
dbus(){{ :; }}
get_wan0_cidr(){{ echo "192.168.0.0/24"; }}
ss_dns_warm_lists(){{ :; }}
ipset(){{ cat >> {shlex.quote(str(ipset_file))}; }}
ss_dns_apply_node_record(){{
  local original="$1" server_ip="$2" effective_resolver="$3" normalized
  normalized=$(printf '%s\\n' "$original" | ss_dns_normalize_domains)
  [ -n "$normalized" ] || return 0
  if ss_dns_valid_ipv4 "$effective_resolver"; then
    printf 'server=/%s/%s#53\\n' "$normalized" "$effective_resolver" > {shlex.quote(str(server_conf))}
  else
    rm -f {shlex.quote(str(server_conf))}
  fi
  printf 'address=/%s/%s\\n' "$normalized" "$server_ip" > {shlex.quote(str(host_conf))}
}}
# Primary resolver 1.2.3.4 fails; fallback 223.5.5.5 returns 2 IPv4s.
ss_dns_query_ipv4(){{
  if [ "$2" = "223.5.5.5" ]; then
    printf '198.51.100.10\\n198.51.100.11\\n'
    return 0
  fi
  return 1
}}
get_server_resolver(){{ echo "1.2.3.4"; }}
{resolv_fn}
{add_wb_fn}
ss_basic_type=3
ss_basic_v2ray_use_json=0
ss_basic_mode=2
SS_CONFIG_SERVER_ORIGINAL="Node.Example."
ss_basic_server="Node.Example."
resolv_server_ip || exit 1
add_white_black_ip || exit 2
printf 'IPS=%s RESOLVER=%s\\n' "$SS_SERVER_BOOTSTRAP_IPS" "$SS_SERVER_BOOTSTRAP_RESOLVER"
'''
            res = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertEqual(server_conf.read_text(), "server=/node.example/223.5.5.5#53\n")
            self.assertEqual(host_conf.read_text(), "address=/node.example/198.51.100.10\n")
            ipset_text = ipset_file.read_text()
            self.assertIn("add white_list 198.51.100.10", ipset_text)
            self.assertIn("add white_list 198.51.100.11", ipset_text)

            # Case 2: Only system resolveip succeeds -> ss_server.conf must be removed (never pin dead primary).
            script_sys = f'''
. {shlex.quote(str(SCRIPTS / "ss_compat.sh"))}
. {shlex.quote(str(SCRIPTS / "ss_dns.sh"))}
ss_dns_query_ipv4(){{ return 1; }}
resolveip(){{ printf '203.0.113.42\\n'; }}
ss_dns_bootstrap_ipv4_resolve "node.example" "1.2.3.4" || exit 1
ss_dns_apply_node_record "node.example" "$SS_BOOTSTRAP_IP" "$SS_BOOTSTRAP_RESOLVER" {shlex.quote(str(server_conf))} {shlex.quote(str(host_conf))}
printf 'IP=%s RES=[%s]\\n' "$SS_BOOTSTRAP_IP" "$SS_BOOTSTRAP_RESOLVER"
'''
            res_sys = subprocess.run(["bash"], input=script_sys, text=True, capture_output=True, timeout=10)
            self.assertEqual(res_sys.returncode, 0, res_sys.stderr)
            self.assertIn("IP=203.0.113.42 RES=[]", res_sys.stdout)
            self.assertFalse(server_conf.exists())
            self.assertEqual(host_conf.read_text(), "address=/node.example/203.0.113.42\n")

    def test_reboot_job_option1_isp_dns_fallback_and_policy2_whitelist_update(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            record = folder / "ss_host.conf"
            record.write_text("address=/node.example/198.51.100.2\n")
            ipset_log = folder / "ipset.log"
            dbus_log = folder / "dbus.log"
            get_res_fn = extract_fn(REBOOT, "get_server_resolver")
            id_fn = extract_fn(REBOOT, "check_ip_identity")
            check_fn = extract_fn(REBOOT, "check_ip").replace(
                "/tmp/ss_host.conf", str(record)
            ).replace("/var/lock/koolss.lock", str(folder / "apply.lock"))
            script = f'''
. {shlex.quote(str(SCRIPTS / "ss_compat.sh"))}
. {shlex.quote(str(SCRIPTS / "ss_dns.sh"))}
{get_res_fn}
{id_fn}
{check_fn}
nvram(){{ echo "202.96.128.86 114.114.114.114"; }}
ss_basic_server_resolver=1
printf 'OPT1=%s\\n' "$(get_server_resolver)"
ss_basic_server_resolver=12
ss_basic_server_resolver_user="bad-resolver"
printf 'OPT12_BAD=%s\\n' "$(get_server_resolver)"

declare -A DB=(
  [ss_basic_enable]=1 [ssconf_basic_node]=1 [ss_basic_type]=3
  [ss_basic_server]=node.example [ss_basic_port]=443
  [ss_basic_v2ray_use_json]=0 [ss_basic_server_resolver]=1
  [ss_basic_tri_reboot_policy]=2 [ss_basic_tri_reboot_time]=5
)
dbus(){{
  case "$1" in
    get) printf '%s' "${{DB[$2]}}" ;;
    set) printf '%s\\n' "$2" >> {shlex.quote(str(dbus_log))} ;;
  esac
}}
# Primary ISP DNS fails, fallback 223.5.5.5 succeeds with two new IPv4s.
ss_dns_query_ipv4(){{
  if [ "$2" = "223.5.5.5" ]; then printf '203.0.113.50\\n203.0.113.51\\n'; return 0; fi
  return 1
}}
ipset(){{ printf '%s\\n' "$*" >> {shlex.quote(str(ipset_log))}; }}
logger(){{ :; }}
service(){{ :; }}
check_ip
'''
            res = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertIn("OPT1=202.96.128.86", res.stdout)
            self.assertIn("OPT12_BAD=114.114.114.114", res.stdout)
            self.assertEqual(record.read_text(), "address=/node.example/203.0.113.50\n")
            self.assertIn("ss_basic_server_ip=203.0.113.50", dbus_log.read_text())
            ipset_out = ipset_log.read_text()
            self.assertIn("-! add white_list 203.0.113.50", ipset_out)
            self.assertIn("-! add white_list 203.0.113.51", ipset_out)

    def test_xray_rejects_ws_reality_bad_fields_strips_ghost_vision_and_binds_dns_loopback(self):
        base_env = dict(
            ss_basic_server="node.example", ss_basic_port="443",
            ss_basic_v2ray_uuid="12345678-1234-1234-1234-123456789abc",
            ss_basic_v2ray_network="tcp", ss_basic_v2ray_network_security="reality",
            ss_basic_v2ray_headtype_tcp="none", ss_basic_v2ray_network_tlshost="www.apple.com",
            ss_basic_fingerprint="chrome",
            ss_basic_xray_publicKey="AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            ss_basic_xray_shortId="a1b2c3d4",
            ss_basic_v2ray_network_flow="xtls-rprx-vision",
            ss_basic_v2ray_mux_concurrency="8",
        )
        def run_outbounds(proto="vless", **overrides):
            vals = base_env | overrides
            script = f'. {shlex.quote(str(SCRIPTS / "ss_xray_config.sh"))}\necho_date(){{ echo "$*" >&2; }}\n'
            script += "\n".join(f"{k}={shlex.quote(str(v))}" for k, v in vals.items()) + f"\nss_xray_outbounds {proto}\n"
            return subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=10)

        # Invalid combinations must fail.
        for label, ov in (
            ("ws_reality", {"ss_basic_v2ray_network": "ws"}),
            ("tcp_http_reality", {"ss_basic_v2ray_headtype_tcp": "http"}),
            ("empty_pubkey", {"ss_basic_xray_publicKey": ""}),
            ("odd_shortid", {"ss_basic_xray_shortId": "abc"}),
            ("bad_port", {"ss_basic_port": "70000"}),
            ("bad_concurrency", {"ss_basic_v2ray_network_security": "tls", "ss_basic_v2ray_network_flow": "", "ss_basic_v2ray_mux_enable": "1", "ss_basic_v2ray_mux_concurrency": "abc"}),
            ("bad_alterid", {"ss_basic_v2ray_network_security": "tls", "ss_basic_v2ray_alterid": "xyz"}),
        ):
            proto = "vmess" if label == "bad_alterid" else "vless"
            res = run_outbounds(proto, **ov)
            self.assertNotEqual(res.returncode, 0, f"{label} should fail: {res.stdout} {res.stderr}")

        # Ghost Vision on incompatible combos is stripped with warning (and passes real Xray -test).
        for label, ov in (
            ("ws_tls", {"ss_basic_v2ray_network": "ws", "ss_basic_v2ray_network_security": "tls"}),
            ("grpc_reality", {"ss_basic_v2ray_network": "grpc", "ss_basic_v2ray_network_security": "reality"}),
            ("tcp_http_tls", {"ss_basic_v2ray_headtype_tcp": "http", "ss_basic_v2ray_network_security": "tls"}),
            ("tcp_none", {"ss_basic_v2ray_network_security": "none"}),
        ):
            res = run_outbounds("vless", **ov)
            self.assertEqual(res.returncode, 0, f"{label}: {res.stderr}")
            self.assertIn("已自动忽略残留流控", res.stderr)
            user = json.loads(res.stdout)[0]["settings"]["vnext"][0]["users"][0]
            self.assertNotIn("flow", user, label)

        # Valid VLESS + TCP + REALITY + Vision keeps flow and binds DNS7 in-dns to 127.0.0.1.
        with tempfile.TemporaryDirectory() as tmp:
            cfg = Path(tmp) / "v2ray.json"
            script = f'. {shlex.quote(str(SCRIPTS / "ss_xray_config.sh"))}\necho_date(){{ echo "$*" >&2; }}\n'
            script += "\n".join(f"{k}={shlex.quote(str(v))}" for k, v in base_env.items())
            script += f'\nss_xray_write_manual vless {shlex.quote(str(cfg))} "" 1 1 7913\n'
            res = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr)
            data = json.loads(cfg.read_text())
            self.assertEqual(data["outbounds"][0]["settings"]["vnext"][0]["users"][0]["flow"], "xtls-rprx-vision")
            dns_in = next(ib for ib in data["inbounds"] if ib["tag"] == "in-dns")
            self.assertEqual(dns_in["listen"], "127.0.0.1")
            if shutil.which("qemu-arm"):
                core = subprocess.run(
                    ["qemu-arm", str(ROOT / "shadowsocks/bin/xray"), "run", "-test", "-config=" + str(cfg)],
                    capture_output=True, text=True, timeout=20,
                )
                self.assertEqual(core.returncode, 0, core.stdout + core.stderr)

    def test_prestop_candidate_precheck_preserves_running_service_on_bad_config_and_reuses_cache(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            bin_dir = folder / "bin"
            bin_dir.mkdir()
            (bin_dir / "xray").write_text("xray-bin-1")
            xray_log = folder / "xray.log"
            md5_file = folder / "xray.md5"
            calls_log = folder / "calls.log"
            # Bad manual config (ws+reality) must abort BEFORE ss_pre_stop / kill_process / flush_nat.
            script_bad = f'''
. {shlex.quote(str(SCRIPTS / "ss_compat.sh"))}
. {shlex.quote(str(SCRIPTS / "ss_xray_config.sh"))}
ss_pre_stop(){{ echo STOP >> {shlex.quote(str(calls_log))}; }}
kill_process(){{ echo KILL >> {shlex.quote(str(calls_log))}; }}
flush_nat(){{ echo FLUSH >> {shlex.quote(str(calls_log))}; }}
restore_conf(){{ echo RESTORE >> {shlex.quote(str(calls_log))}; }}
SS_BIN_DIR={shlex.quote(str(bin_dir))}
SS_XRAY_TEST_MD5_FILE={shlex.quote(str(md5_file))}
ss_basic_type=3
ss_basic_v2ray_use_json=0
ss_basic_v2ray_protocol=vless
ss_basic_server=node.example
ss_basic_port=443
ss_basic_v2ray_uuid=12345678-1234-1234-1234-123456789abc
ss_basic_v2ray_network=ws
ss_basic_v2ray_network_security=reality
ss_basic_xray_publicKey=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
apply_ss
printf 'RC=%s ABORT=%s\\n' "$?" "$SS_START_ABORTED"
'''
            out_bad, _ = routing.run_shell(script_bad)
            self.assertIn("RC=1 ABORT=1", out_bad)
            self.assertFalse(calls_log.exists(), calls_log.read_text() if calls_log.exists() else "")

            # Valid config: precheck runs xray -test ONCE and populates MD5 cache;
            # subsequent create_v2ray_json reuses cache (still 1 xray -test call total).
            v2_cfg = folder / "v2ray.json"
            v2_tmp = folder / "v2_tmp.json"
            script_ok = f'''
. {shlex.quote(str(SCRIPTS / "ss_compat.sh"))}
. {shlex.quote(str(SCRIPTS / "ss_xray_config.sh"))}
xray(){{ printf '%s\\n' "$*" >> {shlex.quote(str(xray_log))}; return 0; }}
SS_BIN_DIR={shlex.quote(str(bin_dir))}
SS_XRAY_TEST_MD5_FILE={shlex.quote(str(md5_file))}
V2RAY_CONFIG_FILE={shlex.quote(str(v2_cfg))}
V2RAY_CONFIG_FILE_TMP={shlex.quote(str(v2_tmp))}
ss_basic_type=3
ss_basic_v2ray_use_json=0
ss_basic_v2ray_protocol=vless
SS_CONFIG_SERVER_ORIGINAL=node.example
ss_basic_server=node.example
ss_basic_port=443
ss_basic_v2ray_uuid=12345678-1234-1234-1234-123456789abc
ss_basic_v2ray_network=tcp
ss_basic_v2ray_network_security=tls
ss_basic_v2ray_network_tlshost=www.apple.com
mangle=1
ss_foreign_dns=3
ss_precheck_candidate_config || exit 1
create_v2ray_json || exit 2
'''
            routing.run_shell(script_ok)
            self.assertEqual(len(xray_log.read_text().splitlines()), 1)

    def test_xray_test_cache_invalidates_on_same_size_different_binary_and_on_update_install(self):
        # H02: Same byte length (8 bytes) but different binary content must invalidate cache.
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            bin_dir = folder / "bin"
            bin_dir.mkdir()
            fake_bin = bin_dir / "xray"
            fake_bin.write_text("xray-v1!")
            cfg = folder / "v2ray.json"
            cfg.write_text('{"outbounds":[{"protocol":"freedom"}]}\n')
            md5_file = folder / "xray.md5"
            xray_log = folder / "xray.log"
            script = f'''
. {shlex.quote(str(SCRIPTS / "ss_compat.sh"))}
xray(){{ printf '%s\\n' "$*" >> {shlex.quote(str(xray_log))}; return 0; }}
SS_BIN_DIR={shlex.quote(str(bin_dir))}
SS_XRAY_TEST_MD5_FILE={shlex.quote(str(md5_file))}
ss_xray_test_config {shlex.quote(str(cfg))} || exit 1
ss_xray_test_config {shlex.quote(str(cfg))} || exit 2
printf 'xray-v2!' > {shlex.quote(str(fake_bin))}
ss_xray_test_config {shlex.quote(str(cfg))} || exit 3
'''
            routing.run_shell(script)
            self.assertEqual(len(xray_log.read_text().splitlines()), 2)
        self.assertIn("ss_xray_tested.md5", UPDATER_SH)
        self.assertIn("ss_xray_tested.md5", INSTALL_SH)

    def test_repack_includes_ss_tables_css_and_all_asp_res_stylesheets(self):
        # F06: Every /res/*.css stylesheet referenced in Main_Ss_Content.asp must be copied by ss_pack.sh.
        referenced = set(re.findall(r'/res/([A-Za-z0-9_.-]+\.css)', ASP_HTML))
        self.assertIn("ss-tables.css", referenced)
        for css in referenced:
            self.assertIn(f"/koolshare/res/{css}", PACK_SH)

    def test_kill_process_preserves_webtest_xray_and_kills_multiple_main_pids(self):
        # Simulate two main Xray processes + one concurrent ss_webtest Xray process.
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            kill_log = folder / "kills.log"
            # Create real dummy sleeping processes with distinguishable argv so /proc/$pid/cmdline is real.
            procs = []
            try:
                p_main1 = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(30)", "-config=/koolshare/ss/v2ray.json"])
                p_main2 = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(30)", "-config=/tmp/ss-core-probe.1/xray.json"])
                p_web = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(30)", "-config=/tmp/ss-webtest.123/tmp_v2ray.json"])
                procs = [p_main1, p_main2, p_web]
                script = f'''
pidof(){{ [ "$1" = xray ] && echo "{p_main1.pid} {p_web.pid} {p_main2.pid}"; }}
kill(){{
  if [ "$1" = "-0" ]; then return 1; fi
  printf 'KILL:%s\\n' "$*" >> {shlex.quote(str(kill_log))}
  return 0
}}
ss_kill_main_core xray XRay
'''
                routing.run_shell(script)
                lines = kill_log.read_text().splitlines()
                self.assertEqual(lines, [f"KILL:{p_main1.pid}", f"KILL:{p_main2.pid}"])
            finally:
                for p in procs:
                    if p.poll() is None:
                        p.terminate()
                    p.communicate(timeout=5)

    def test_webtest_xray_launch_sets_conservative_gomemlimit_and_gogc(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            mem = folder / "meminfo"
            mem.write_text("MemTotal:       255000 kB\n")
            env_log = folder / "env.log"
            funcs = "\n".join(extract_fn(WEBTEST, n) for n in ("ss_webtest_node_record", "start_webtest"))
            script = f'''
. {shlex.quote(str(SCRIPTS / "ss_xray_config.sh"))}
SS_MEMINFO_FILE={shlex.quote(str(mem))}
SS_WEBTEST_DIR={shlex.quote(str(folder))}
nu=1
ssconf_basic_type_1=3
ssconf_basic_server_1=127.0.0.1
ssconf_basic_port_1=443
ssconf_basic_mode_1=2
ssconf_basic_password_1=""
dbus(){{ case "$1" in get) eval 'printf %s "${{'"$2"'-}}"' ;; list) echo "ssconf_basic_type_1=3" ;; esac; }}
ss_config_get(){{ dbus get "$1"; }}
ss_config_list(){{ dbus list "$1"; }}
base64_decode(){{ cat; }}
create_v2ray_json(){{ return 0; }}
ss_webtest_publish(){{ :; }}
ss_webtest_stop_core(){{ :; }}
speed_test_curl(){{ :; }}
ss_webtest_launch(){{ printf 'MEM=%s GC=%s CMD=%s\\n' "$GOMEMLIMIT" "$GOGC" "$1" > {shlex.quote(str(env_log))}; return 0; }}
{funcs}
start_webtest
'''
            res = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertEqual(env_log.read_text().strip(), "MEM=48MiB GC=50 CMD=xray")

    def test_resolve_node_ip4json_handles_trojan_go_outbound(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = Path(tmp) / "v2ray.json"
            cfg.write_text(json.dumps({
                "outbounds": [{"protocol": "trojan-go", "settings": {"servers": [{"address": "tgo.example", "port": 443}]}}]
            }))
            script = f'''
. {shlex.quote(str(SCRIPTS / "ss_compat.sh"))}
. {shlex.quote(str(SCRIPTS / "ss_dns.sh"))}
V2RAY_CONFIG_FILE={shlex.quote(str(cfg))}
get_server_resolver(){{ echo 223.5.5.5; }}
ss_dns_query_ipv4(){{ [ "$1" = "tgo.example" ] && echo "198.51.100.77"; }}
ss_dns_apply_node_record(){{ :; }}
resolve_node_ip4json || exit 1
printf 'IP=%s\\n' "$ss_basic_server_ip"
'''
            out, _ = routing.run_shell(script)
            self.assertIn("IP=198.51.100.77", out)


if __name__ == "__main__":
    unittest.main(verbosity=2)
