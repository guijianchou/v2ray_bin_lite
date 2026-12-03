"""5.4.3 hardening regressions: R1-R6 fixes, fast kill_process, explicit xray -test binary,
diagnostics jq 1.5 empty-string / non-Xray isolation, strict 43-char REALITY publicKey,
fragment-first outbound IP resolution, fail-closed precheck, and ordinary xtls-rprx-vision
automatic UDP/443 TPROXY bypass (Scheme A).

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
import subprocess
import sys
import tempfile
import time
import unittest

import test_routing as routing


ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / "shadowsocks/scripts"
SSCONFIG = (ROOT / "shadowsocks/ss/ssconfig.sh").read_text(encoding="utf-8")
REBOOT = (ROOT / "shadowsocks/scripts/ss_reboot_job.sh").read_text(encoding="utf-8")
STATUS_SH = (ROOT / "shadowsocks/scripts/ss_proc_status.sh").read_text(encoding="utf-8")
INSTALL_SH = (ROOT / "shadowsocks/install.sh").read_text(encoding="utf-8")
UNINSTALL_SH = (ROOT / "shadowsocks/uninstall.sh").read_text(encoding="utf-8")


def extract_fn(source, name):
    match = re.search(r"(?ms)^" + re.escape(name) + r"\(\)\s*\{.*?^\}", source)
    if not match:
        raise AssertionError(f"Missing function: {name}")
    return match[0]


def b64(text):
    return base64.b64encode(text.encode("utf-8")).decode("ascii")


class Hardening543Tests(unittest.TestCase):
    def test_r1_reboot_job_refreshes_resolver_and_new_a_when_old_ip_still_present(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            dnsmasq_d = folder / "dnsmasq.d"
            dnsmasq_d.mkdir()
            server_conf = dnsmasq_d / "ss_server.conf"
            server_conf.write_text("server=/node.example/1.2.3.4#53\n")
            record = folder / "ss_host.conf"
            record.write_text("address=/node.example/198.51.100.10\n")
            ipset_log = folder / "ipset.log"
            svc_log = folder / "svc.log"
            get_res_fn = extract_fn(REBOOT, "get_server_resolver")
            id_fn = extract_fn(REBOOT, "check_ip_identity")
            check_fn = (
                extract_fn(REBOOT, "check_ip")
                .replace("/tmp/ss_host.conf", str(record))
                .replace("/var/lock/koolss.lock", str(folder / "apply.lock"))
                .replace("/jffs/configs/dnsmasq.d", str(dnsmasq_d))
            )
            script = f'''
. {shlex.quote(str(SCRIPTS / "ss_compat.sh"))}
. {shlex.quote(str(SCRIPTS / "ss_dns.sh"))}
{get_res_fn}
{id_fn}
{check_fn}
declare -A DB=(
  [ss_basic_enable]=1 [ssconf_basic_node]=1 [ss_basic_type]=3
  [ss_basic_server]=node.example [ss_basic_port]=443
  [ss_basic_v2ray_use_json]=0 [ss_basic_server_resolver]=12
  [ss_basic_server_resolver_user]=1.2.3.4
  [ss_basic_tri_reboot_policy]=2 [ss_basic_tri_reboot_time]=5
)
dbus(){{ [ "$1" = get ] && printf '%s' "${{DB[$2]}}"; }}
ss_dns_query_ipv4(){{
  if [ "$2" = "223.5.5.5" ]; then printf '198.51.100.10\\n198.51.100.11\\n'; return 0; fi
  return 1
}}
ipset(){{ printf '%s\\n' "$*" >> {shlex.quote(str(ipset_log))}; }}
service(){{ printf '%s\\n' "$*" >> {shlex.quote(str(svc_log))}; }}
logger(){{ :; }}
check_ip
# Second run with identical resolver/IPs must NOT reload dnsmasq again.
check_ip
'''
            res = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertEqual(server_conf.read_text(), "server=/node.example/223.5.5.5#53\n")
            ipset_out = ipset_log.read_text()
            self.assertIn("-! add white_list 198.51.100.10", ipset_out)
            self.assertIn("-! add white_list 198.51.100.11", ipset_out)
            self.assertIn("-! add white_list 223.5.5.5", ipset_out)
            # Reloaded exactly once (on resolver transition), not on the no-op second pass.
            self.assertEqual(svc_log.read_text().splitlines(), ["restart_dnsmasq"])

    def test_r2_dns_recheck_skips_empty_generation_and_rebuilding_window(self):
        with tempfile.TemporaryDirectory() as tmp:
            stamp = Path(tmp) / "recheck.last"
            calls = Path(tmp) / "calls.log"
            script = f'''
. {shlex.quote(str(SCRIPTS / "ss_compat.sh"))}
. {shlex.quote(str(SCRIPTS / "ss_dns.sh"))}
declare -A DB=(
  [ss_basic_enable]=1
  [ss_runtime_config_revision]=revSame
  [ss_runtime_exit_generation]=""
  [ss_runtime_dns_query_state]=degraded
  [ss_runtime_udp_token]=active-1-1-1
)
dbus(){{
  case "$1" in
    get) printf '%s' "${{DB[$2]}}" ;;
    set) DB[${{2%%=*}}]=${{2#*=}} ;;
  esac
}}
echo_date(){{ :; }}
ss_dns_query_ipv4(){{ echo CALLED >> {shlex.quote(str(calls))}; return 1; }}
SS_DNS_RECHECK_STAMP={shlex.quote(str(stamp))}
# Empty generation during apply_ss must skip completely (no query, no overwrite).
ss_dns_recheck_runtime 0
# Rebuilding token with both rev & gen set must also skip.
DB[ss_runtime_exit_generation]=gen1
DB[ss_runtime_udp_token]=rebuilding-2-2-1
ss_dns_recheck_runtime 0
# Even direct verify_runtime recheck with empty generation must be blocked by require_both=1.
DB[ss_runtime_udp_token]=active-3-3-1
DB[ss_runtime_dns_query_state]=ready
ss_dns_verify_runtime revSame "" recheck
printf 'STATE=%s\\n' "${{DB[ss_runtime_dns_query_state]}}"
'''
            res = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertFalse(calls.exists(), calls.read_text() if calls.exists() else "")
            self.assertIn("STATE=ready", res.stdout)

    def test_r4_hidden_mux_concurrency_allowed_when_mux_off_and_strict_43_char_reality_pk(self):
        base_env = dict(
            ss_basic_server="node.example", ss_basic_port="443",
            ss_basic_v2ray_uuid="arbitrary-uuidv5-passphrase",
            ss_basic_v2ray_network="tcp", ss_basic_v2ray_network_security="reality",
            ss_basic_v2ray_headtype_tcp="none", ss_basic_v2ray_network_tlshost="www.apple.com",
            ss_basic_fingerprint="chrome",
            ss_basic_xray_publicKey="AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
            ss_basic_xray_shortId="a1b2",
            ss_basic_v2ray_network_flow="xtls-rprx-vision",
            ss_basic_v2ray_mux_enable="0",
            ss_basic_password="secret",
            ss_basic_method="2022-blake3-aes-128-gcm",
        )
        def run_outbounds(proto="vless", **overrides):
            vals = base_env | overrides
            script = f'. {shlex.quote(str(SCRIPTS / "ss_xray_config.sh"))}\necho_date(){{ echo "$*" >&2; }}\n'
            script += "\n".join(f"{k}={shlex.quote(str(v))}" for k, v in vals.items()) + f"\nss_xray_outbounds {proto}\n"
            return subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=10)

        # Hidden stale concurrency 0/-1 must succeed when Mux is off (or forced off by Vision) and on Trojan/SS2022.
        for proto, ov in (
            ("vless", {"ss_basic_v2ray_mux_enable": "0", "ss_basic_v2ray_mux_concurrency": "0"}),
            ("vless", {"ss_basic_v2ray_mux_enable": "0", "ss_basic_v2ray_mux_concurrency": "-1"}),
            ("vless", {"ss_basic_v2ray_mux_enable": "1", "ss_basic_v2ray_mux_concurrency": "-1"}),  # Vision disables Mux
            ("trojan", {"ss_basic_v2ray_mux_concurrency": "0"}),
            ("shadowsocks", {"ss_basic_v2ray_mux_concurrency": "-1"}),
        ):
            r = run_outbounds(proto, **ov)
            self.assertEqual(r.returncode, 0, f"{proto} {ov}: {r.stderr}")

        # Empty uuid, 16-char publicKey, padded 44-char publicKey, standard base64 +/ publicKey must fail.
        for label, ov in (
            ("empty_uuid", {"ss_basic_v2ray_uuid": "   "}),
            ("short_pk", {"ss_basic_xray_publicKey": "AAAAAAAAAAAAAAAA"}),
            ("padded_pk", {"ss_basic_xray_publicKey": "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="}),
            ("std_b64_pk", {"ss_basic_xray_publicKey": "+//AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"}),
        ):
            r = run_outbounds("vless", **ov)
            self.assertNotEqual(r.returncode, 0, f"{label} should fail: {r.stdout} {r.stderr}")

    def test_h01_fail_closed_precheck_and_explicit_xray_bin_execution(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            bin_dir = folder / "bin"
            bin_dir.mkdir()
            bin_log = folder / "bin.log"
            real_xray = bin_dir / "xray"
            real_xray.write_text(f"#!/bin/sh\necho EXPLICIT_BIN >> {shlex.quote(str(bin_log))}\nexit 0\n")
            real_xray.chmod(0o755)
            cfg = folder / "v2ray.json"
            cfg.write_text('{"outbounds":[{"protocol":"freedom"}]}\n')
            md5_file = folder / "xray.md5"
            # Verify ss_xray_test_config executes $bin_dir/xray rather than PATH shadow.
            script_bin = f'''
. {shlex.quote(str(SCRIPTS / "ss_compat.sh"))}
xray(){{ echo SHADOW_PATH >> {shlex.quote(str(bin_log))}; return 1; }}
SS_BIN_DIR={shlex.quote(str(bin_dir))}
SS_XRAY_TEST_MD5_FILE={shlex.quote(str(md5_file))}
ss_xray_test_config {shlex.quote(str(cfg))} || exit 1
'''
            routing.run_shell(script_bin)
            self.assertEqual(bin_log.read_text().splitlines(), ["EXPLICIT_BIN"])

            # Verify ss_precheck_candidate_config fails CLOSED when ss_private_dir fails.
            script_fc = f'''
. {shlex.quote(str(SCRIPTS / "ss_compat.sh"))}
. {shlex.quote(str(SCRIPTS / "ss_xray_config.sh"))}
ss_private_dir(){{ return 1; }}
ss_basic_type=3
ss_basic_v2ray_use_json=0
ss_precheck_candidate_config
printf 'RC=%s\\n' "$?"
'''
            out_fc, _ = routing.run_shell(script_fc)
            self.assertIn("RC=1", out_fc)

    def test_r6_udp_mark_rebuilding_and_publish_clear_stale_probe_and_set_token(self):
        script = '''
declare -A DB=(
  [ss_runtime_udp_state]=quic
  [ss_runtime_udp_token]=active-10-1-1
  [ss_runtime_udp_probe]=flow
  [ss_runtime_udp_probe_token]=active-10-1-1
  [ss_runtime_udp_probe_text]="UDP链路就绪；插件TPROXY累计命中42包"
  [ss_runtime_udp_probe_time]="12:00:00"
  [ss_runtime_udp_pkts]=42
)
dbus(){
  case "$1" in
    get) printf '%s' "${DB[$2]}" ;;
    set) DB[${2%%=*}]=${2#*=} ;;
    remove) unset "DB[$2]" ;;
  esac
}
ss_udp_state_mark_rebuilding
printf 'REB=%s|%s|%s|%s\\n' "${DB[ss_runtime_udp_probe]}" "${DB[ss_runtime_udp_probe_text]:-NONE}" "${DB[ss_runtime_udp_pkts]:-NONE}" "${DB[ss_runtime_udp_probe_token]}"
'''
        out, _ = routing.run_shell(script)
        self.assertIn("REB=pass|NONE|NONE|rebuilding-", out)

    def test_diagnostics_jq15_empty_security_non_xray_hiding_and_active_node_mismatch(self):
        jq_bin = ROOT / "shadowsocks/bin/jq"
        if not shutil.which("qemu-arm") or not jq_bin.exists():
            self.skipTest("qemu-arm or firmware jq unavailable")
        with tempfile.TemporaryDirectory() as folder:
            base = Path(folder)
            bin_dir = base / "bin"
            bin_dir.mkdir()
            for tool in ("awk", "cat", "cut", "date", "dirname", "grep", "head", "mkdir",
                         "mv", "rm", "sed", "tee", "tr", "wc"):
                found = shutil.which(tool)
                if found:
                    (bin_dir / tool).symlink_to(found)
            # Wrap real firmware jq 1.5 under qemu-arm.
            jq_wrap = bin_dir / "jq"
            jq_wrap.write_text(f"#!/bin/sh\nexec {shlex.quote(shutil.which('qemu-arm'))} {shlex.quote(str(jq_bin))} \"$@\"\n")
            jq_wrap.chmod(0o755)
            def exe(name, body):
                p = bin_dir / name
                p.write_text("#!/bin/sh\n" + body + "\n")
                p.chmod(0o755)
            for tool in ("iptables", "ip", "netstat", "mount", "ps", "dnsmasq"):
                exe(tool, 'echo "mock $0 $*"')
            (base / "ss_compat.sh").write_bytes((SCRIPTS / "ss_compat.sh").read_bytes())
            (base / "version").write_text("5.4.3\n")
            cfg = base / "v2ray.json"
            # Plain SS2022 config with empty security:"" and in-tproxy BEFORE in-redir.
            cfg.write_text(json.dumps({
                "log": {"loglevel": "error"},
                "inbounds": [
                    {"tag": "in-tproxy", "port": 3333, "settings": {"network": "udp"}},
                    {"tag": "in-redir", "port": 3333, "settings": {"network": "tcp"}, "sniffing": {"enabled": True}},
                ],
                "outbounds": [{
                    "tag": "agentout", "protocol": "shadowsocks",
                    "settings": {"servers": [{"address": "ss.example", "port": 8388, "method": "2022-blake3-aes-128-gcm", "password": "pw"}]},
                    "streamSettings": {"network": "tcp", "security": ""},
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

            # Case 1: Active Xray/SS2022 node with mismatched saved candidate 2 vs active 1.
            exe("dbus", """case "$2" in
                ss_runtime_diag_request) echo 1-2;;
                ss_basic_enable) echo 1;;
                ss_basic_type) echo 0;;
                ss_basic_method) echo 2022-blake3-aes-128-gcm;;
                ss_basic_mode|ss_basic_udp_sync) echo 2;;
                ss_foreign_dns) echo 3;;
                ssconf_basic_node) echo 2;;
                ss_runtime_active_node) echo 1;;
                *_version) echo 26.6.1;;
                esac""")
            exe("pidof", '[ "$1" = xray ] && echo 999999')
            res_xray = subprocess.run(
                ["/bin/bash", str(script_path)], cwd=base,
                env={**os.environ, "PATH": str(bin_dir), "SS_V2RAY_CONFIG_FILE": str(cfg)},
                text=True, capture_output=True, timeout=20,
            )
            self.assertEqual(res_xray.returncode, 0, res_xray.stderr)
            self.assertIn("security=[none]", res_xray.stdout)
            self.assertIn("flow=[none]", res_xray.stdout)
            self.assertIn("sniffing=[on]", res_xray.stdout)
            self.assertIn("ss_runtime_active_node     = [1]", res_xray.stdout)
            self.assertIn("尚未生效", res_xray.stdout)

            # Case 2: Switched to non-Xray Hysteria2 node with stale v2ray.json left on disk -> must hide Xray summary.
            exe("dbus", """case "$2" in
                ss_runtime_diag_request) echo 3-4;;
                ss_basic_enable) echo 1;;
                ss_basic_type) echo 4;;
                ss_basic_trojan_binary) echo Hysteria2;;
                ss_basic_mode) echo 2;;
                ss_foreign_dns) echo 3;;
                *_version) echo v2.14.0;;
                esac""")
            exe("pidof", '[ "$1" = hysteria ] && echo 888888')
            res_hy2 = subprocess.run(
                ["/bin/bash", str(script_path)], cwd=base,
                env={**os.environ, "PATH": str(bin_dir), "SS_V2RAY_CONFIG_FILE": str(cfg)},
                text=True, capture_output=True, timeout=20,
            )
            self.assertEqual(res_hy2.returncode, 0, res_hy2.stderr)
            self.assertNotIn("Xray 有效出站摘要", res_hy2.stdout)
            self.assertNotIn("Xray 错误日志", res_hy2.stdout)

    def test_scheme_a_plain_vision_auto_skips_udp443_in_quic_and_game_modes_but_preserves_udp443_flow(self):
        # 1) Plain xtls-rprx-vision + udp_sync=2 (QUIC only) -> degrades cleanly (mangle="" + SS_UDP_DEGRADE=vision_quic).
        script_quic = '''
ss_basic_type=3
ss_basic_v2ray_use_json=0
ss_basic_v2ray_protocol=vless
ss_basic_v2ray_network=tcp
ss_basic_v2ray_headtype_tcp=none
ss_basic_v2ray_network_security=reality
ss_basic_v2ray_network_flow=xtls-rprx-vision
ss_basic_mode=2
ss_basic_udp_sync=2
ss_basic_dns_hijack=1
initialize_runtime
printf 'VISION=%s MANGLE=%s DEGRADE=%s SYNC=%s\\n' "$SS_VISION_NO_UDP443" "$mangle" "$SS_UDP_DEGRADE" "$ss_basic_udp_sync"
'''
        out_q, _ = routing.run_shell(script_quic)
        self.assertIn("VISION=1 MANGLE= DEGRADE=vision_quic SYNC=0", out_q)

        # 2) Plain xtls-rprx-vision + custom JSON + udp_sync=2 -> ALSO degrades cleanly.
        custom_vision = b64(json.dumps({
            "outbounds": [
                {"tag": "fragment", "protocol": "freedom"},
                {"tag": "proxy", "protocol": "vless", "settings": {"vnext": [{"address": "v.example", "port": 443, "users": [{"id": "u", "flow": "xtls-rprx-vision"}]}]}},
            ]
        }))
        script_custom = f'''
base64_decode(){{ base64 -d; }}
ss_basic_type=3
ss_basic_v2ray_use_json=1
ss_basic_v2ray_json={shlex.quote(custom_vision)}
ss_basic_mode=2
ss_basic_udp_sync=2
ss_basic_dns_hijack=1
initialize_runtime
printf 'CUSTOM_VISION=%s MANGLE=%s DEGRADE=%s\\n' "$SS_VISION_NO_UDP443" "$mangle" "$SS_UDP_DEGRADE"
'''
        out_c, _ = routing.run_shell(script_custom)
        self.assertIn("CUSTOM_VISION=1 MANGLE= DEGRADE=vision_quic", out_c)

        # 3) xtls-rprx-vision-udp443 + udp_sync=2 -> keeps mangle=1 (QUIC proxied via TPROXY!).
        script_udp443 = '''
ss_basic_type=3
ss_basic_v2ray_use_json=0
ss_basic_v2ray_protocol=vless
ss_basic_v2ray_network=tcp
ss_basic_v2ray_headtype_tcp=none
ss_basic_v2ray_network_security=reality
ss_basic_v2ray_network_flow=xtls-rprx-vision-udp443
ss_basic_mode=2
ss_basic_udp_sync=2
ss_basic_dns_hijack=1
initialize_runtime
printf 'UDP443_VISION=%s MANGLE=%s DEGRADE=%s\\n' "$SS_VISION_NO_UDP443" "$mangle" "$SS_UDP_DEGRADE"
'''
        out_u, _ = routing.run_shell(script_udp443)
        self.assertIn("UDP443_VISION=0 MANGLE=1 DEGRADE=", out_u)

        # 4) Plain xtls-rprx-vision + udp_sync=3 with valid Game ports -> keeps mangle=1,
        #    adds mangle SHADOWSOCKS -p udp --dport 443 -j RETURN, omits PREROUTING --dport 443 hook, keeps multiport Game hook!
        with tempfile.TemporaryDirectory() as tmp:
            ipt_log = Path(tmp) / "ipt.log"
            script_game = f'''
ss_basic_type=3
ss_basic_v2ray_use_json=0
ss_basic_v2ray_protocol=vless
ss_basic_v2ray_network=tcp
ss_basic_v2ray_headtype_tcp=none
ss_basic_v2ray_network_security=reality
ss_basic_v2ray_network_flow=xtls-rprx-vision
ss_basic_mode=2
ss_basic_udp_sync=3
ss_basic_udp_sync_game_port="7777-7778"
ss_basic_dns_hijack=1
ss_acl_default_mode=2
ss_acl_default_port=all
ip_prefix_hex=0xc0a80100/0xffffff00
initialize_runtime
load_tproxy(){{ return 0; }}
setup_udp_route(){{ return 0; }}
save_udp_rules(){{ return 0; }}
apply_forward_guard(){{ FORWARD_GUARD_ACTIVE=1; }}
apply_ipv6_leak_guard(){{ return 0; }}
write_udp_runtime_state(){{ return 0; }}
lan_acess_control(){{ return 0; }}
iptables(){{ printf '%s\\n' "$*" >> {shlex.quote(str(ipt_log))}; return 0; }}
apply_nat_rules || exit 1
'''
            routing.run_shell(script_game)
            rules = ipt_log.read_text()
            self.assertIn("-t mangle -A SHADOWSOCKS -p udp --dport 443 -j RETURN", rules)
            self.assertNotIn("-t mangle -I PREROUTING 1 -i br+ -p udp --dport 443 -j SHADOWSOCKS", rules)
            self.assertIn("-t mangle -I PREROUTING 1 -i br+ -p udp -m multiport --dports 7777:7778 -j SHADOWSOCKS", rules)

    def test_fragment_first_resolve_node_ip4json_get_server_resolver_and_gfw_png_cleanup(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = Path(tmp) / "v2ray.json"
            cfg.write_text(json.dumps({
                "outbounds": [
                    {"tag": "fragment", "protocol": "freedom"},
                    {"tag": "agentout", "protocol": "vless", "settings": {"vnext": [{"address": "frag-node.example", "port": 443}]}},
                ]
            }))
            script = f'''
. {shlex.quote(str(SCRIPTS / "ss_compat.sh"))}
. {shlex.quote(str(SCRIPTS / "ss_dns.sh"))}
V2RAY_CONFIG_FILE={shlex.quote(str(cfg))}
ISP_DNS1="2001:4860:4860::8888"
ss_basic_server_resolver=1
printf 'RES_IPV6=%s\\n' "$(get_server_resolver)"
ss_basic_server_resolver=12
ss_basic_server_resolver_user="bad-host"
printf 'RES_BAD12=%s\\n' "$(get_server_resolver)"
ss_dns_query_ipv4(){{ [ "$1" = "frag-node.example" ] && echo "198.51.100.88"; }}
ss_dns_apply_node_record(){{ :; }}
resolve_node_ip4json || exit 1
printf 'FRAG_IP=%s\\n' "$ss_basic_server_ip"
'''
            out, _ = routing.run_shell(script)
            self.assertIn("RES_IPV6=114.114.114.114", out)
            self.assertIn("RES_BAD12=114.114.114.114", out)
            self.assertIn("FRAG_IP=198.51.100.88", out)

        self.assertIn("/koolshare/res/gfw.png", INSTALL_SH)
        self.assertIn("/koolshare/res/gfw.png", UNINSTALL_SH)
        self.assertIn("ss_runtime_active_node", UNINSTALL_SH)
        self.assertIn("ss_runtime_udp_probe_token", UNINSTALL_SH)


if __name__ == "__main__":
    unittest.main(verbosity=2)
